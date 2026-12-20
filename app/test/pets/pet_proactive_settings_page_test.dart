import 'package:dsh_app/pets/pet_prefs.dart';
import 'package:dsh_app/ui/pets/pet_proactive_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  testWidgets('proactive speech is off by default and keeps its pace', (tester) async {
    SharedPreferences.setMockInitialValues({});
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        const PetProactiveSettingsPage(),
        overrides: [petPrefsProvider.overrideWith(() => FixedPetPrefs(const PetPrefs(loaded: true)))],
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(tester.element(find.byType(PetProactiveSettingsPage)));
    expect(container.read(petPrefsProvider).proactiveEnabled, isFalse);
    expect(find.text('主动搭话'), findsWidgets);
    expect(find.text('安静时段'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pet-proactive-enabled')));
    await tester.pumpAndSettle();
    expect(container.read(petPrefsProvider).proactiveEnabled, isTrue);

    await tester.tap(find.byKey(const ValueKey('pet-proactive-frequency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('少').last);
    await tester.pumpAndSettle();
    expect(container.read(petPrefsProvider).proactiveFrequency, PetProactiveFrequency.low);
  });
}
