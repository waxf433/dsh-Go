import 'dart:async';

import 'package:dsh_app/links/launcher_entries.dart';
import 'package:dsh_app/notify/chat_alerts.dart';
import 'package:dsh_app/pets/pet_overlay_actions.dart';
import 'package:dsh_app/pets/pet_signals.dart';
import 'package:dsh_app/pets/pet_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../notify/support.dart' show session;

class _Mux extends DshMux {
  _Mux(super.carrier);
  MuxGeneration? current = const MuxGeneration(1, 'pet-client', '/tmp');
  @override
  MuxGeneration? get generation => current;
  @override
  Stream<DshConnectionState> get states => const Stream.empty();
}

class _Client extends DshClient {
  _Client() : super(DshConnection(Uri.parse('http://127.0.0.1:9')));
  late final testMux = _Mux(carrier);
  @override
  DshMux get mux => testMux;
  final prompts = <(String, String, String?)>[];
  bool fail = false;
  bool running = false;
  @override
  Stream<DshEvent> watch(String id, {WatchOptions options = const WatchOptions()}) async* {
    yield SessionSnapshotEvent.fromJson(id, {
      'header': {'id': id},
      'cursor': -1,
      'records': <Object?>[],
      'projections': {'asOfSeq': -1, 'values': <String, Object?>{}},
      'running': running,
    });
    await Completer<void>().future;
  }

  @override
  Future<String> prompt(
    String sessionId,
    String text, {
    List<PromptImage> images = const [],
    List<String> fileReceiptIds = const [],
    String? requestId,
    PromptMode mode = PromptMode.queue,
    String? timeZone,
  }) async {
    prompts.add((sessionId, text, requestId));
    if (fail) throw const DshRemoteException('network', 'offline');
    return requestId ?? 'r';
  }
}

class _Local extends LocalConnectionController {
  @override
  Future<HostConnection?> build() async => null;
}

class _Sessions extends SessionsController {
  int creates = 0;
  final list = [session('existing', title: 'Work')];
  Completer<String>? creation;
  @override
  Future<List<SessionSummary>> build() async => list;
  @override
  Future<String> create({
    bool autoApprove = true,
    String? agentPreset,
    void Function(String?, String)? onPresetFallback,
  }) async {
    creates++;
    return creation?.future ?? 'new-chat';
  }
}

class _Host extends ActiveHostController {
  @override
  HostRef build() => HostRef.local;
  @override
  void select(HostRef host) {
    state = host;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Client client;
  late ProviderContainer container;
  late _Sessions sessions;
  late PetOverlayActions actions;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    client = _Client();
    sessions = _Sessions();
    container = ProviderContainer(
      overrides: [
        activeHostProvider.overrideWith(_Host.new),
        localConnectionProvider.overrideWith(_Local.new),
        activeConnectionProvider.overrideWithValue(AsyncData(HostConnection(client: client, isLocal: true))),
        sessionsProvider.overrideWith(() => sessions),
        petStateProvider.overrideWithValue(const PetState(target: PetTarget(HostRef.local, 'existing'))),
      ],
    );
    await container.read(sessionsProvider.future);
    actions = container.read(petOverlayActionsProvider);
  });

  tearDown(() async {
    container.dispose();
    await client.close();
  });

  test('legacy keyboard calls cannot offer, create, or prompt ordinary sessions', () async {
    for (final fresh in [false, true]) {
      expect(await actions.handle(const MethodCall('askTarget')), {'error': 'pet_voice_only'});
      expect(
        await actions.handle(
          MethodCall('ask', {
            'offer': 1,
            'host': HostRef.local.encode(),
            'sessionId': 'existing',
            'fresh': fresh,
            'text': 'hello from pet',
          }),
        ),
        {'error': 'pet_voice_only'},
      );
    }
    expect(sessions.creates, 0);
    expect(client.prompts, isEmpty);
  });

  test('malformed action host never silently becomes local', () {
    for (final input in [null, '', '{}', '{"kind":"other","id":"x"}', '{"kind":"local","id":"x"}']) {
      expect(petActionHost(input), isNull);
    }
  });

  test('voice capability query exposes no ordinary session targets', () async {
    expect(await actions.handle(const MethodCall('voiceStatus')), {'voice': 'off'});
    expect(sessions.creates, 0);
    expect(client.prompts, isEmpty);
  });

  test('foreground fallback retains typed text without sending it', () {
    final entry = LauncherEntry.parse({'kind': 'new', 'text': 'keep this draft'}) as NewChatEntry;
    expect(entry.text, 'keep this draft');
    expect(entry.voice, false);
  });

  test('only quick ask completion gets a reply preview; merged bubbles drop it', () async {
    final bus = PetEventBus();
    final heard = [];
    final sub = bus.events.listen(heard.add);
    final alert = ChatAlert(
      host: HostRef.local,
      sessionId: 's',
      kind: AlertKind.done,
      key: turnKey,
      title: 'Work',
      text: 'done',
      reply: 'first reply lines',
    );
    bus.alert(alert, DateTime(2026), asked: true);
    bus.alert(alert, DateTime(2026), asked: false);
    expect(heard.first.preview, 'first reply lines');
    expect(heard.last.preview, isNull);
    final bubble = PetBubble(
      id: 'b',
      kind: PetBubbleKind.done,
      target: const PetTarget(HostRef.local, 's'),
      until: DateTime(2026),
      preview: heard.first.preview,
    );
    expect(bubble.toMap()['detail'], 'first reply lines');
    expect(bubble.copyWith(count: 2).toMap().containsKey('detail'), false);
    await sub.cancel();
    bus.dispose();
  });
}
