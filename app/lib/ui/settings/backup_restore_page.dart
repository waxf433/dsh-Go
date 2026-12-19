import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../share_code/profile_share_sheet.dart';
import '../share_code/share_code_host.dart' show openShareFile;
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import 'settings_widgets.dart';

/// 设置 › 备份与恢复配置: a profile share code/file out, and a `.dshgo` file
/// back in. The import sheet asks first and leaves a restore point, so a
/// restore replaces only after the person confirms.
class BackupRestorePage extends StatelessWidget {
  const BackupRestorePage({super.key});

  Future<void> _restore(BuildContext context) async {
    final picked = await FilePicker.pickFile();
    if (picked == null || !context.mounted) return;
    File? temp;
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/shubu-restore-${DateTime.now().microsecondsSinceEpoch}.dshgo');
      temp = file;
      final sink = file.openWrite();
      try {
        await sink.addStream(picked.readAsByteStream());
      } finally {
        await sink.close();
      }
      if (!context.mounted) return;
      await openShareFile(context, file);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('读取备份文件失败')));
      }
    } finally {
      try {
        if (temp != null && temp.existsSync()) await temp.delete();
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPage.list(
      title: '备份与恢复配置',
      children: [
        SettingsSection(
          footer: const Text('备份会生成配置分享码或 .dshgo 文件；恢复前会先确认，并保留一份当前配置的恢复点。'),
          children: [
            SettingsTile(
              icon: AppIcons.archive,
              title: '备份配置',
              subtitle: '把模型、插件、技能、设置和 AGENTS.md 生成分享码或 .dshgo 文件保存',
              onTap: () => unawaited(showShareProfileSheet(context)),
            ),
            SettingsTile(
              icon: AppIcons.unarchive,
              title: '恢复配置',
              subtitle: '选择之前保存的 .dshgo 备份文件，确认后恢复',
              onTap: () => unawaited(_restore(context)),
            ),
          ],
        ),
      ],
    );
  }
}
