import 'package:dsh_app/pets/pet_prefs.dart';
import 'package:dsh_app/ui/pets/pet_overlay_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  testWidgets('long-press switch is visible and off until enabled', (tester) async {
    SharedPreferences.setMockInitialValues({});
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        const PetOverlaySettingsPage(),
        overrides: [petPrefsProvider.overrideWith(() => FixedPetPrefs(const PetPrefs(loaded: true)))],
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(PetOverlaySettingsPage)));
    expect(container.read(petPrefsProvider).freeRoam, isFalse);
    final roam = find.byKey(const ValueKey('pet-free-roam'));
    await tester.ensureVisible(roam);
    await tester.tap(roam);
    await tester.pumpAndSettle();
    expect(container.read(petPrefsProvider).freeRoam, isTrue);
    await tester.tap(roam);
    await tester.pumpAndSettle();
    expect(container.read(petPrefsProvider).freeRoam, isFalse);
    expect(container.read(petPrefsProvider).longPressMenu, isFalse);
    final toggle = find.byKey(const ValueKey('pet-long-press-menu'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(container.read(petPrefsProvider).longPressMenu, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(container.read(petPrefsProvider).longPressMenu, isFalse);
  });
}
