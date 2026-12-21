import 'package:dsh_app/pets/pet_prefs.dart';
import 'package:dsh_app/pets/pet_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('voice bubble defaults to ten seconds without changing an explicit saved lifetime', () async {
    expect(const PetPrefs().voiceBubbleSeconds, 10);
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    expect(container.read(petPrefsProvider).voiceBubbleSeconds, 10);
    await container.read(petPrefsProvider.notifier).setVoiceBubbleLifetime(PetVoiceBubbleLifetime.seconds20);
    final again = ProviderContainer();
    addTearDown(again.dispose);
    again.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    expect(again.read(petPrefsProvider).voiceBubbleSeconds, 20);
  });

  test('cold load retains the chosen pet when numeric settings are stored as ints', () async {
    const keys = PetPrefsController.keys;
    SharedPreferences.setMockInitialValues({
      keys.pack: 'user-test-pet',
      keys.size: 'custom',
      keys.customHeight: 48,
      keys.position: 1,
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();

    final prefs = container.read(petPrefsProvider);
    expect(prefs.loaded, isTrue);
    expect(prefs.packId, 'user-test-pet');
    expect(prefs.size, PetSize.custom);
    expect(prefs.bodyHeight, 48.0);
    expect(prefs.position, 1.0);
  });

  test('闲着时变淡 is on until turned off, and stays off', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    expect(container.read(petPrefsProvider).fade, isTrue);
    await container.read(petPrefsProvider.notifier).setFade(false);
    expect(container.read(petPrefsProvider).fade, isFalse);

    final again = ProviderContainer();
    addTearDown(again.dispose);
    again.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    expect(again.read(petPrefsProvider).fade, isFalse);
  });

  test('long-press menu defaults off and persists enabled and disabled values', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    expect(container.read(petPrefsProvider).longPressMenu, isFalse);
    await container.read(petPrefsProvider.notifier).setLongPressMenu(true);

    final again = ProviderContainer();
    addTearDown(again.dispose);
    again.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    expect(again.read(petPrefsProvider).longPressMenu, isTrue);
    await again.read(petPrefsProvider.notifier).setLongPressMenu(false);
    expect((await SharedPreferences.getInstance()).getBool(PetPrefsController.keys.longPressMenu), isFalse);
  });

  test('free roam defaults off and persists enabled and disabled values', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    expect(container.read(petPrefsProvider).freeRoam, isFalse);
    await container.read(petPrefsProvider.notifier).setFreeRoam(true);
    expect(container.read(petPrefsProvider).freeRoam, isTrue);

    final again = ProviderContainer();
    addTearDown(again.dispose);
    again.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    expect(again.read(petPrefsProvider).freeRoam, isTrue);
    await again.read(petPrefsProvider.notifier).setFreeRoam(false);
    expect((await SharedPreferences.getInstance()).getBool(PetPrefsController.keys.freeRoam), isFalse);
  });

  test('主动搭话 is off until turned on, and its pace and quiet hours persist', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    final fresh = container.read(petPrefsProvider);
    expect(fresh.proactiveEnabled, isFalse);
    expect(fresh.proactiveFrequency, PetProactiveFrequency.normal);
    expect(fresh.quietStartMinutes, 23 * 60);
    expect(fresh.quietEndMinutes, 7 * 60);

    final prefs = container.read(petPrefsProvider.notifier);
    await prefs.setProactiveEnabled(true);
    await prefs.setProactiveFrequency(PetProactiveFrequency.low);
    await prefs.setProactiveQuietHours(start: 22 * 60 + 30, end: 8 * 60);
    expect(() => prefs.setProactiveQuietHours(start: 1440, end: 0), throwsRangeError);

    final again = ProviderContainer();
    addTearDown(again.dispose);
    again.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    final saved = again.read(petPrefsProvider);
    expect(saved.proactiveEnabled, isTrue);
    expect(saved.proactiveFrequency, PetProactiveFrequency.low);
    expect(saved.quietStartMinutes, 22 * 60 + 30);
    expect(saved.quietEndMinutes, 8 * 60);
  });

  test('an out-of-range quiet hour falls back instead of leaking into the pet', () async {
    const keys = PetPrefsController.keys;
    SharedPreferences.setMockInitialValues({keys.quietStart: -1, keys.quietEnd: 2000});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    final prefs = container.read(petPrefsProvider);
    expect(prefs.quietStartMinutes, 23 * 60);
    expect(prefs.quietEndMinutes, 7 * 60);
  });

  test('advanced pet profile and capability flags default off and persist without a key', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    final defaults = container.read(petPrefsProvider);
    expect(defaults.allowAppLaunch, isFalse);
    expect(defaults.allowPhoneActions, isFalse);
    expect(defaults.allowLocalTerminal, isFalse);

    final controller = container.read(petPrefsProvider.notifier);
    await controller.setApiProfile(
      kind: PetApiKind.anthropicCompatible,
      baseUrl: 'https://api.example/v1',
      model: 'pet-model',
    );
    await controller.setCapability(key: 'phoneActions', enabled: true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PetPrefsController.keys.apiKind), 'anthropicCompatible');
    expect(prefs.getString(PetPrefsController.keys.apiBaseUrl), 'https://api.example/v1');
    expect(prefs.getString(PetPrefsController.keys.apiModel), 'pet-model');
    expect(prefs.getBool(PetPrefsController.keys.allowPhoneActions), isTrue);
    expect(prefs.getKeys().where((key) => key.toLowerCase().contains('key')), isEmpty);

    final again = ProviderContainer();
    addTearDown(again.dispose);
    again.listen(petPrefsProvider, (_, _) {});
    await pumpEventQueue();
    final saved = again.read(petPrefsProvider);
    expect(saved.apiKind, PetApiKind.anthropicCompatible);
    expect(saved.apiBaseUrl, 'https://api.example/v1');
    expect(saved.apiModel, 'pet-model');
    expect(saved.allowPhoneActions, isTrue);
  });
}
