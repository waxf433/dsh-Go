import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../pets/lite_pet_memory.dart';
import '../pets/lite_pet_api_secret.dart' show litePetApiSecretStoreProvider;
import '../pets/overlay_channel.dart';
import '../pets/pet_prefs.dart';
import '../pets/pet_signals.dart';
import '../speech/read_aloud.dart';
import '../state/chat_state.dart';
import '../state/notify_state.dart' show appForegroundProvider, callChatProvider, chatOnScreenProvider;
import '../state/sessions_state.dart' show currentSessionProvider;
import '../state/voice_state.dart' show voiceInputActiveProvider;
import 'lite_pet_conversation.dart';
import 'lite_pet_proactive_runtime.dart';
import 'lite_pet_tool_runtime.dart' show LitePetToolRuntime;
import 'pet_voice.dart';

final litePetProactiveBubbleProvider = NotifierProvider<LitePetProactiveBubbleController, LitePetProactiveBubble?>(
  LitePetProactiveBubbleController.new,
);

class LitePetProactiveBubble {
  const LitePetProactiveBubble(this.id, this.text, this.until);
  final String id;
  final String text;
  final DateTime until;
}

class LitePetProactiveBubbleController extends Notifier<LitePetProactiveBubble?> {
  Timer? _expiry;
  int _seconds = 10;
  bool _held = false;

  @override
  LitePetProactiveBubble? build() {
    ref.onDispose(() => _expiry?.cancel());
    return null;
  }

  void show(String id, String text, int seconds, {bool hold = false}) {
    _expiry?.cancel();
    _seconds = seconds;
    _held = hold;
    state = LitePetProactiveBubble(id, text, DateTime.now().add(Duration(seconds: seconds)));
    if (!hold) _arm();
  }

  void release() {
    if (!_held) return;
    _held = false;
    _arm();
  }

  void _arm() {
    if (_seconds > 0) _expiry = Timer(Duration(seconds: _seconds), clear);
  }

  void clear() {
    _expiry?.cancel();
    _expiry = null;
    state = null;
  }
}

/// Root-lived owner; it observes only app/pet activity and the pet's archive.
final litePetProactiveOwnerProvider = Provider<void>((ref) {
  final owner = LitePetProactiveOwner(ref);
  ref.onDispose(owner.dispose);
  ref.listen(petPrefsProvider, (_, _) => owner.checkSoon());
  ref.listen(petOnScreenProvider, (_, _) => owner.checkSoon());
  ref.listen(petInteractionProvider, (_, _) => owner.userActivity());
  ref.listen(appForegroundProvider, (_, _) => owner.checkSoon());
  ref.listen(chatOnScreenProvider, (_, _) => owner.checkSoon());
  ref.listen(callChatProvider, (_, _) => owner.checkSoon());
  ref.listen(voiceInputActiveProvider, (_, _) => owner.checkSoon());
  ref.listen(readAloudProvider, (_, next) {
    owner.speechChanged(next);
    owner.checkSoon();
  });
  ref.listen(currentSessionProvider, (_, _) => owner.checkSoon());
});

class LitePetProactiveOwner with WidgetsBindingObserver {
  LitePetProactiveOwner(this._ref) {
    _lifecycle = AppLifecycleListener(onStateChange: (_) => checkSoon());
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(checkSoon);
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(_trySpeak()));
  }

  final Ref _ref;
  late final AppLifecycleListener _lifecycle;
  late final Timer _timer;
  LitePetProactiveRuntime? _runtime;
  Completer<void>? _cancelTurn;
  DateTime _nextAttempt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;
  bool _running = false;
  String? _activeSpeechId;

  void userActivity() {
    _cancelPending();
    _nextAttempt = DateTime.fromMillisecondsSinceEpoch(0);
  }

  void checkSoon() {
    if (!eligible()) _cancelPending();
  }

  void speechChanged(ReadAloudState state) {
    if (state.phase != ReadAloudPhase.idle) return;
    final id = _activeSpeechId;
    if (id == null) return;
    _activeSpeechId = null;
    _ref.read(litePetProactiveBubbleProvider.notifier).release();
    unawaited(_ref.read(petOverlayChannelProvider).companionSpeech(id: id, chars: 0, speaking: false));
    checkSoon();
  }

  bool eligible() {
    if (_disposed || !_ref.mounted || !_ref.read(petPrefsProvider).proactiveEnabled) return false;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return false;
    if (DateTime.now().difference(_ref.read(petInteractionProvider)) < const Duration(minutes: 5)) return false;
    if (!_ref.read(petOnScreenProvider) || !_ref.read(appForegroundProvider) || !_ref.read(chatOnScreenProvider)) {
      return false;
    }
    if (_ref.read(callChatProvider) != null || _ref.read(voiceInputActiveProvider)) return false;
    if (_ref.read(petVoiceOwnerProvider).active || _ref.read(readAloudProvider).phase != ReadAloudPhase.idle) {
      return false;
    }
    if (_ref.read(petSignalsProvider).runs.isNotEmpty) return false;
    if (_textInputFocused()) return false;
    if (WidgetsBinding.instance.platformDispatcher.views.any((view) => view.viewInsets.bottom > 0)) return false;
    final session = _ref.read(currentSessionProvider);
    return session == null || !_ref.read(chatProvider(session).select((chat) => chat.running));
  }

  bool _textInputFocused() {
    var node = FocusManager.instance.primaryFocus;
    while (node != null) {
      if (node.context?.widget is EditableText) return true;
      node = node.parent;
    }
    return false;
  }

  @override
  void didChangeMetrics() => checkSoon();

  Future<void> _trySpeak() async {
    if (_disposed || _running || !eligible() || DateTime.now().isBefore(_nextAttempt)) return;
    final interaction = _ref.read(petInteractionProvider);
    final idle = DateTime.now().difference(interaction);
    if (idle < const Duration(minutes: 5)) return;
    _running = true;
    final prefs = _ref.read(petPrefsProvider);
    try {
      final support = await getApplicationSupportDirectory();
      final apiKey = await _ref.read(litePetApiSecretStoreProvider).read();
      if (!eligible() || _ref.read(petPrefsProvider) != prefs || !LitePetToolRuntime.profileComplete(prefs, apiKey)) {
        _nextAttempt = DateTime.now().add(const Duration(minutes: 5));
        return;
      }
      final memory = await _ref.read(litePetMemoryProvider.future);
      if (!eligible() || _ref.read(petPrefsProvider) != prefs) return;
      final runtime = _runtime ??= LitePetProactiveRuntime(
        ledger: LitePetProactiveFileLedger(File('${support.path}/lite-pet/proactive.json')),
      );
      final cancel = _cancelTurn = Completer<void>();
      final reply = _ref.read(litePetReplyProvider);
      final spoke = await runtime.trySpeak(
        prefs: prefs,
        memory: memory,
        idleFor: idle,
        eligible: eligible,
        generate: ({required lines, required system, required current}) async {
          final output = StringBuffer();
          await reply(LitePetPrompt.proactive(system: system, lines: lines), (text) {
            if (current()) output.write(text);
          }, cancel.future);
          return current() ? output.toString() : null;
        },
        deliver: (text, seconds) async {
          if (!eligible()) return false;
          final id = 'pet-proactive-${DateTime.now().microsecondsSinceEpoch}';
          final voice = await _ref.read(petVoiceSoundProvider.notifier).ready();
          if (!eligible()) return false;
          _ref.read(litePetProactiveBubbleProvider.notifier).show(id, text, seconds, hold: voice);
          if (voice) _activeSpeechId = id;
          await _ref
              .read(petOverlayChannelProvider)
              .presentCompanion(
                id: id,
                text: text,
                emotion: memory.mood.name,
                speaking: voice,
                closeAfterSeconds: seconds,
              );
          final anchor = await memory.appendMessage(LitePetRole.pet, text);
          if (anchor != null) await memory.recordInteraction(LitePetInteractionKind.proactive, after: anchor);
          if (voice && eligible()) {
            unawaited(_ref.read(readAloudProvider.notifier).toggle(id, text));
          } else if (voice) {
            speechChanged(const ReadAloudState());
          }
          return true;
        },
      );
      if (spoke) _nextAttempt = DateTime.now().add(const Duration(minutes: 5));
      if (!spoke && eligible()) _nextAttempt = DateTime.now().add(const Duration(minutes: 5));
    } on Object {
      _nextAttempt = DateTime.now().add(const Duration(minutes: 5));
    } finally {
      _cancelTurn = null;
      _running = false;
    }
  }

  void _cancelPending() {
    _runtime?.cancel();
    if (!(_cancelTurn?.isCompleted ?? true)) _cancelTurn!.complete();
  }

  void dispose() {
    _disposed = true;
    _lifecycle.dispose();
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeListener(checkSoon);
    _timer.cancel();
    _cancelPending();
  }
}
