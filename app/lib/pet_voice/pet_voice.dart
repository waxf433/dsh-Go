// 唤醒词唤起的悬浮语音：不打开界面，用现有的语音通话控制器完成一次
// 免提对话，并把字幕推给原生悬浮窗（shubu/voice）。原生侧负责唤醒、暂停
// KWS 和悬浮显示；这里只做会话、字幕和「回复是否朗读」的设置。

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../companion/companion_voice.dart' show speechSpeakerProvider;
import '../companion/companion_voice_source.dart' show CompanionVoiceSource;
import '../l10n/l10n.dart';
import '../speech/call/chat_call.dart';
import '../speech/call/voice_call.dart';
import '../speech/deepseek_speech.dart' show deepSeekSpeechGapProvider, deepSeekSpeechProvider;
import '../speech/speech_audio.dart' show speechAudioProvider;
import '../speech/speech_out.dart';
import '../speech/speech_settings.dart' show callSettingsProvider, speechVoiceSettingsProvider;
import '../speech/voice_cloud.dart' show callRecognizerProvider;
import '../state/app_notes.dart' show appNote;
import '../state/chat_state.dart' show chatProvider;
import '../state/connection_state.dart' show activeConnectionProvider;
import '../state/sessions_state.dart' show currentSessionProvider, sessionsProvider;
import '../state/voice_state.dart' show voiceBridgeProvider;
import '../voice/voice_bridge.dart' show VoicePermission;

const _soundKey = 'shubu_voice_sound';
const _channelName = 'shubu/voice';

/// The setting is saved in SharedPreferences under [_soundKey]. The switch
/// shows the default until the saved value is read; a session waits for
/// [ready] so it honors what was saved.
class PetVoiceSoundController extends Notifier<bool> {
  late Future<void> _loaded;
  bool _touched = false;

  @override
  bool build() {
    _loaded = _load();
    return true;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || _touched) return;
      state = prefs.getBool(_soundKey) ?? true;
    } on Object {
      // Defaults for this run.
    }
  }

  Future<bool> ready() async {
    await _loaded;
    return state;
  }

  Future<void> set(bool on) async {
    if (state == on) return;
    _touched = true;
    state = on;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_soundKey, on);
    } on Object {
      // Kept for this run; the next read falls back to the default.
    }
  }
}

final petVoiceSoundProvider = NotifierProvider<PetVoiceSoundController, bool>(PetVoiceSoundController.new);

/// DshApp watches this on Android, so a headless engine started for a wake
/// has the owner (and its channel handler) installed.
final petVoiceOwnerProvider = Provider<PetVoiceOwner>((ref) {
  final owner = PetVoiceOwner(ref, ref.container);
  ref.onDispose(owner.dispose);
  return owner;
});

class PetVoiceOwner {
  PetVoiceOwner(this._ref, this._container) {
    if (!Platform.isAndroid) return;
    unawaited(_install());
  }

  final Ref _ref;
  final ProviderContainer _container;
  final MethodChannel _channel = const MethodChannel(_channelName);

  VoiceCallController? _call;
  Timer? _idle;
  CallPhase? _phase;
  bool _closed = false;
  bool _busy = false;
  bool _finished = false;
  bool _started = false;
  int _generation = 0;
  String _user = '';
  String _assistant = '';
  String? _captionKey;

  /// 20 s without speech while listening: hang up. Restarted only on entering
  /// listening; mic levels keep notifying and must not extend it.
  static const _idleLimit = Duration(seconds: 20);
  static const _connectLimit = Duration(seconds: 12);
  static const _messageTime = Duration(milliseconds: 1500);
  static const _userCaptionTail = 60;
  static const _assistantCaptionTail = 160;

  Future<void> _install() async {
    if (_closed) return;
    _channel.setMethodCallHandler(_onCall);
    await _send('ready');
  }

  Future<Object?> _onCall(MethodCall call) async {
    if (call.method == 'wake' && !_closed) unawaited(_wake());
    return null;
  }

  Future<void> _send(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // No native side (tests or another platform): nothing to tell.
    } on PlatformException {
      // The native side went away; this side still cleans up.
    }
  }

  /// A headless wake-word call owns the microphone and the speech output.
  bool get active => _call != null;

  Future<void> _wake() async {
    if (_closed || _busy) return;
    _busy = true;
    _finished = false;
    _started = false;
    _phase = null;
    _user = '';
    _assistant = '';
    _captionKey = null;
    final generation = ++_generation;
    try {
      await _begin(generation);
    } on Object {
      if (!_closed && generation == _generation) {
        await _finish(status: '出了点问题', message: '语音对话没能开始', pause: _messageTime);
      }
    }
  }

  Future<void> _begin(int generation) async {
    _publish('正在准备…');
    final connected = await _waitConnection(generation);
    if (_closed || generation != _generation) return;
    if (!connected) {
      await _finish(status: '暂时无法连接', message: '连接还没有准备好', pause: _messageTime);
      return;
    }

    final selected = await _idleSelected(generation);
    if (_closed || generation != _generation) return;
    final String sessionId;
    if (selected != null) {
      sessionId = selected;
    } else {
      final created = await _createSession(generation);
      if (_closed || generation != _generation) return;
      if (created == null) {
        await _finish(status: '暂时无法开始', message: '没能创建新的对话', pause: _messageTime);
        return;
      }
      sessionId = created;
    }

    final playSound = await _ref.read(petVoiceSoundProvider.notifier).ready();
    final voice = await _ref.read(speechVoiceSettingsProvider.notifier).ready();
    if (_closed || generation != _generation) return;
    final audio = _ref.read(speechAudioProvider);
    final deepseek = _ref.read(deepSeekSpeechProvider);
    final speaker = _ref.read(speechSpeakerProvider);
    final bridge = _ref.read(voiceBridgeProvider);
    final recognizer = _ref.read(callRecognizerProvider);
    final callSettings = _ref.read(callSettingsProvider.notifier);
    final gap = _ref.read(deepSeekSpeechGapProvider);

    // DeepSeek's voice without anything to pay for it falls back to the
    // phone's own, as the call page does.
    var chosen = voice;
    if (playSound && chosen.source == CompanionVoiceSource.deepseek) {
      final speech = await deepseek();
      if (_closed || generation != _generation) return;
      if (speech == null) {
        chosen = chosen.copyWith(source: CompanionVoiceSource.system);
      } else {
        speech.close();
      }
    }
    if (_closed || generation != _generation) return;

    final call = VoiceCallController(
      audio: audio,
      conversation: ChatCallConversation(_container, () async => sessionId),
      recognizer: recognizer,
      voice: () => playSound
          ? speechOutFor(
              chosen,
              deepseek: deepseek,
              audio: audio,
              speaker: speaker,
              call: true,
              levels: true,
              gap: gap,
            )
          : _SilentSpeechOut(),
      permission: () async => await bridge.requestPermission() == VoicePermission.granted,
      choices: () async {
        final saved = await callSettings.ready();
        return (
          bargeIn: saved.bargeIn,
          speaker: saved.speaker,
          spokenHint: saved.spoken ? appNote(appL10n.speechCallHint) : null,
          pause: saved.pause,
        );
      },
      cutNote: (heard) => appNote(heard.isEmpty ? appL10n.speechCallCutEarly : appL10n.speechCallCutNote(heard)),
      keepInBackground: () async => true,
      callTitle: '舒布',
    )..addListener(_onChanged);
    _call = call;
    await call.start();
    // If it ended while starting, the listener has already cleaned it up.
  }

  /// Wait for the active connection, showing a caption meanwhile. The wait is
  /// bounded so a wake can never keep KWS paused forever.
  Future<bool> _waitConnection(int generation) async {
    final deadline = DateTime.now().add(_connectLimit);
    while (true) {
      if (_closed || generation != _generation) return false;
      if (_ref.read(activeConnectionProvider).value != null) return true;
      if (!DateTime.now().isBefore(deadline)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// The conversation shown in the chat, if it is idle. A conversation with a
  /// running turn or queued messages is skipped so wake-word speech is sent
  /// immediately into a fresh conversation instead of waiting in that queue.
  /// Saving the list is only needed when it has not been read yet.
  Future<String?> _idleSelected(int generation) async {
    final current = _ref.read(currentSessionProvider);
    if (current == null) return null;
    var sessions = _ref.read(sessionsProvider).value;
    if (sessions == null) {
      try {
        sessions = await _ref.read(sessionsProvider.future).timeout(const Duration(seconds: 3));
      } on Object {
        sessions = null;
      }
    }
    if (_closed || generation != _generation) return null;
    if (_ref.read(currentSessionProvider) != current) return null;
    if (sessions == null) {
      final chat = _ref.read(chatProvider(current));
      if (chat.running || chat.pending.any((p) => p.queued && !p.isAutomatic)) return null;
      return current;
    }
    for (final session in sessions) {
      if (session.sessionId != current) continue;
      if (session.running) return null;
      final chat = _ref.read(chatProvider(current));
      if (chat.running || chat.pending.any((p) => p.queued && !p.isAutomatic)) return null;
      return current;
    }
    return null;
  }

  Future<String?> _createSession(int generation) async {
    try {
      final id = await _ref.read(sessionsProvider.notifier).create();
      if (_closed || generation != _generation) return null;
      return id;
    } on Object {
      return null;
    }
  }

  void _onChanged() {
    final call = _call;
    if (call == null || _closed || _finished) return;
    final phase = call.phase;
    if (phase == CallPhase.ended) {
      unawaited(_finish());
      return;
    }
    if (phase != _phase) {
      _phase = phase;
      if (phase == CallPhase.listening) {
        if (!_started) {
          _started = true;
          unawaited(_send('started'));
        }
        _armIdle();
      } else {
        _idle?.cancel();
        _idle = null;
      }
    }
    final heard = call.heard.trim();
    if (heard.isNotEmpty) _user = heard;
    final reply = call.caption.trim();
    if (reply.isNotEmpty) _assistant = reply;
    _publish(_status(phase));
  }

  void _armIdle() {
    _idle?.cancel();
    _idle = Timer(_idleLimit, () {
      _idle = null;
      final call = _call;
      if (_closed || _finished || call == null) return;
      if (call.phase == CallPhase.listening) call.hangUp();
    });
  }

  void _publish(String status) {
    final user = _tail(_user, _userCaptionTail);
    final assistant = _tail(_assistant, _assistantCaptionTail);
    final key = '$status\u0000$user\u0000$assistant';
    if (key == _captionKey) return;
    _captionKey = key;
    unawaited(
      _send('caption', {
        'visible': true,
        'status': status,
        'user': user,
        'assistant': assistant,
      }),
    );
  }

  /// The native pet bubble shows a few lines; send a rolling tail, not the whole reply.
  String _tail(String text, int max) {
    if (text.length <= max) return text;
    var start = text.length - max;
    final unit = text.codeUnitAt(start);
    // Do not begin inside a surrogate pair.
    if (unit >= 0xDC00 && unit <= 0xDFFF) start--;
    return text.substring(start);
  }

  String _status(CallPhase phase) => switch (phase) {
    CallPhase.starting => '正在准备…',
    CallPhase.listening => '正在听',
    CallPhase.hearing => '在听你说',
    CallPhase.thinking => '正在想',
    CallPhase.speaking => '舒布在说',
    CallPhase.ended => '已结束',
  };

  Future<void> _finish({String? status, String? message, Duration? pause}) async {
    if (_finished) return;
    _finished = true;
    _generation++;
    _idle?.cancel();
    _idle = null;
    _phase = null;
    final call = _call;
    _call = null;
    try {
      // A listener may be in the middle of a notification: tear down after it.
      await Future<void>.microtask(() {
        if (call != null) {
          call
            ..removeListener(_onChanged)
            ..dispose();
        }
      });
      if (message != null) {
        await _send('caption', {
          'visible': true,
          'status': status ?? '出了点问题',
          'user': _tail(_user, _userCaptionTail),
          'assistant': message,
        });
        if (pause != null) await Future<void>.delayed(pause);
      }
    } finally {
      try {
        await _hideAndFinish();
      } finally {
        _busy = false;
      }
    }
  }

  Future<void> _hideAndFinish() async {
    try {
      await _send('caption', {'visible': false, 'status': '', 'user': '', 'assistant': ''});
    } finally {
      await _send('finished');
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _generation++;
    _idle?.cancel();
    _idle = null;
    final call = _call;
    _call = null;
    if (call != null) {
      call
        ..removeListener(_onChanged)
        ..dispose();
    }
    _channel.setMethodCallHandler(null);
    if (_busy && !_finished) {
      _finished = true;
      _busy = false;
      unawaited(_hideAndFinish());
    }
    _busy = false;
  }
}

/// The silent stand-in when the person turned reply sound off: still walks
/// the controller through speaking (so the caption stays and the turn ends
/// normally), but plays nothing.
class _SilentSpeechOut implements SpeechOut {
  final _events = StreamController<SpeechOutEvent>.broadcast(sync: true);
  final _said = StringBuffer();
  bool _started = false;
  bool _finished = false;
  bool _ended = false;

  @override
  void add(String text) {
    if (_finished || _ended) return;
    _said.write(text);
    if (!_started) {
      _started = true;
      _emit(const SpeechOutStarted());
    }
    _emit(const SpeechOutLevel(0));
  }

  @override
  void finish() {
    if (_finished || _ended) return;
    _finished = true;
    _close();
  }

  @override
  void stop() {
    if (_ended) return;
    _close();
  }

  void _close() {
    if (_ended) return;
    _ended = true;
    _emit(const SpeechOutDone());
    unawaited(_events.close());
  }

  void _emit(SpeechOutEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  @override
  Stream<SpeechOutEvent> get events => _events.stream;

  @override
  bool get ended => _ended;

  @override
  String get heard => _said.toString();

  @override
  void duck(bool on) {}

  @override
  bool get canDuck => true;
}
