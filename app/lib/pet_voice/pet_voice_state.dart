import 'package:flutter_riverpod/flutter_riverpod.dart';

class PetVoiceSpeaking extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool speaking) {
    if (state != speaking) state = speaking;
  }
}

/// Shared by the wake overlay owner and the in-app pet stage.
final petVoiceSpeakingProvider = NotifierProvider<PetVoiceSpeaking, bool>(PetVoiceSpeaking.new);
