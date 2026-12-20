import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../pets/pet_prefs.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';

class PetProactiveSettingsPage extends ConsumerWidget {
  const PetProactiveSettingsPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PetProactiveSettingsPage()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final prefs = ref.watch(petPrefsProvider);
    final controller = ref.read(petPrefsProvider.notifier);
    String clock(int minutes) =>
        '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
    return AppPage.list(
      title: l10n.litePetProactive,
      children: [
        SettingsSection(
          footer: Text(l10n.litePetProactiveHint),
          children: [
            SettingsSwitchTile(
              key: const ValueKey('pet-proactive-enabled'),
              title: l10n.litePetProactive,
              subtitle: l10n.litePetProactiveDisabledHint,
              value: prefs.proactiveEnabled,
              onChanged: (value) => unawaited(controller.setProactiveEnabled(value)),
            ),
            SettingsTile(
              key: const ValueKey('pet-proactive-frequency'),
              title: l10n.litePetProactiveFrequency,
              value: Text(_frequency(l10n, prefs.proactiveFrequency)),
              onTap: () async {
                final choice = await showDialog<PetProactiveFrequency>(
                  context: context,
                  builder: (dialog) => SimpleDialog(
                    title: Text(l10n.litePetProactiveFrequency),
                    children: [
                      for (final pace in PetProactiveFrequency.values)
                        SimpleDialogOption(
                          onPressed: () => Navigator.pop(dialog, pace),
                          child: Text(_frequency(l10n, pace)),
                        ),
                    ],
                  ),
                );
                if (choice != null) unawaited(controller.setProactiveFrequency(choice));
              },
            ),
            SettingsTile(
              key: const ValueKey('pet-proactive-quiet-hours'),
              title: l10n.litePetProactiveQuietHours,
              value: Text('${clock(prefs.quietStartMinutes)}–${clock(prefs.quietEndMinutes)}'),
              onTap: () async {
                final start = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay(hour: prefs.quietStartMinutes ~/ 60, minute: prefs.quietStartMinutes % 60),
                  helpText: l10n.litePetProactiveQuietStart,
                );
                if (start == null || !context.mounted) return;
                final end = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay(hour: prefs.quietEndMinutes ~/ 60, minute: prefs.quietEndMinutes % 60),
                  helpText: l10n.litePetProactiveQuietEnd,
                );
                if (end != null) {
                  unawaited(
                    controller.setProactiveQuietHours(
                      start: start.hour * 60 + start.minute,
                      end: end.hour * 60 + end.minute,
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ],
    );
  }

  static String _frequency(L10n l10n, PetProactiveFrequency value) => switch (value) {
    PetProactiveFrequency.low => l10n.litePetProactiveLow,
    PetProactiveFrequency.normal => l10n.litePetProactiveNormal,
    PetProactiveFrequency.high => l10n.litePetProactiveHigh,
  };
}
