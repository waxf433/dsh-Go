import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../desktop/platform.dart';
import '../../l10n/l10n.dart';
import '../../pets/pet_prefs.dart';
import '../../pets/pet_signals.dart';
import '../../pets/pet_state.dart';
import '../../state/android_features.dart';
import '../settings/settings_widgets.dart';
import '../settings/voice_settings_page.dart';
import '../theme/app_icons.dart';
import '../shell/page_frame.dart';
import 'pet_customize_page.dart';
import 'pet_advanced_settings_page.dart';
import 'pet_overlay_settings_page.dart';
import 'pet_persona_memory_page.dart';
import 'pet_proactive_settings_page.dart';
import 'pet_picker.dart';

/// 设置 › 宠物: the chosen pet (or 不显示) on the right; opens
/// [PetSettingsPage].
class PetEntryTile extends ConsumerWidget {
  const PetEntryTile({super.key, this.tint = 0});

  /// The hub group's hue.
  final int tint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(petPrefsProvider.select((p) => p.packId));
    final packName = id == noPetId ? null : ref.watch(petPackProvider(id)).value?.name;
    final name = AppLocale.isChinese ? packName ?? petNames[id] ?? id : petNames[id] ?? packName ?? id;
    return SettingsTile(
      icon: AppIcons.pet,
      tint: tint,
      spot: SettingsIndex.entry(SettingsPageId.pets),
      value: Text(name),
      onTap: () => PetSettingsPage.open(context),
    );
  }
}

/// 宠物设置.
class PetSettingsPage extends ConsumerWidget {
  const PetSettingsPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PetSettingsPage()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final hasOutsideOverlay =
        !isDesktop && (ref.watch(androidSystemFeaturesProvider) || ref.watch(operatingSystemProvider) == 'ios');
    final prefs = ref.watch(petPrefsProvider);
    final id = prefs.packId;
    final packName = id == noPetId ? null : ref.watch(petPackProvider(id)).value?.name;
    final name = AppLocale.isChinese ? packName ?? petNames[id] ?? id : petNames[id] ?? packName ?? id;
    return AppPage.list(
      title: l10n.botsPets,
      children: [
        SettingsSection(
          children: [
            SettingsTile(
              spot: SettingsIndex.entry(SettingsPageId.petCustomize),
              title: l10n.litePetAppearance,
              icon: AppIcons.pet,
              value: Text(name),
              onTap: () => unawaited(PetCustomizePage.open(context)),
            ),
          ],
        ),
        SettingsSection(
          children: [
            if (hasOutsideOverlay)
              SettingsTile(
                spot: SettingsIndex.entry(SettingsPageId.petOverlay),
                title: l10n.litePetOverlay,
                icon: AppIcons.overlayOpacity,
                onTap: () => unawaited(PetOverlaySettingsPage.open(context)),
              ),
            SettingsTile(
              title: l10n.litePetVoice,
              onTap: () => unawaited(
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const VoiceSettingsPage())),
              ),
            ),
            SettingsTile(title: l10n.litePetPersonaMemory, onTap: () => unawaited(PetPersonaMemoryPage.open(context))),
            SettingsTile(title: l10n.litePetProactive, onTap: () => unawaited(PetProactiveSettingsPage.open(context))),
            SettingsTile(
              title: AppLocale.isChinese ? '高级 API 与能力' : 'Advanced API and capabilities',
              onTap: () => unawaited(PetAdvancedSettingsPage.open(context)),
            ),
          ],
        ),
      ],
    );
  }
}
