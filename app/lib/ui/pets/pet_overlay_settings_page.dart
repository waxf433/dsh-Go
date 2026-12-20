// 设置 › 外观 › 宠物 › 悬浮设置: the App 外显示 group on its own page.
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../shell/page_frame.dart';
import 'overlay_settings_tile.dart';

/// 悬浮设置: App 外显示 switch, display timing, idle fade, permission guide.
class PetOverlaySettingsPage extends StatelessWidget {
  const PetOverlaySettingsPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PetOverlaySettingsPage()));

  @override
  Widget build(BuildContext context) =>
      AppPage.list(title: context.l10n.litePetOverlay, children: const [PetOverlaySettingsSection()]);
}
