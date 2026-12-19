// 设置 › 外观 › 宠物: 宠物自定义入口、桌宠预设、创意工坊、功能和悬浮设置入口。
// Entry: [PetEntryTile] on the 外观 page.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../desktop/platform.dart';
import '../../l10n/l10n.dart';
import '../../pets/pet_prefs.dart';
import '../../pets/pet_signals.dart';
import '../../pets/pet_state.dart';
import '../../state/android_features.dart';
import '../common/expand_reveal.dart';
import '../features/agent_presets_page.dart';
import '../settings/settings_widgets.dart';
import '../theme/app_icons.dart';
import '../shell/page_frame.dart';
import '../workshop/workshop_screen.dart';
import 'pet_customize_page.dart';
import 'pet_functions_page.dart';
import 'pet_overlay_settings_page.dart';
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
              icon: AppIcons.pet,
              value: Text(name),
              onTap: () => unawaited(PetCustomizePage.open(context)),
            ),
          ],
        ),
        SettingsSection(
          children: [
            SettingsTile(
              spot: SettingsIndex.entry(SettingsPageId.agentPresets),
              icon: AppIcons.presetStandard,
              subtitle: l10n.catalogAgentPresetsSummary,
              onTap: () => unawaited(
                Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AgentPresetsPage(title: '桌宠预设')),
                ),
              ),
            ),
          ],
        ),
        // 创意工坊: pets other people made. Only where this build has one to open.
        if (ref.watch(workshopAvailableProvider))
          SettingsSection(
            children: [
              SettingsTile(
                      spot: Spots.workshop,
                      icon: AppIcons.workshop,
                      subtitle: l10n.workshopEntrySubtitle,
                onTap: () => unawaited(
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WorkshopScreen())),
                ),
              ),
            ],
          ),
        SettingsSection(
          children: [
            SettingsTile(
              icon: AppIcons.allFeatures,
              title: '功能',
              subtitle: '鱼·人格、记忆、日记、主动与酷安',
              onTap: () => unawaited(PetFunctionsPage.open(context)),
            ),
          ],
        ),
        ExpandReveal(
          open: prefs.enabled,
          child: hasOutsideOverlay
              ? SettingsSection(
                  children: [
                    SettingsTile(
                      spot: SettingsIndex.entry(SettingsPageId.petOverlay),
                      icon: AppIcons.overlayOpacity,
                      onTap: () => unawaited(PetOverlaySettingsPage.open(context)),
                    ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
