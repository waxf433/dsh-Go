// Pet overlay interactions and local speech support. Ordinary conversation
// prompts are never accepted through this channel.
import 'dart:async';
import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../state/chat_state.dart';
import '../state/compose_inbox.dart';
import '../state/connection_state.dart';
import '../state/hosts_state.dart';
import '../state/notify_state.dart';
import '../voice/voice_model_assets.dart';
import 'overlay_channel.dart';
import 'pet_signals.dart';
import 'pet_state.dart';

/// Unlike persisted host preferences, an action must never decode malformed
/// input as permission to act on the local engine.
HostRef? petActionHost(Object? raw) {
  if (raw is! String) return null;
  try {
    final m = jsonDecode(raw);
    if (m is! Map || m['id'] is! String || (m['id'] as String).isEmpty) return null;
    return switch (m['kind']) {
      'local' when m['id'] == 'local' => HostRef.local,
      'ssh' => HostRef.ssh(m['id'] as String),
      'relay' => HostRef.relay(m['id'] as String),
      _ => null,
    };
  } catch (_) {
    return null;
  }
}

final petHostChoicesProvider = Provider<List<PetHostChoice>>((ref) {
  final current = ref.watch(activeHostProvider);
  final hosts = <(HostRef, String)>[
    (HostRef.local, appL10n.commonThisPhone),
    for (final h in ref.watch(hostsProvider).ssh)
      if (h.hostKeyFingerprint != null) (HostRef.ssh(h.id), hostLabel(HostKind.ssh, h.name)),
    for (final h in ref.watch(relayAccountProvider).value?.hosts ?? <RelayHost>[])
      if (h.trust == RelayTrust.pinned) (HostRef.relay(h.id, name: h.name), hostLabel(HostKind.relay, h.name)),
  ];
  return [for (final (host, label) in hosts) PetHostChoice(host, snippet(label, max: 40)!, current: host == current)];
});

class PetOverlayActions {
  PetOverlayActions(this.ref);
  final Ref ref;

  Future<Object?> handle(MethodCall call) async {
    final args = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'touch':
        // The floating pet touched: as a touch on the chat page's (it wakes, sleep waits again).
        ref.read(petInteractionProvider.notifier).touch();
        return null;
      case 'askTarget':
      case 'ask':
        return {'error': 'pet_voice_only'};
      case 'voiceStatus':
        return _voiceStatus();
      case 'answer':
        final host = petActionHost(args['host']);
        final event = args['eventId'];
        final session = args['sessionId'];
        final token = args['token'];
        final decision = switch (args['decision']) {
          'allow' => ApprovalDecision.allowOnce,
          'reject' => ApprovalDecision.reject,
          _ => null,
        };
        final kind = args['kind'];
        if (host == null ||
            event is! String ||
            session is! String ||
            token is! int ||
            (kind != 'approval' && kind != 'question') ||
            (kind == 'approval' && decision == null) ||
            (kind == 'question' && args['choice'] is! String)) {
          return {'result': 'failed'};
        }
        final result = await ref
            .read(chatAlertsProvider.notifier)
            .answerFromPet(
              host,
              event,
              sessionId: session,
              token: token,
              decision: kind == 'approval' ? decision : null,
              choice: kind == 'question' ? args['choice'] as String : null,
            );
        return {'result': result.name};
      case 'transcribe':
        return _transcribe(args['wav']);
      case 'switchHost':
        final host = petActionHost(args['host']);
        if (host == null || !ref.read(petHostChoicesProvider).any((h) => h.host == host)) return false;
        ref.read(activeHostProvider.notifier).select(host);
        return true;
      case 'stop':
        final host = petActionHost(args['host']);
        final session = args['sessionId'];
        if (host != ref.read(activeHostProvider) || session is! String) return false;
        final target = ref.read(petStateProvider).target;
        if (target != PetTarget(host!, session)) return false;
        final chat = ref.read(chatProvider(session).notifier);
        if (!await chat.waitForSync() || !ref.mounted || ref.read(activeHostProvider) != host) return false;
        final returned = await chat.cancel();
        if (ref.mounted) {
          for (final prompt in returned) {
            ref
                .read(composeInboxProvider.notifier)
                .push(ComposeRequest(text: prompt.text, attachments: prompt.attachments));
          }
        }
        return true;
      default:
        return null;
    }
  }

  Future<Map<String, Object?>> _voiceStatus() async {
    final voice = await _voice();
    return {
      'voice': ref.read(localConnectionProvider).value?.client.mux.generation == null
          ? 'off'
          : voice == null
          ? 'missing'
          : 'ready',
    };
  }

  /// Only the phone's installed SenseVoice model. A remote or cloud selection
  /// must never silently receive a recording from the floating microphone.
  Future<(DshClient, SpeechCatalog, MuxGeneration)?> _voice() async {
    final client = ref.read(localConnectionProvider).value?.client;
    final generation = client?.mux.generation;
    if (client == null || generation == null) return null;
    try {
      final catalog = await client.speechCatalog().timeout(const Duration(seconds: 4));
      if (!ref.mounted ||
          !identical(ref.read(localConnectionProvider).value?.client, client) ||
          !identical(generation, client.mux.generation)) {
        return null;
      }
      final model = catalog?.providers
          .where((p) => p.id == voiceModelProviderId && p.location == 'host-local' && p.usable)
          .firstOrNull;
      return model == null ? null : (client, catalog!, generation);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Object?>> _transcribe(Object? wav) async {
    final voice = await _voice();
    if (voice == null) return {'problem': appL10n.petActionVoiceMissing};
    if (wav is! Uint8List || wav.length < 9644 || wav.length > voice.$2.maxAudioBytes) {
      return {'problem': appL10n.chatVoiceNotHeard};
    }
    try {
      final result = await voice.$1.transcribe(wav, providerId: voiceModelProviderId, language: voice.$2.language);
      if (!ref.mounted ||
          !identical(ref.read(localConnectionProvider).value?.client, voice.$1) ||
          !identical(voice.$3, voice.$1.mux.generation)) {
        return {'problem': appL10n.commonEngineUnreachable};
      }
      return {'text': result.text};
    } catch (_) {
      return {'problem': appL10n.chatVoiceNotHeard};
    }
  }
}

final petOverlayActionsProvider = Provider<PetOverlayActions>((ref) => PetOverlayActions(ref));

final petOverlayActionBridgeProvider = Provider<void>((ref) {
  final channel = ref.watch(petOverlayChannelProvider);
  final actions = ref.watch(petOverlayActionsProvider);
  channel.setActionHandler(actions.handle);
  ref.onDispose(() => channel.setActionHandler(null));
});
