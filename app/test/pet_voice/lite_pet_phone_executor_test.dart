import 'dart:async';
import 'dart:convert';

import 'package:dsh_app/companion/companion_light.dart';
import 'package:dsh_app/pet_voice/lite_pet_phone_executor.dart';
import 'package:dsh_app/pet_voice/lite_pet_tool_runtime.dart';
import 'package:dsh_app/pets/pet_prefs.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _source = LitePetToolSource(id: 'pet-user-1234', revision: 1730000000000000, text: '打开日历');

Map<String, Object?> _nativeTool(String name) => {
  'name': name,
  'description': 'Call $name.',
  'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
};

String _result(String text) => jsonEncode({
  'result': {
    'content': [
      {'type': 'text', 'text': text},
    ],
  },
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/lite-pet-phone');

  test('catalog exposes separately enabled app, phone, and terminal categories', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return [
        _nativeTool('apps'),
        _nativeTool('open'),
        _nativeTool('screen'),
        _nativeTool('run'),
        _nativeTool('android_shell'),
        _nativeTool('diagnostics'),
        _nativeTool('tap_xy'),
      ];
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
    var prefs = const PetPrefs(loaded: true, packId: 'custom', allowAppLaunch: true, allowPhoneActions: false);
    final executor = LitePetPhoneCapabilityExecutor(readPrefs: () => prefs, channel: channel, isAndroid: true);
    await executor.loadCatalog();
    final appTools = executor.toolsFor({LitePetCapabilityCategory.appLaunch});
    expect(appTools.map((e) => e.definition.name), ['pet_phone_apps', 'pet_phone_open']);
    expect(executor.toolsFor({LitePetCapabilityCategory.phoneActions}), isEmpty);
    prefs = prefs.copyWith(allowPhoneActions: true);
    expect(executor.toolsFor({LitePetCapabilityCategory.phoneActions}).map((e) => e.definition.name), [
      'pet_phone_screen',
      'pet_phone_run',
    ]);
    expect(executor.canExecute(LitePetCapabilityCategory.localTerminal), isFalse);
    prefs = prefs.copyWith(allowLocalTerminal: true);
    expect(executor.toolsFor({LitePetCapabilityCategory.localTerminal}).map((e) => e.definition.name), [
      'pet_phone_android_shell',
    ]);
    expect(calls, ['companionPhoneTools']);
  });

  test('begin, invoke and end are tied to the actual current pet source', () async {
    final calls = <MethodCall>[];
    const source = LitePetToolSource(id: 'pet-anchor', revision: 1730000000000000, text: '打开日历');
    const prefs = PetPrefs(loaded: true, packId: 'custom', allowAppLaunch: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'companionPhoneBegin' => {'decision': 'allowed-once'},
        'companionPhoneCall' => _result('Calendar opened'),
        _ => null,
      };
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
    final executor = LitePetPhoneCapabilityExecutor(readPrefs: () => prefs, channel: channel, isAndroid: true);
    final run = executor.bindRun(source, cancellation: Completer<void>().future, isCurrent: () => true);
    final result = await run.execute(
      const CompanionAgentToolCall(id: 'model-id', name: 'pet_phone_open', input: {'app': 'calendar'}),
      cancelled: () => false,
    );
    expect(jsonDecode(result.content), {'nativeResult': 'Calendar opened'});
    await (run as LitePetCapabilityRunCloser).close(stopped: false);
    expect(calls.map((call) => call.method), ['companionPhoneBegin', 'companionPhoneCall', 'companionPhoneEnd']);
    expect(calls[0].arguments, {
      'sessionId': startsWith('companion:lite-pet:pet-anchor:'),
      'runId': isA<String>(),
      'sourceId': source.id,
      'sourceRev': source.revision,
      'sourceText': source.text,
      'firstTool': 'open',
    });
    expect(calls[1].arguments, {
      'sessionId': calls[0].arguments is Map ? (calls[0].arguments as Map)['sessionId'] : null,
      'runId': (calls[0].arguments as Map)['runId'],
      'callId': isA<String>(),
      'name': 'open',
      'arguments': {'app': 'calendar'},
    });
    expect((calls.last.arguments as Map)['stopped'], isFalse);
  });

  test('cancellation ends the exact run as stopped and suppresses late native output', () async {
    final cancellation = Completer<void>();
    final callStarted = Completer<void>();
    final end = Completer<void>();
    final calls = <String>[];
    const prefs = PetPrefs(loaded: true, packId: 'custom', allowAppLaunch: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'companionPhoneBegin') return {'decision': 'allowed-once'};
      if (call.method == 'companionPhoneCall') {
        callStarted.complete();
        await cancellation.future;
        return _result('late app data');
      }
      if (call.method == 'companionPhoneEnd') {
        if ((call.arguments as Map)['stopped'] == true) end.complete();
        return null;
      }
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
    final executor = LitePetPhoneCapabilityExecutor(readPrefs: () => prefs, channel: channel, isAndroid: true);
    final run = executor.bindRun(_source, cancellation: cancellation.future, isCurrent: () => true);
    final pending = run.execute(
      const CompanionAgentToolCall(id: 'model-id', name: 'pet_phone_open', input: {'app': 'calendar'}),
      cancelled: () => cancellation.isCompleted,
    );
    await callStarted.future;
    cancellation.complete();
    await end.future;
    final result = await pending;
    expect(calls, ['companionPhoneBegin', 'companionPhoneCall', 'companionPhoneEnd']);
    expect((jsonDecode(result.content) as Map)['code'], 'pet_run_stopped');
    expect(result.content, isNot(contains('late app data')));
  });

  test('fresh preference revocation stops before the native action', () async {
    final calls = <String>[];
    var prefs = const PetPrefs(loaded: true, packId: 'custom', allowAppLaunch: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'companionPhoneBegin') {
        prefs = prefs.copyWith(allowAppLaunch: false);
        return {'decision': 'allowed-once'};
      }
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
    final executor = LitePetPhoneCapabilityExecutor(readPrefs: () => prefs, channel: channel, isAndroid: true);
    final run = executor.bindRun(_source, cancellation: Completer<void>().future, isCurrent: () => true);
    final result = await run.execute(
      const CompanionAgentToolCall(id: 'model-id', name: 'pet_phone_open', input: {'app': 'calendar'}),
      cancelled: () => false,
    );
    expect(calls, ['companionPhoneBegin', 'companionPhoneEnd']);
    expect((jsonDecode(result.content) as Map)['code'], 'pet_run_stopped');
    expect((calls.isNotEmpty), isTrue);
  });

  test('native denial and channel error never invoke a phone action', () async {
    final calls = <String>[];
    const prefs = PetPrefs(loaded: true, packId: 'custom', allowAppLaunch: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'companionPhoneBegin') return {'reason': 'busy'};
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
    final executor = LitePetPhoneCapabilityExecutor(readPrefs: () => prefs, channel: channel, isAndroid: true);
    final run = executor.bindRun(_source, cancellation: Completer<void>().future, isCurrent: () => true);
    final denied = await run.execute(
      const CompanionAgentToolCall(id: 'm', name: 'pet_phone_open', input: {'app': 'calendar'}),
      cancelled: () => false,
    );
    expect(denied.isError, isTrue);
    expect(calls, ['companionPhoneBegin', 'companionPhoneEnd']);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'companionPhoneBegin') return {'decision': 'allowed-once'};
      throw PlatformException(code: 'native_failure');
    });
    final errored = executor.bindRun(_source, cancellation: Completer<void>().future, isCurrent: () => true);
    final failure = await errored.execute(
      const CompanionAgentToolCall(id: 'm2', name: 'pet_phone_open', input: {'app': 'calendar'}),
      cancelled: () => false,
    );
    expect(failure.isError, isTrue);
    await (errored as LitePetCapabilityRunCloser).close(stopped: false);
    expect(calls, contains('companionPhoneCall'));
  });

  test('non-Android executor advertises no capabilities', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return [_nativeTool('open')];
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
    const prefs = PetPrefs(loaded: true, packId: 'custom', allowAppLaunch: true);
    final executor = LitePetPhoneCapabilityExecutor(readPrefs: () => prefs, channel: channel, isAndroid: false);
    await executor.loadCatalog();
    expect(executor.canExecute(LitePetCapabilityCategory.appLaunch), isFalse);
    expect(executor.toolsFor({LitePetCapabilityCategory.appLaunch}), isEmpty);
    expect(executor.canExecute(LitePetCapabilityCategory.localTerminal), isFalse);
    expect(executor.toolsFor({LitePetCapabilityCategory.localTerminal}), isEmpty);
    expect(calls, isEmpty);
  });

  test('local terminal stays unavailable outside Android even when enabled', () async {
    const prefs = PetPrefs(loaded: true, packId: 'custom', allowAppLaunch: true, allowLocalTerminal: true);
    final executor = LitePetPhoneCapabilityExecutor(readPrefs: () => prefs, channel: channel, isAndroid: false);
    await executor.loadCatalog();
    expect(executor.canExecute(LitePetCapabilityCategory.localTerminal), isFalse);
    expect(executor.toolsFor({LitePetCapabilityCategory.localTerminal}), isEmpty);
  });
}
