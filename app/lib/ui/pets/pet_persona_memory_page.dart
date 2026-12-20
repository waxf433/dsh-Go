import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../l10n/l10n.dart';
import '../../pets/lite_pet_memory.dart';
import '../common/app_dialog.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';

class PetPersonaMemoryPage extends ConsumerWidget {
  const PetPersonaMemoryPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PetPersonaMemoryPage()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memory = ref.watch(litePetMemoryProvider);
    final l10n = context.l10n;
    return memory.when(
      data: (store) => ListenableBuilder(
        listenable: store,
        builder: (context, _) => _MemoryPage(store: store),
      ),
      loading: () => AppPage.list(
        title: l10n.litePetPersonaMemory,
        children: const [Center(child: CircularProgressIndicator())],
      ),
      error: (_, _) => AppPage.list(
        title: l10n.litePetPersonaMemory,
        children: [SettingsTile(title: l10n.commonRetry, onTap: () => ref.invalidate(litePetMemoryProvider))],
      ),
    );
  }
}

class _MemoryPage extends StatefulWidget {
  const _MemoryPage({required this.store});

  final LitePetMemory store;

  @override
  State<_MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<_MemoryPage> {
  bool _busy = false;
  LitePetMemory get store => widget.store;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) _notice(context.l10n.litePetMemoryFailure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notice(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<bool> _confirm(String title, String body, String action) async =>
      await showAppDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(context.l10n.commonCancel)),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(action)),
          ],
        ),
      ) ==
      true;

  Future<List<String>?> _edit(String title, List<(String, String)> fields) async {
    final values = fields.map((field) => field.$2).toList();
    return showAppDialog<List<String>>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < fields.length; i++)
                TextFormField(
                  initialValue: fields[i].$2,
                  decoration: InputDecoration(labelText: fields[i].$1),
                  maxLength: 500,
                  maxLines: null,
                  onChanged: (text) => values[i] = text,
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.l10n.commonCancel)),
          FilledButton(onPressed: () => Navigator.pop(dialog, values), child: Text(context.l10n.commonSave)),
        ],
      ),
    );
  }

  Future<void> _editPersona() async {
    final l = context.l10n;
    final p = store.persona;
    final data = await _edit(l.litePetPersona, [
      (l.litePetName, p.name),
      (l.litePetPersonality, p.personality),
      (l.litePetSpeechStyle, p.speechStyle),
      (l.litePetUserAddress, p.userAddress),
      (l.litePetBoundaries, p.boundaries),
    ]);
    if (data == null) return;
    await store.savePersona(
      LitePetPersona(
        name: data[0].trim(),
        personality: data[1].trim(),
        speechStyle: data[2].trim(),
        userAddress: data[3].trim(),
        boundaries: data[4].trim(),
      ),
    );
  }

  Future<void> _export() async {
    final l = context.l10n;
    if (!await _confirm(l.litePetExport, l.litePetExportDetail, l.litePetExport) || !mounted) return;
    final temp = await (await getTemporaryDirectory()).createTemp('lite-pet-');
    try {
      final name = 'pet-${DateTime.now().millisecondsSinceEpoch}$litePetMemoryBackupSuffix';
      final file = File('${temp.path}/$name');
      await store.exportBackup(file);
      final uri = await FilePicker.saveFile(fileName: name, bytes: await file.readAsBytes());
      if (uri != null && mounted) _notice(context.l10n.litePetExportDone);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<void> _restore() async {
    final l = context.l10n;
    final picked = await FilePicker.pickFile();
    if (picked == null || !mounted) return;
    if (!await _confirm(l.litePetRestore, l.litePetRestoreDetail, l.litePetRestore) || !mounted) return;
    final temp = await (await getTemporaryDirectory()).createTemp('lite-pet-');
    try {
      final file = File('${temp.path}/memory.json');
      final sink = file.openWrite();
      try {
        var bytes = 0;
        await for (final chunk in picked.readAsByteStream()) {
          bytes += chunk.length;
          if (bytes > litePetMemoryMaxBackupBytes) throw const FormatException('Pet backup too large');
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }
      await store.restoreBackup(file);
      if (mounted) _notice(context.l10n.litePetRestoreDone);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  void _showRecords(String title, Iterable<(String, String)> records) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AppPage.list(
          title: title,
          children: [
            if (records.isEmpty) SettingsTile(title: context.l10n.litePetMemoryEmpty),
            for (final (label, text) in records) ListTile(title: Text(text), subtitle: Text(label)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    String at(DateTime time) {
      final local = time.toLocal();
      final locale = MaterialLocalizations.of(context);
      return '${locale.formatShortDate(local)} ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
    }

    return AppPage.list(
      title: l.litePetPersonaMemory,
      children: [
        if (_busy) const LinearProgressIndicator(),
        SettingsSection(
          children: [
            SettingsTile(
              title: l.litePetPersona,
              subtitle: store.persona.name,
              onTap: _busy ? null : () => _run(_editPersona),
            ),
            SettingsTile(
              title: l.litePetHistory,
              value: Text('${store.history.length}'),
              onTap: () => _showRecords(
                l.litePetHistory,
                store.history.reversed
                    .map(
                      (entry) => (
                        '${entry.role == LitePetRole.user ? l.litePetYou : store.persona.name} · ${at(entry.at)}',
                        entry.text,
                      ),
                    )
                    .toList(),
              ),
            ),
            SettingsTile(
              title: l.litePetInteractions,
              value: Text('${store.interactions.length}'),
              onTap: () => _showRecords(
                l.litePetInteractions,
                store.interactions.reversed
                    .map((entry) => (at(entry.at), l.litePetInteractionLabel(entry.kind.name)))
                    .toList(),
              ),
            ),
            SettingsTile(title: l.litePetMood, value: Text(l.litePetMoodLabel(store.mood.name))),
          ],
        ),
        SettingsSection(
          title: l.litePetFacts,
          children: [
            for (final fact in store.memories.reversed)
              SettingsTile(
                title: fact.text,
                subtitle: at(fact.at),
                trailing: IconButton(
                  tooltip: l.commonDelete,
                  onPressed: _busy ? null : () => _run(() => store.removeMemory(fact.id)),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            SettingsTile(
              title: l.litePetAddFact,
              onTap: _busy
                  ? null
                  : () => _run(() async {
                      final text = (await _edit(l.litePetAddFact, [(l.litePetFacts, '')]))?.single.trim();
                      if (text != null && text.isNotEmpty) await store.addMemory(text);
                    }),
            ),
          ],
        ),
        SettingsSection(
          children: [
            SettingsTile(title: l.litePetExport, onTap: _busy ? null : () => _run(_export)),
            SettingsTile(title: l.litePetRestore, onTap: _busy ? null : () => _run(_restore)),
            SettingsTile(
              title: l.litePetClear,
              danger: true,
              onTap: _busy
                  ? null
                  : () => _run(() async {
                      if (await _confirm(l.litePetClear, l.litePetClearDetail, l.commonDelete)) {
                        await store.clearAllMemory();
                      }
                    }),
            ),
          ],
        ),
      ],
    );
  }
}
