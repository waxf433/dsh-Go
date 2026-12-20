import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../pets/pet_prefs.dart';
import '../common/app_dialog.dart';
import '../settings/settings_widgets.dart';

class PetVoiceBubbleTile extends ConsumerWidget {
  const PetVoiceBubbleTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final prefs = ref.watch(petPrefsProvider);
    final lifetime = prefs.voiceBubbleLifetime;
    final value = lifetime == PetVoiceBubbleLifetime.custom
        ? l10n.litePetVoiceBubbleCustomValue(prefs.voiceBubbleCustomSeconds)
        : _label(l10n, lifetime);
    return SettingsTile(
      key: const ValueKey('shubu-voice-bubble-lifetime'),
      title: l10n.litePetVoiceBubbleLifetime,
      subtitle: l10n.litePetVoiceBubbleHint,
      value: Text(value),
      onTap: prefs.loaded ? () => unawaited(_choose(context, ref, prefs)) : null,
    );
  }

  static String _label(L10n l10n, PetVoiceBubbleLifetime lifetime) => switch (lifetime) {
    PetVoiceBubbleLifetime.noAutoClose => l10n.litePetVoiceBubbleNoAutoClose,
    PetVoiceBubbleLifetime.custom => l10n.stateSizeCustom,
    _ => l10n.mediaSeconds(lifetime.seconds!),
  };

  static Future<void> _choose(BuildContext context, WidgetRef ref, PetPrefs prefs) async {
    final l10n = context.l10n;
    final choice = await showAppDialog<PetVoiceBubbleLifetime>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(l10n.litePetVoiceBubbleLifetime),
        children: [
          for (final lifetime in PetVoiceBubbleLifetime.values)
            ListTile(
              key: ValueKey(lifetime),
              selected: lifetime == prefs.voiceBubbleLifetime,
              title: Text(_label(l10n, lifetime)),
              onTap: () => Navigator.pop(dialog, lifetime),
            ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    final custom = choice == PetVoiceBubbleLifetime.custom
        ? await _customSeconds(context, prefs.voiceBubbleCustomSeconds)
        : null;
    if (!context.mounted || (choice == PetVoiceBubbleLifetime.custom && custom == null)) return;
    await ref.read(petPrefsProvider.notifier).setVoiceBubbleLifetime(choice, customSeconds: custom);
  }

  static Future<int?> _customSeconds(BuildContext context, int current) {
    final l10n = context.l10n;
    final form = GlobalKey<FormState>();
    var seconds = current;
    return showAppDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.litePetVoiceBubbleLifetime),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: '$current',
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: l10n.litePetVoiceBubbleRange),
            validator: (text) {
              final value = int.tryParse(text ?? '');
              if (value == null || !PetVoiceBubbleLifetime.validCustom(value)) return l10n.litePetVoiceBubbleRange;
              return null;
            },
            onSaved: (text) => seconds = int.parse(text!),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(l10n.commonCancel)),
          FilledButton(
            onPressed: () {
              final state = form.currentState!;
              if (!state.validate()) return;
              state.save();
              Navigator.pop(dialog, seconds);
            },
            child: Text(l10n.commonSave),
          ),
        ],
      ),
    );
  }
}
