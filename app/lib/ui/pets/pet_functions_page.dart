// 设置 › 外观 › 宠物 › 功能: the fish-soul workbench and Coolapk browsing.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/star_prompt.dart' show starLinkOpenerProvider;
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../web/local_web_screen.dart';

/// 功能: the fish-soul workbench (persona, memory, diary, proactive, QQ/Douyin)
/// and a browse-only Coolapk entry.
class PetFunctionsPage extends ConsumerWidget {
  const PetFunctionsPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PetFunctionsPage()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage.list(
      title: '功能',
      children: [
        SettingsSection(
          footer: const Text(
            '鱼的人格、按人记忆（可纠正/导入旧聊天）、日记/周记、记忆导出、主动开口、QQ/抖音都在鱼工作台里；酷安只提供浏览入口，不在 App 内登录、发布或私信。',
          ),
          children: [
            SettingsTile(
              icon: AppIcons.pet,
              title: '鱼·功能工作台',
              subtitle: '人格、按人记忆、日记/周记、主动开口、QQ/抖音',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const LocalWebScreen()),
              ),
            ),
            SettingsTile(
              icon: AppIcons.webApp,
              title: '酷安浏览',
              subtitle: '仅浏览',
              onTap: () => unawaited(_openCoolapk(context, ref)),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _openCoolapk(BuildContext context, WidgetRef ref) async {
    final ok = await ref.read(starLinkOpenerProvider)(Uri.parse('https://www.coolapk.com/'));
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('没有可打开酷安的浏览器')));
    }
  }
}
