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
import '../pets/lite_pet_memory.dart';
import '../pets/pet_prefs.dart';
import '../speech/call/voice_call.dart';
import '../speech/deepseek_speech.dart' show deepSeekSpeechGapProvider, deepSeekSpeechProvider;
import '../speech/speech_audio.dart' show speechAudioProvider;
import '../speech/speech_out.dart';
import '../speech/speech_settings.dart' show callSettingsProvider, speechVoiceSettingsProvider;
import '../speech/voice_cloud.dart' show callRecognizerProvider;
import '../state/voice_state.dart' show voiceBridgeProvider;
import '../voice/voice_bridge.dart' show VoicePermission;
import 'lite_pet_conversation.dart';
import 'lite_pet_tool_runtime.dart';
import 'pet_voice_caption.dart';
import 'pet_voice_state.dart';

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
  final owner = PetVoiceOwner(ref);
  ref.onDispose(owner.dispose);
  return owner;
});

class PetVoiceOwner {
  PetVoiceOwner(this._ref) {
    if (!Platform.isAndroid) return;
    unawaited(_install());
  }

  final Ref _ref;
  final MethodChannel _channel = const MethodChannel(_channelName);

  VoiceCallController? _call;
  StreamSubscription<LitePetReplyEvent>? _petEvents;
  LitePetMemory? _memory;
  Timer? _idle;
  CallPhase? _phase;
  bool _closed = false;
  bool _busy = false;
  bool _finished = false;
  bool _started = false;
  int _generation = 0;
  String _user = '';
  String _assistant = '';
  String? _toolStatus;
  Object? _captionKey;

  /// 20 s without speech while listening: hang up. Restarted only on entering
  /// listening; mic levels keep notifying and must not extend it.
  static const _idleLimit = Duration(seconds: 20);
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
    _setSpeaking(false);
    _user = '';
    _assistant = '';
    _toolStatus = null;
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
    final memory = await _ref.read(litePetMemoryProvider.future);
    if (_closed || generation != _generation) return;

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

    final conversation = LitePetCallConversation(memory, _ref.read(litePetReplyProvider));
    _petEvents = conversation.events.listen(_onPetEvent);
    final call = VoiceCallController(
      audio: audio,
      conversation: conversation,
      recognizer: recognizer,
      voice: () => playSound
          ? speechOutFor(chosen, deepseek: deepseek, audio: audio, speaker: speaker, call: true, levels: true, gap: gap)
          : _SilentSpeechOut(),
      permission: () async => await bridge.requestPermission() == VoicePermission.granted,
      choices: () async {
        final saved = await callSettings.ready();
        return (bargeIn: saved.bargeIn, speaker: saved.speaker, spokenHint: null, pause: saved.pause);
      },
      // Persist what was actually said, never app hints or interruption notes.
      verbatimInput: () => true,
      keepInBackground: () async => true,
      callTitle: memory.persona.name.trim().isEmpty ? '舒布' : memory.persona.name.trim(),
    )..addListener(_onChanged);
    _memory = memory;
    _call = call;
    await call.start();
    // If it ended while starting, the listener has already cleaned it up.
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
      _setSpeaking(phase == CallPhase.speaking);
      if (phase == CallPhase.listening) {
        if (!_started) {
          _started = true;
          unawaited(_send('started'));
          unawaited(_memory!.recordInteraction(LitePetInteractionKind.wake).catchError((Object _) {}));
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
    final conversation = call.conversation as LitePetCallConversation;
    _publish(
      _toolStatus ?? (phase == CallPhase.listening && conversation.replyFailed ? '暂时无法回复，请检查模型连接' : _status(phase)),
    );
  }

  void _setSpeaking(bool speaking) {
    if (!_ref.mounted) return;
    _ref.read(petVoiceSpeakingProvider.notifier).set(speaking);
  }

  void _onPetEvent(LitePetReplyEvent event) {
    _toolStatus = switch (event.kind) {
      LitePetReplyEventKind.toolStarted => '正在操作手机…',
      LitePetReplyEventKind.toolFinished => event.toolResult?.isError == true ? '这步没完成，正在整理回复…' : '操作完成，正在整理回复…',
      LitePetReplyEventKind.text => null,
    };
    _publish(_toolStatus ?? _status(_phase ?? CallPhase.thinking));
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
    final lifetime = _ref.read(petPrefsProvider).voiceBubbleSeconds;
    final settled = _phase == CallPhase.listening && assistant.isNotEmpty;
    final caption = PetVoiceCaption(
      status: status,
      user: user,
      assistant: assistant,
      phase: _phase,
      closeAfterSeconds: settled ? lifetime : null,
    );
    if (caption.dedupKey == _captionKey) return;
    _captionKey = caption.dedupKey;
    unawaited(_send('caption', caption.arguments));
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
    _setSpeaking(false);
    _toolStatus = null;
    final call = _call;
    _call = null;
    _memory = null;
    await _petEvents?.cancel();
    _petEvents = null;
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
        await _send(
          'caption',
          PetVoiceCaption(
            status: status ?? '出了点问题',
            user: _tail(_user, _userCaptionTail),
            assistant: message,
          ).arguments,
        );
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
      await _send('caption', const PetVoiceCaption.hidden().arguments);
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
    _memory = null;
    _setSpeaking(false);
    final petEvents = _petEvents;
    _petEvents = null;
    if (petEvents != null) unawaited(petEvents.cancel());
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
