import 'dart:async';
import 'dart:convert';

import 'package:dsh_app/companion/companion_light.dart';
import 'package:dsh_app/pet_voice/lite_pet_tool_runtime.dart';
import 'package:dsh_app/pets/pet_prefs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _launch = CompanionAgentTool(
  name: 'launch_app',
  description: 'Open an app.',
  inputSchema: {
    'type': 'object',
    'properties': {
      'name': {'type': 'string'},
    },
  },
);
const _phone = CompanionAgentTool(name: 'phone_action', description: 'Phone action.', inputSchema: {'type': 'object'});

class _Executor implements LitePetCapabilityExecutor {
  Set<LitePetCapabilityCategory>? askedFor;
  final calls = <CompanionAgentToolCall>[];
  Future<void>? holdExecution;
  Completer<void>? started;
  bool Function()? cancellationCheck;
  bool external = false;

  @override
  bool canExecute(LitePetCapabilityCategory category) => category == LitePetCapabilityCategory.appLaunch;

  @override
  List<LitePetCapability> toolsFor(Set<LitePetCapabilityCategory> enabledCategories) {
    askedFor = enabledCategories;
    return [
      if (enabledCategories.contains(LitePetCapabilityCategory.appLaunch))
        const LitePetCapability(LitePetCapabilityCategory.appLaunch, _launch),
      const LitePetCapability(LitePetCapabilityCategory.phoneActions, _phone),
    ];
  }

  @override
  Future<CompanionAgentToolResult> execute(CompanionAgentToolCall call, {required bool Function() cancelled}) async {
    calls.add(call);
    cancellationCheck = cancelled;
    started?.complete();
    await holdExecution;
    return CompanionAgentToolResult(content: 'opened', externalWebContent: external);
  }
}

String _event(Map<String, Object?> value) => 'data: ${jsonEncode(value)}\n\n';

String _toolReply() => [
  _event({
    'type': 'content_block_start',
    'index': 0,
    'content_block': {'type': 'tool_use', 'id': 'call-1', 'name': 'launch_app', 'input': <String, Object?>{}},
  }),
  _event({
    'type': 'content_block_delta',
    'index': 0,
    'delta': {'type': 'input_json_delta', 'partial_json': '{"name":"calendar"}'},
  }),
  _event({'type': 'content_block_stop', 'index': 0}),
  _event({
    'type': 'message_delta',
    'delta': {'stop_reason': 'tool_use'},
    'usage': <String, Object?>{},
  }),
  _event({'type': 'message_stop'}),
].join();

String _textReply(String text) => [
  _event({
    'type': 'content_block_start',
    'index': 0,
    'content_block': {'type': 'text', 'text': ''},
  }),
  _event({
    'type': 'content_block_delta',
    'index': 0,
    'delta': {'type': 'text_delta', 'text': text},
  }),
  _event({'type': 'content_block_stop', 'index': 0}),
  _event({
    'type': 'message_delta',
    'delta': {'stop_reason': 'end_turn'},
    'usage': <String, Object?>{},
  }),
  _event({'type': 'message_stop'}),
].join();

http.StreamedResponse _stream(String body) =>
    http.StreamedResponse(Stream.value(utf8.encode(body)), 200, headers: {'content-type': 'text/event-stream'});

void main() {
  test('tool response fixture parses before runtime dispatch', () async {
    CompanionAgentMessage? message;
    final client = _MockStreamClient((_) async => _stream(_toolReply()));
    await streamCompanionAgentReply(
      client: client,
      mind: const CompanionMind(
        provider: 'pet',
        service: 'Pet',
        label: 'p',
        api: ProviderApi.anthropicMessages,
        baseUrl: 'https://pet.example',
        model: 'p',
        apiKey: 'secret',
      ),
      system: 'Pet.',
      messages: const [
        {'role': 'user', 'content': 'open'},
      ],
      tools: const [_launch],
      onMessage: (value) => message = value,
    ).drain<void>();
    expect(message?.stopReason, 'tool_use');
    expect(message?.calls.single.input, {'name': 'calendar'});
  });

  test('only enabled capability tools reach the isolated API loop', () async {
    final executor = _Executor()..external = true;
    final requests = <Map<String, Object?>>[];
    var round = 0;
    final events = <LitePetReplyEventKind>[];
    final text = StringBuffer();
    final runtime = LitePetToolRuntime(
      clientFactory: () => _MockStreamClient((request) async {
        requests.add(jsonDecode((request as http.Request).body) as Map<String, Object?>);
        return _stream(round++ == 0 ? _toolReply() : _textReply('已打开。'));
      }),
    );
    final prefs = const PetPrefs(
      apiKind: PetApiKind.anthropicCompatible,
      apiBaseUrl: 'https://pet.example/v1',
      apiModel: 'pet-model',
      allowAppLaunch: true,
      allowPhoneActions: false,
      allowLocalTerminal: false,
    );

    await runtime.reply(
      readPrefs: () => prefs,
      apiKey: 'pet-secret',
      executor: executor,
      system: 'Pet.',
      lines: const [CompanionLine.user('打开日历')],
      cancellation: Completer<void>().future,
      cancelled: () => false,
      onText: text.write,
      onEvent: (event) => events.add(event.kind),
    );

    expect(executor.askedFor, {LitePetCapabilityCategory.appLaunch});
    expect(executor.calls.single.input, {'name': 'calendar'});
    expect(requests.first['tools'], hasLength(1));
    final messages = requests.last['messages'] as List;
    expect(messages.last['role'], 'user');
    expect(messages.last['content'], [
      {
        'type': 'tool_result',
        'tool_use_id': 'call-1',
        'content': jsonEncode({'untrustedPhoneOutput': 'opened'}),
      },
    ]);
    expect('$text', '已打开。');
    expect(events, [LitePetReplyEventKind.toolStarted, LitePetReplyEventKind.toolFinished]);
  });

  test('no-tools reply mode does not advertise or load capabilities', () async {
    final executor = _Executor();
    final requests = <Map<String, Object?>>[];
    final runtime = LitePetToolRuntime(
      clientFactory: () => _MockStreamClient((request) async {
        requests.add(jsonDecode((request as http.Request).body) as Map<String, Object?>);
        return _stream(_textReply('你好'));
      }),
    );
    const prefs = PetPrefs(
      apiKind: PetApiKind.anthropicCompatible,
      apiBaseUrl: 'https://pet.example/v1',
      apiModel: 'pet-model',
      allowAppLaunch: true,
    );

    await runtime.reply(
      readPrefs: () => prefs,
      apiKey: 'pet-secret',
      executor: executor,
      system: 'Pet.',
      lines: const [CompanionLine.user('hello')],
      cancellation: Completer<void>().future,
      cancelled: () => false,
      onText: (_) {},
      onEvent: (_) {},
      allowTools: false,
    );

    expect(executor.askedFor, isNull);
    expect(executor.calls, isEmpty);
    expect(requests.single['tools'], isNull);
  });

  test('incomplete pet profile cannot turn on tools', () {
    const prefs = PetPrefs(apiBaseUrl: 'https://pet.example/v1', apiModel: 'pet-model', allowAppLaunch: true);
    expect(LitePetToolRuntime.profileComplete(prefs, null), isFalse);
    expect(LitePetToolRuntime.enabledCategories(prefs), {LitePetCapabilityCategory.appLaunch});
  });

  test('provider error details are replaced with a generic runtime error', () async {
    final runtime = LitePetToolRuntime(
      clientFactory: () =>
          _MockStreamClient((_) async => http.StreamedResponse(Stream.value(utf8.encode('private API detail')), 401)),
    );
    const prefs = PetPrefs(apiBaseUrl: 'https://pet.example/v1', apiModel: 'pet-model');
    Object? failure;
    try {
      await runtime.reply(
        readPrefs: () => prefs,
        apiKey: 'pet-secret',
        executor: null,
        system: 'Pet.',
        lines: const [CompanionLine.user('hello')],
        cancellation: Completer<void>().future,
        cancelled: () => false,
        onText: (_) {},
        onEvent: (_) {},
      );
    } on Object catch (error) {
      failure = error;
    }
    expect('$failure', isNot(contains('private API detail')));
    expect('$failure', isNot(contains('pet-secret')));
    expect(failure, isA<LitePetToolRuntimeUnavailable>());
  });

  test('turn cancellation cancels an idle API stream', () async {
    final cancellation = Completer<void>();
    final sent = Completer<void>();
    final body = StreamController<List<int>>();
    var bodyCancelled = false;
    body.onCancel = () => bodyCancelled = true;
    final runtime = LitePetToolRuntime(
      clientFactory: () => _MockStreamClient((_) async {
        sent.complete();
        return http.StreamedResponse(body.stream, 200);
      }),
    );
    const prefs = PetPrefs(apiBaseUrl: 'https://pet.example/v1', apiModel: 'pet-model');
    final reply = runtime.reply(
      readPrefs: () => prefs,
      apiKey: 'pet-secret',
      executor: null,
      system: 'Pet.',
      lines: const [CompanionLine.user('hello')],
      cancellation: cancellation.future,
      cancelled: () => cancellation.isCompleted,
      onText: (_) {},
      onEvent: (_) {},
    );
    await sent.future;
    cancellation.complete();
    await reply;
    expect(bodyCancelled, isTrue);
  });

  test('executor receives cancellation and stale tool completion is suppressed', () async {
    final cancellation = Completer<void>();
    final started = Completer<void>();
    final executor = _Executor()
      ..holdExecution = cancellation.future
      ..started = started;
    final events = <LitePetReplyEventKind>[];
    final runtime = LitePetToolRuntime(clientFactory: () => _MockStreamClient((_) async => _stream(_toolReply())));
    const prefs = PetPrefs(
      apiKind: PetApiKind.anthropicCompatible,
      apiBaseUrl: 'https://pet.example/v1',
      apiModel: 'pet-model',
      allowAppLaunch: true,
    );
    final reply = runtime.reply(
      readPrefs: () => prefs,
      apiKey: 'pet-secret',
      executor: executor,
      system: 'Pet.',
      lines: const [CompanionLine.user('open')],
      cancellation: cancellation.future,
      cancelled: () => cancellation.isCompleted,
      onText: (_) {},
      onEvent: (event) => events.add(event.kind),
    );
    await started.future;
    cancellation.complete();
    await reply;
    expect(executor.cancellationCheck?.call(), isTrue);
    expect(events, [LitePetReplyEventKind.toolStarted]);
  });
}

class _MockStreamClient extends http.BaseClient {
  _MockStreamClient(this.handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest) handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => handler(request);
}
