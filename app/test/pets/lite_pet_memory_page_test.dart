import 'package:dsh_app/pets/lite_pet_memory.dart';
import 'package:dsh_app/pets/pet_prefs.dart';
import 'package:dsh_app/pets/pet_state.dart' show noPetId;
import 'package:dsh_app/ui/pets/pet_history_page.dart';
import 'package:dsh_app/ui/pets/pet_persona_memory_page.dart';
import 'package:dsh_app/ui/shell/drawer_pet_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

class _PetPrefs extends PetPrefsController {
  @override
  PetPrefs build() => const PetPrefs(packId: noPetId, loaded: true);
}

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
  for (final fromDrawer in [true, false]) {
    testWidgets('${fromDrawer ? 'drawer' : 'persona'} opens the pet private history', (tester) async {
      final store = _Memory();
      store.history.addAll([
        LitePetMessage(LitePetRole.user, '今天出去散步', DateTime(2026, 12, 21, 10)),
        LitePetMessage(LitePetRole.pet, '好呀，一起走走', DateTime(2026, 12, 21, 10, 1)),
      ]);
      addTearDown(store.dispose);
      var closed = 0;
      await tester.pumpWidget(
        goldenApp(
          home: fromDrawer ? Scaffold(body: DrawerPetCard(onClose: () => closed++)) : const PetPersonaMemoryPage(),
          brightness: Brightness.light,
          overrides: [
            litePetMemoryProvider.overrideWith((ref) async => store),
            petPrefsProvider.overrideWith(_PetPrefs.new),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('对话详情'), findsNothing);
      if (fromDrawer) expect(find.text('记忆'), findsNothing);
      await tester.tap(find.text('宠物对话历史'));
      await tester.pumpAndSettle();
      expect(find.byType(PetHistoryPage), findsOneWidget);
      expect(find.text('今天出去散步'), findsOneWidget);
      expect(find.text('好呀，一起走走'), findsOneWidget);
      expect(tester.getTopLeft(find.text('好呀，一起走走')).dy, lessThan(tester.getTopLeft(find.text('今天出去散步')).dy));
      expect(closed, fromDrawer ? 1 : 0);

      store.history.clear();
      store.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('今天出去散步'), findsNothing);
      expect(find.byType(ListTile), findsNothing);
    });
  }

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
