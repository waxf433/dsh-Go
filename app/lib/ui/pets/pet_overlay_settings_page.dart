// 设置 › 外观 › 宠物 › 悬浮设置: the App 外显示 group on its own page.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../pets/pet_prefs.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';
import 'overlay_settings_tile.dart';

/// 悬浮设置: App 外显示 switch, display timing, idle fade, permission guide.
class PetOverlaySettingsPage extends ConsumerWidget {
  const PetOverlaySettingsPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PetOverlaySettingsPage()));

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppPage.list(
    title: context.l10n.litePetOverlay,
    children: [
      const PetOverlaySettingsSection(),
      SettingsSection(
        children: [
          SettingsSwitchTile(
            key: const ValueKey('pet-free-roam'),
            title: context.l10n.litePetFreeRoam,
            subtitle: context.l10n.litePetFreeRoamHint,
            value: ref.watch(petPrefsProvider.select((p) => p.freeRoam)),
            onChanged: (value) => unawaited(ref.read(petPrefsProvider.notifier).setFreeRoam(value)),
          ),
          SettingsSwitchTile(
            key: const ValueKey('pet-long-press-menu'),
            title: context.l10n.litePetLongPressMenu,
            subtitle: context.l10n.litePetLongPressMenuHint,
            value: ref.watch(petPrefsProvider.select((p) => p.longPressMenu)),
            onChanged: (value) => unawaited(ref.read(petPrefsProvider.notifier).setLongPressMenu(value)),
          ),
        ],
      ),
    ],
  );
}
