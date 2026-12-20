import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/l10n.dart';
import '../common/app_dialog.dart';
import '../pets/pet_persona_memory_page.dart';
import '../share_code/profile_share_sheet.dart';
import '../share_code/share_code_host.dart' show openShareFile;
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import 'settings_widgets.dart';

/// SharedPreferences key for the chosen backup directory.
const backupDirKey = 'shubu.backup_dir';

/// 设置 › 备份与恢复配置: a profile share code/file out, a `.dshgo` file back in,
/// plus App settings JSON and a user-chosen backup directory.
class BackupRestorePage extends StatefulWidget {
  const BackupRestorePage({super.key});

  @override
  State<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends State<BackupRestorePage> {
  String? _dir;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDir());
  }

  Future<void> _loadDir() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _dir = prefs.getString(backupDirKey));
  }

  Future<void> _pickDir() async {
    final dir = await FilePicker.getDirectoryPath();
    if (dir == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(backupDirKey, dir);
    if (!mounted) return;
    setState(() => _dir = dir);
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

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

  Future<void> _backupAppSettings() async {
    final dir = _dir;
    if (dir == null || dir.isEmpty) {
      _snack('请先选择备份目录');
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final data = <String, Object?>{};
    for (final key in prefs.getKeys()) {
      final value = prefs.get(key);
      if (value is String || value is int || value is double || value is bool || value is List<String>) {
        data[key] = value;
      }
    }
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final file = File('$dir/shubu-app-settings-$stamp.json');
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data), flush: true);
    if (!mounted) return;
    _snack('已备份 App 设置：${file.path}');
  }

  Future<void> _restoreAppSettings() async {
    final picked = await FilePicker.pickFile();
    if (picked == null || !mounted) return;
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('恢复 App 设置'),
        content: const Text('当前 App 设置会被覆盖，是否继续？'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(dialog).pop(true), child: const Text('恢复')),
        ],
      ),
    );
    if (ok != true) return;
    final bytes = <int>[];
    await for (final chunk in picked.readAsByteStream()) {
      bytes.addAll(chunk);
    }
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final prefs = await SharedPreferences.getInstance();
    for (final entry in data.entries) {
      final value = entry.value;
      if (value is List) {
        await prefs.setStringList(entry.key, value.cast<String>());
      } else if (value is String) {
        await prefs.setString(entry.key, value);
      } else if (value is int) {
        await prefs.setInt(entry.key, value);
      } else if (value is double) {
        await prefs.setDouble(entry.key, value);
      } else if (value is bool) {
        await prefs.setBool(entry.key, value);
      }
    }
    if (!mounted) return;
    _snack('已恢复 App 设置，重启 App 后全部生效');
  }

  @override
  Widget build(BuildContext context) {
    final dir = _dir;
    return AppPage.list(
      title: '备份与恢复配置',
      children: [
        SettingsSection(
          children: [
            SettingsTile(
              icon: AppIcons.folder,
              title: '备份目录',
              subtitle: '.dshgo 和 App 设置都会保存到这里',
              value: Text(dir == null || dir.isEmpty ? '未选择' : dir, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => unawaited(_pickDir()),
            ),
          ],
        ),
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
        SettingsSection(
          footer: const Text('App 设置备份包含宠物、语音、界面、备份目录等本地偏好；恢复后重启 App 生效。'),
          children: [
            SettingsTile(
              icon: AppIcons.archive,
              title: '备份 App 设置',
              subtitle: '把宠物、语音、界面等全部本地设置保存为 JSON',
              onTap: () => unawaited(_backupAppSettings()),
            ),
            SettingsTile(
              icon: AppIcons.unarchive,
              title: '恢复 App 设置',
              subtitle: '选择之前保存的 App 设置 JSON，确认后恢复',
              onTap: () => unawaited(_restoreAppSettings()),
            ),
          ],
        ),
        SettingsSection(
          children: [
            SettingsTile(
              icon: AppIcons.archive,
              title: context.l10n.litePetBackupEntry,
              subtitle: context.l10n.litePetBackupEntryDetail,
              onTap: () => unawaited(PetPersonaMemoryPage.open(context)),
            ),
          ],
        ),
      ],
    );
  }
}
