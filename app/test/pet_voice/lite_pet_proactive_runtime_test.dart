import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/companion/companion_light.dart';
import 'package:dsh_app/pet_voice/lite_pet_proactive_runtime.dart';
import 'package:dsh_app/pets/lite_pet_memory.dart';
import 'package:dsh_app/pets/pet_prefs.dart';
import 'package:flutter_test/flutter_test.dart';

class _Ledger implements LitePetProactiveLedger {
  String? value;
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<String?> read() async {
    if (failRead) throw const FileSystemException('offline');
    return value;
  }

  @override
  Future<void> write(String json) async {
    if (failWrite) throw const FileSystemException('offline');
    value = json;
  }
}

void main() {
  late Directory root;
  late LitePetMemory memory;
  late _Ledger ledger;
  late DateTime time;
  late LitePetProactiveRuntime runtime;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('pet-proactive-test-');
    memory = await LitePetMemory.open(Directory('${root.path}/memory'));
    await memory.savePersona(
      const LitePetPersona(name: '舒布', personality: '好奇', speechStyle: '简短', userAddress: '朋友', boundaries: '不操作设备'),
    );
    await memory.appendMessage(LitePetRole.user, '我喜欢海豚');
    await memory.appendMessage(LitePetRole.pet, '我也喜欢海豚');
    await memory.addMemory('喜欢海豚');
    await memory.setMood(LitePetMood.happy);
    ledger = _Ledger();
    time = DateTime(2026, 12, 21, 12);
    runtime = LitePetProactiveRuntime(ledger: ledger, now: () => time);
  });

  tearDown(() async {
    memory.dispose();
    await root.delete(recursive: true);
  });

  PetPrefs prefs({
    bool enabled = true,
    PetProactiveFrequency frequency = PetProactiveFrequency.normal,
    int quietStart = 0,
    int quietEnd = 0,
  }) => PetPrefs(
    proactiveEnabled: enabled,
    proactiveFrequency: frequency,
    quietStartMinutes: quietStart,
    quietEndMinutes: quietEnd,
  );

  Future<bool> speak({
    PetPrefs? settings,
    Duration idleFor = const Duration(minutes: 6),
    bool Function()? eligible,
    LitePetProactiveGenerate? generate,
    LitePetProactiveDeliver? deliver,
  }) => runtime.trySpeak(
    prefs: settings ?? prefs(),
    memory: memory,
    idleFor: idleFor,
    eligible: eligible ?? () => true,
    generate: generate ?? ({required lines, required system, required current}) async => '嗨！',
    deliver: deliver ?? (text, seconds) async => true,
  );

  test('default off, visibility/policy eligibility, and minimum idle gate', () async {
    var generated = 0;
    Future<String?> generate({
      required List<CompanionLine> lines,
      required String system,
      required bool Function() current,
    }) async {
      generated++;
      return '嗨';
    }

    expect(await speak(settings: prefs(enabled: false), generate: generate), isFalse);
    expect(await speak(eligible: () => false, generate: generate), isFalse);
    expect(await speak(idleFor: const Duration(minutes: 4), generate: generate), isFalse);
    expect(generated, 0);
  });

  test('quiet hours block cross-midnight and same-day windows', () async {
    time = DateTime(2026, 12, 21, 23, 30);
    expect(
      await speak(
        settings: prefs(quietStart: 22 * 60, quietEnd: 7 * 60),
      ),
      isFalse,
    );
    time = DateTime(2026, 12, 22, 6, 59);
    expect(
      await speak(
        settings: prefs(quietStart: 22 * 60, quietEnd: 7 * 60),
      ),
      isFalse,
    );
    time = DateTime(2026, 12, 22, 12);
    expect(
      await speak(
        settings: prefs(quietStart: 9 * 60, quietEnd: 17 * 60),
      ),
      isFalse,
    );
  });

  test('uses cadence gap and daily cap', () async {
    final calls = <DateTime>[];
    Future<bool> deliver(String text, int seconds) async {
      calls.add(time);
      return true;
    }

    final high = prefs(frequency: PetProactiveFrequency.high);
    for (var i = 0; i < 12; i++) {
      expect(await speak(settings: high, deliver: deliver), isTrue);
      time = time.add(const Duration(minutes: 30));
    }
    expect(await speak(settings: high, deliver: deliver), isFalse);
    expect(calls, hasLength(12));
    expect(calls.last.difference(calls.first), const Duration(hours: 5, minutes: 30));
  });

  test('suppresses a stale asynchronous reply after eligibility changes', () async {
    final finish = Completer<String?>();
    var allowed = true;
    var delivered = false;
    final pending = speak(
      eligible: () => allowed,
      generate: ({required lines, required system, required current}) => finish.future,
      deliver: (text, seconds) async {
        delivered = true;
        return true;
      },
    );
    await Future<void>.delayed(Duration.zero);
    allowed = false;
    runtime.cancel();
    await Future<void>.delayed(Duration.zero);
    finish.complete('迟到的回复');
    expect(await pending, isFalse);
    expect(delivered, isFalse);
  });

  test('generator receives exactly pet persona, memory, mood and private history', () async {
    String? capturedSystem;
    List<CompanionLine>? capturedLines;
    final result = await speak(
      generate: ({required List<CompanionLine> lines, required String system, required bool Function() current}) async {
        capturedLines = lines;
        capturedSystem = system;
        return '你好';
      },
    );
    expect(result, isTrue);
    expect(capturedLines!.map((line) => [line.role, line.text]).toList(), [
      ['user', '我喜欢海豚'],
      ['assistant', '我也喜欢海豚'],
    ]);
    final context = jsonDecode(capturedSystem!) as Map<String, dynamic>;
    expect(context.keys.toSet(), {
      'instruction',
      'persona',
      'memories',
      'mood',
      'localTime',
      'idleMinutes',
      'activity',
    });
    expect(context['persona'], {
      'name': '舒布',
      'personality': '好奇',
      'speechStyle': '简短',
      'userAddress': '朋友',
      'boundaries': '不操作设备',
    });
    expect(context['memories'], ['喜欢海豚']);
    expect(context['mood'], 'happy');
    expect(context['localTime'], '12:00');
    expect(context['idleMinutes'], 6);
    expect(context['activity'], contains('chat page'));
    expect(capturedSystem, isNot(contains('screen')));
  });

  test('enforces the configured minimum gap between deliveries', () async {
    final high = prefs(frequency: PetProactiveFrequency.high);
    expect(await speak(settings: high), isTrue);
    time = time.add(const Duration(minutes: 29));
    expect(await speak(settings: high), isFalse);
    time = time.add(const Duration(minutes: 1));
    expect(await speak(settings: high), isTrue);
  });

  test('ledger read and write faults fail closed', () async {
    ledger.failRead = true;
    expect(await speak(), isFalse);
    ledger.failRead = false;
    ledger.failWrite = true;
    var delivered = false;
    expect(
      await speak(
        deliver: (text, seconds) async {
          delivered = true;
          return true;
        },
      ),
      isFalse,
    );
    expect(delivered, isFalse);
    ledger.failWrite = false;
    ledger.value = '{bad';
    expect(await speak(), isFalse);
  });
}
