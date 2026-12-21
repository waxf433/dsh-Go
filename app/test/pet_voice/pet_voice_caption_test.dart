import 'package:dsh_app/pet_voice/pet_voice_caption.dart';
import 'package:dsh_app/speech/call/voice_call.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Tests the projection used by PetVoiceOwner, not the owner/channel lifecycle.
  PetVoiceCaption caption(CallPhase? phase, {int? closeAfterSeconds}) => PetVoiceCaption(
    status: 'same status',
    user: 'same user',
    assistant: 'same reply',
    phase: phase,
    closeAfterSeconds: closeAfterSeconds,
  );

  test('only the actual speaking phase emits a speaking signal', () {
    for (final phase in <CallPhase?>[null, ...CallPhase.values]) {
      expect(caption(phase).arguments['speaking'], phase == CallPhase.speaking, reason: '$phase');
    }
    // Reply text alone does not mean audio playback has started.
    expect(caption(CallPhase.thinking).arguments['assistant'], 'same reply');
    expect(caption(CallPhase.thinking).arguments['speaking'], isFalse);
  });

  test('unchanged words preserve speaking, completion and interruption edges', () {
    final phases = [
      CallPhase.thinking,
      CallPhase.speaking,
      CallPhase.listening,
      CallPhase.speaking,
      CallPhase.hearing,
      CallPhase.ended,
    ];
    Object? lastKey;
    final signals = <bool>[];
    for (final phase in phases) {
      final current = caption(phase);
      expect(current.dedupKey, isNot(lastKey), reason: '$phase must be delivered');
      signals.add(current.arguments['speaking']! as bool);
      lastKey = current.dedupKey;
      expect(caption(phase).dedupKey, lastKey, reason: 'Repeated notifications deduplicate');
    }
    expect(signals, [false, true, false, true, false, false]);
  });

  test('finish error and hidden captions explicitly clear the signal', () {
    final speaking = caption(CallPhase.speaking);
    const error = PetVoiceCaption(status: '出了点问题', user: 'same user', assistant: '语音对话没能开始');
    const hidden = PetVoiceCaption.hidden();
    expect(error.arguments['visible'], isTrue);
    expect(error.arguments['speaking'], isFalse);
    expect(hidden.arguments, {'visible': false, 'status': '', 'user': '', 'assistant': '', 'speaking': false});
    expect(error.dedupKey, isNot(speaking.dedupKey));
    expect(hidden.dedupKey, isNot(error.dedupKey));
    expect(caption(null).arguments['speaking'], isFalse);
    expect(caption(CallPhase.speaking).dedupKey, isNot(hidden.dedupKey));
  });

  test('settled bubble lifetime changes are not suppressed', () {
    final settled = caption(CallPhase.listening, closeAfterSeconds: 10);
    expect(settled.arguments['closeAfterSeconds'], 10);
    expect(settled.dedupKey, isNot(caption(CallPhase.listening, closeAfterSeconds: 0).dedupKey));
    expect(caption(CallPhase.speaking).arguments, isNot(contains('closeAfterSeconds')));
  });
}
