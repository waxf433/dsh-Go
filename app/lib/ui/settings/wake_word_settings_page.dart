import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import 'settings_widgets.dart';

/// 离线唤醒词：内置只保留「舒布」，另外允许最多 5 个中文自定义词。
///
/// The native WakeWordService reads the same FlutterSharedPreferences string
/// (`flutter.shubu_wake_words` under the hood) and reloads the KWS model when
/// the app leaves the foreground.
class WakeWordSettingsPage extends StatefulWidget {
  const WakeWordSettingsPage({super.key});

  @override
  State<WakeWordSettingsPage> createState() => _WakeWordSettingsPageState();
}

class _WakeWordSettingsPageState extends State<WakeWordSettingsPage> {
  static const _storageKey = 'shubu_wake_words';
  static const _maxWords = 5;

  final TextEditingController _input = TextEditingController();
  final List<String> _words = [];
  SharedPreferences? _prefs;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  static String _compact(String value) => value.replaceAll(RegExp(r'\s+'), '');

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey) ?? '';
    final words = <String>[];
    for (final line in raw.split('\n')) {
      final word = _compact(line);
      if (word.isEmpty || words.contains(word)) continue;
      if (words.length >= _maxWords) break;
      words.add(word);
    }
    if (!mounted) return;
    setState(() {
      _prefs = prefs;
      _words
        ..clear()
        ..addAll(words);
      _loading = false;
    });
  }

  Future<void> _persist() async {
    await _prefs?.setString(_storageKey, _words.join('\n'));
  }

  void _hint(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _add() {
    if (_loading) return;
    final word = _compact(_input.text);
    if (word.isEmpty) {
      _hint('请输入中文唤醒词');
      return;
    }
    if (!RegExp(r'^[\u4e00-\u9fff]+$').hasMatch(word)) {
      _hint('自定义唤醒词目前只支持中文');
      return;
    }
    if (word.length > 12) {
      _hint('唤醒词最多 12 个字');
      return;
    }
    if (_words.contains(word)) {
      _hint('已经添加过这个唤醒词');
      return;
    }
    if (_words.length >= _maxWords) {
      _hint('最多只能添加 $_maxWords 个自定义唤醒词');
      return;
    }
    setState(() {
      _words.add(word);
      _input.clear();
    });
    unawaited(_persist());
    _hint('已添加，离开舒布后自动生效');
  }

  void _remove(String word) {
    setState(() => _words.remove(word));
    unawaited(_persist());
    _hint('已删除，离开舒布后自动生效');
  }

  @override
  Widget build(BuildContext context) {
    return AppPage.list(
      title: '唤醒词',
      subtitle: const Text('离线监听只保留「舒布」，也可以添加自己的中文唤醒词'),
      children: [
        SettingsSection(
          title: '内置唤醒词',
          children: const [
            SettingsTile(
              icon: AppIcons.voice,
              title: '舒布',
              subtitle: '固定内置，始终启用',
            ),
          ],
        ),
        SettingsSection(
          title: '自定义唤醒词',
          footer: const Text('最多 5 个，离开舒布回到桌面后自动生效。部分生僻字或多音字可能无法识别。'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _input,
                    enabled: !_loading,
                    maxLength: 12,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      hintText: '输入中文，例如：你好舒布',
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: _loading ? null : _add,
                      child: const Text('添加'),
                    ),
                  ),
                ],
              ),
            ),
            if (_loading)
              const SettingsTile(title: '正在读取…')
            else if (_words.isEmpty)
              const SettingsTile(title: '还没有自定义唤醒词')
            else
              for (final word in _words)
                SettingsTile(
                  key: ValueKey('wake-word-$word'),
                  icon: AppIcons.voice,
                  title: word,
                  trailing: IconButton(
                    tooltip: '删除',
                    icon: const Icon(Icons.close),
                    onPressed: () => _remove(word),
                  ),
                ),
          ],
        ),
      ],
    );
  }
}
