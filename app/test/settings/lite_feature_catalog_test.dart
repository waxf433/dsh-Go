import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/ui/features/feature_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const hidden = {
    'hive',
    'plugins',
    'forum',
    'community',
    'workspaces',
    'terminal',
    'subagents',
    'schedules',
    'web',
    'remote',
    'ds-bot',
    'share-profile',
  };

  test('hidden features remain available in the underlying registry', () {
    expect(featureSections.expand((s) => s.items).map((item) => item.id), containsAll(hidden));
  });

  for (final android in [true, false]) {
    test('lite discovery filters hidden entries (Android features: $android)', () {
      final container = ProviderContainer(
        overrides: [
          androidSystemFeaturesProvider.overrideWithValue(android),
          dshFeaturesAvailableProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);
      final sections = container.read(featureSectionsProvider);
      final ids = sections.expand((s) => s.items).map((item) => item.id).toSet();
      expect(ids.intersection(hidden), isEmpty);
      expect(ids, containsAll(['models', 'permission', android ? 'phone' : 'system-actions']));
      expect(sections.every((s) => s.items.isNotEmpty), isTrue);
    });
  }
}
