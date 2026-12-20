import 'package:dsh_app/pets/lite_pet_memory.dart';
import 'package:dsh_app/ui/pets/pet_persona_memory_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

class _Memory extends ChangeNotifier implements LitePetMemory {
  @override
  final persona = const LitePetPersona(name: '栗子');
  @override
  final history = <LitePetMessage>[];
  @override
  final memories = [LitePetFact(1, '喜欢鲸鱼', DateTime(2026))];
  @override
  final interactions = <LitePetInteraction>[];
  @override
  final mood = LitePetMood.calm;

  @override
  Future<void> clearAllMemory() async {
    memories.clear();
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('clear requires confirmation and retains the persona', (tester) async {
    final store = _Memory();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      goldenApp(
        home: const PetPersonaMemoryPage(),
        brightness: Brightness.light,
        overrides: [litePetMemoryProvider.overrideWith((ref) async => store)],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('栗子'), findsOneWidget);

    final clear = find.text('清除宠物记忆');
    await tester.scrollUntilVisible(clear, 150);
    await tester.ensureVisible(clear);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(store.memories.single.text, '喜欢鲸鱼');

    await tester.tap(clear);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(store.memories, isEmpty);
    expect(store.persona.name, '栗子');
  });
}
