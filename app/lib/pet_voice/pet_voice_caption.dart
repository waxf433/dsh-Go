import '../speech/call/voice_call.dart';

/// The wake overlay's caption and speech signal share one projection.
class PetVoiceCaption {
  const PetVoiceCaption({
    required this.status,
    required this.user,
    required this.assistant,
    this.phase,
    this.visible = true,
    this.closeAfterSeconds,
  });

  const PetVoiceCaption.hidden()
    : status = '',
      user = '',
      assistant = '',
      phase = null,
      visible = false,
      closeAfterSeconds = null;

  final String status;
  final String user;
  final String assistant;
  final CallPhase? phase;
  final bool visible;
  final int? closeAfterSeconds;

  // Phase edges must reach native even when the displayed words stay unchanged.
  Object get dedupKey => (visible, status, user, assistant, phase, closeAfterSeconds);

  Map<String, Object> get arguments => {
    'visible': visible,
    'status': status,
    'user': user,
    'assistant': assistant,
    'speaking': visible && phase == CallPhase.speaking,
    'closeAfterSeconds': ?closeAfterSeconds,
  };
}
