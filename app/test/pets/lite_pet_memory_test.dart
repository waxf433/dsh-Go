import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/pets/lite_pet_memory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late Directory petRoot;
  late LitePetMemory pet;
  final now = DateTime(2026, 12, 20, 12);
  const persona = LitePetPersona(
    name: '舒布',
    personality: '好奇',
    speechStyle: '简短',
    userAddress: '朋友',
    boundaries: '不做未经允许的操作',
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('lite-pet-test-');
    petRoot = Directory('${root.path}/lite-pet');
    pet = await LitePetMemory.open(petRoot, now: () => now);
  });

  tearDown(() async {
    pet.dispose();
    await root.delete(recursive: true);
  });

  test('queues concurrent changes, keeps immutable lists, and reloads its own state', () async {
    await Future.wait([
      pet.savePersona(persona),
      pet.appendMessage(LitePetRole.user, '你好！'),
      pet.appendMessage(LitePetRole.pet, '你好，朋友！'),
      pet.appendMessage(LitePetRole.user, '  '),
      pet.addMemory('  喜欢鲸鱼  '),
      pet.addMemory('喜欢鲸鱼'),
      pet.recordInteraction(LitePetInteractionKind.wake),
      pet.recordInteraction(LitePetInteractionKind.proactive),
      pet.setMood(LitePetMood.happy),
    ]);
    expect(() => pet.history.clear(), throwsUnsupportedError);
    expect(() => pet.memories.clear(), throwsUnsupportedError);
    expect(() => pet.interactions.clear(), throwsUnsupportedError);

    pet.dispose();
    pet = await LitePetMemory.open(petRoot, now: () => now);
    expect(pet.persona.name, persona.name);
    expect(pet.persona.personality, persona.personality);
    expect(pet.persona.speechStyle, persona.speechStyle);
    expect(pet.persona.userAddress, persona.userAddress);
    expect(pet.persona.boundaries, persona.boundaries);
    expect(pet.history.map((item) => item.role), [LitePetRole.user, LitePetRole.pet]);
    expect(pet.history.map((item) => item.text), ['你好！', '你好，朋友！']);
    expect(pet.history.map((item) => item.at), [now, now]);
    expect(pet.memories.single.text, '喜欢鲸鱼');
    expect(pet.memories.single.at, now);
    expect(pet.interactions.map((item) => item.kind), [LitePetInteractionKind.wake, LitePetInteractionKind.proactive]);
    expect(pet.interactions.map((item) => item.at), [now, now]);
    expect(pet.mood, LitePetMood.happy);

    final removed = pet.memories.single.id;
    await pet.removeMemory(removed);
    await pet.addMemory('喜欢散步');
    expect(pet.memories.single.id, isNot(removed));
  });

  test('explicit backup and restore replace only pet state, not sibling stores', () async {
    final siblings = [File('${root.path}/companion/memory.sqlite'), File('${root.path}/ordinary-chat/messages.json')];
    for (final file in siblings) {
      await file.create(recursive: true);
      await file.writeAsString('existing data');
    }
    await pet.savePersona(persona);
    await pet.appendMessage(LitePetRole.user, '之前的对话');
    await pet.addMemory('喜欢鲸鱼');
    await pet.recordInteraction(LitePetInteractionKind.pet);
    await pet.setMood(LitePetMood.sleepy);

    final backup = File('${root.path}/exports/pet$litePetMemoryBackupSuffix');
    await pet.exportBackup(backup);
    final exported = await backup.readAsString();
    expect(exported, isNot(contains('existing data')));

    await pet.clearAllMemory();
    expect(pet.persona.name, persona.name);
    expect(pet.history, isEmpty);
    expect(pet.memories, isEmpty);
    expect(pet.interactions, isEmpty);
    expect(pet.mood, LitePetMood.calm);
    await pet.savePersona(pet.persona.copyWith(name: '改名'));
    await pet.appendMessage(LitePetRole.user, '之后的对话');

    var notifications = 0;
    pet.addListener(() => notifications++);
    await pet.restoreBackup(backup);
    expect(notifications, 1);
    expect(pet.persona.name, persona.name);
    expect(pet.history.single.text, '之前的对话');
    expect(pet.memories.single.text, '喜欢鲸鱼');
    expect(pet.interactions.single.kind, LitePetInteractionKind.pet);
    expect(pet.mood, LitePetMood.sleepy);
    expect(await File('${petRoot.path}/memory.json').readAsString(), exported);
    for (final file in siblings) {
      expect(await file.readAsString(), 'existing data');
    }
  });

  test('invalid, unrelated, future-version and oversized backups leave archive untouched', () async {
    await pet.savePersona(persona);
    final archive = File('${petRoot.path}/memory.json');
    final previous = await archive.readAsString();
    final json = jsonDecode(previous) as Map<String, dynamic>;
    final backup = File('${root.path}/incoming$litePetMemoryBackupSuffix');
    for (final invalid in [
      '<not JSON>',
      '{"sessions": []}',
      jsonEncode({...json, 'version': 2}),
      jsonEncode({
        ...json,
        'history': [1],
      }),
      jsonEncode({...json, 'mood': 'unknown'}),
    ]) {
      await backup.writeAsString(invalid);
      await expectLater(pet.restoreBackup(backup), throwsFormatException);
      expect(pet.persona.name, persona.name);
      expect(await archive.readAsString(), previous);
    }
    final oversized = await backup.open(mode: FileMode.write);
    await oversized.truncate(litePetMemoryMaxBackupBytes + 1);
    await oversized.close();
    await expectLater(pet.restoreBackup(backup), throwsFormatException);
    expect(await archive.readAsString(), previous);

    await pet.recordInteraction(LitePetInteractionKind.tap);
    expect(pet.interactions.single.kind, LitePetInteractionKind.tap);
  });

  test('late reply and interaction cannot revive cleared or replaced history', () async {
    var anchor = (await pet.appendMessage(LitePetRole.user, 'first'))!;
    final clearing = pet.clearAllMemory();
    expect(await pet.appendMessage(LitePetRole.pet, 'late reply', after: anchor), isNull);
    await pet.recordInteraction(LitePetInteractionKind.chat, after: anchor);
    await clearing;
    expect(pet.history, isEmpty);
    expect(pet.interactions, isEmpty);

    anchor = (await pet.appendMessage(LitePetRole.user, 'second'))!;
    expect(await pet.appendMessage(LitePetRole.pet, 'on time', after: anchor), isNotNull);
    final backup = File('${root.path}/pet$litePetMemoryBackupSuffix');
    await pet.exportBackup(backup);
    await pet.restoreBackup(backup);
    expect(await pet.appendMessage(LitePetRole.pet, 'after restore', after: anchor), isNull);
    expect(pet.history.map((item) => item.text), ['second', 'on time']);
  });

  test('failed write does not publish changes or poison the write queue', () async {
    await pet.savePersona(persona);
    final archive = File('${petRoot.path}/memory.json');
    final renamed = await archive.rename('${petRoot.path}/previous.json');
    final obstruction = await Directory(archive.path).create();
    var notifications = 0;
    pet.addListener(() => notifications++);

    await expectLater(pet.setMood(LitePetMood.happy), throwsA(isA<FileSystemException>()));
    expect(pet.mood, LitePetMood.calm);
    expect(notifications, 0);

    await obstruction.delete();
    await renamed.rename(archive.path);
    await pet.setMood(LitePetMood.sleepy);
    expect(pet.mood, LitePetMood.sleepy);
    expect(notifications, 1);
  });
}
