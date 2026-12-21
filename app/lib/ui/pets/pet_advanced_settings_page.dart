import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../pets/lite_pet_api_secret.dart';
import '../../pets/pet_prefs.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';

class PetAdvancedSettingsPage extends ConsumerStatefulWidget {
  const PetAdvancedSettingsPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PetAdvancedSettingsPage()));

  @override
  ConsumerState<PetAdvancedSettingsPage> createState() => _PetAdvancedSettingsPageState();
}

class _PetAdvancedSettingsPageState extends ConsumerState<PetAdvancedSettingsPage> {
  Future<bool>? _hasKey;

  @override
  void initState() {
    super.initState();
    _refreshKey();
  }

  void _refreshKey() {
    _hasKey = ref.read(litePetApiSecretStoreProvider).read().then((value) => value?.isNotEmpty ?? false);
  }

  Future<void> _editApi(PetPrefs prefs) async {
    final l10n = context.l10n;
    final baseUrl = TextEditingController(text: prefs.apiBaseUrl);
    final model = TextEditingController(text: prefs.apiModel);
    final key = TextEditingController();
    var kind = prefs.apiKind;
    final result = await showDialog<({PetApiKind kind, String baseUrl, String model, String? key})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(l10n.litePetAdvancedApiProfileTitle),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<PetApiKind>(
                  initialValue: kind,
                  decoration: InputDecoration(labelText: l10n.litePetAdvancedApiType),
                  items: [
                    DropdownMenuItem(value: PetApiKind.openAiCompatible, child: Text('OpenAI-compatible')),
                    DropdownMenuItem(value: PetApiKind.anthropicCompatible, child: Text('Anthropic-compatible')),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => kind = value);
                  },
                ),
                TextField(
                  controller: baseUrl,
                  decoration: InputDecoration(labelText: l10n.litePetAdvancedApiBaseUrl),
                ),
                TextField(
                  controller: model,
                  decoration: InputDecoration(labelText: l10n.litePetAdvancedModel),
                ),
                TextField(
                  controller: key,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(labelText: l10n.litePetAdvancedApiKeyKeep),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(l10n.litePetAdvancedCancel)),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, (
                kind: kind,
                baseUrl: baseUrl.text.trim(),
                model: model.text.trim(),
                key: key.text.isEmpty ? null : key.text,
              )),
              child: Text(l10n.litePetAdvancedSave),
            ),
          ],
        ),
      ),
    );
    baseUrl.dispose();
    model.dispose();
    key.dispose();
    if (result == null) return;
    await ref
        .read(petPrefsProvider.notifier)
        .setApiProfile(kind: result.kind, baseUrl: result.baseUrl, model: result.model);
    if (result.key case final value?) await ref.read(litePetApiSecretStoreProvider).write(value);
    if (mounted) setState(_refreshKey);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final prefs = ref.watch(petPrefsProvider);
    final controller = ref.read(petPrefsProvider.notifier);
    return AppPage.list(
      title: l10n.litePetAdvancedTitle,
      children: [
        SettingsSection(
          footer: Text(l10n.litePetAdvancedSettingsFoundationHint),
          children: [
            SettingsTile(
              title: l10n.litePetAdvancedApiProfile,
              subtitle:
                  '${prefs.apiKind == PetApiKind.openAiCompatible ? 'OpenAI-compatible' : 'Anthropic-compatible'} · ${prefs.apiModel.isEmpty ? l10n.litePetAdvancedNoModel : prefs.apiModel}',
              onTap: () => unawaited(_editApi(prefs)),
            ),
            FutureBuilder<bool>(
              future: _hasKey,
              builder: (context, snapshot) => SettingsTile(
                title: l10n.litePetAdvancedApiKey,
                value: Text(snapshot.data == true ? l10n.litePetAdvancedSaved : l10n.litePetAdvancedNotSet),
                subtitle: l10n.litePetAdvancedApiKeyStorageHint,
                onTap: () => unawaited(_editApi(prefs)),
              ),
            ),
            FutureBuilder<bool>(
              future: _hasKey,
              builder: (context, snapshot) => SettingsTile(
                title: l10n.litePetAdvancedClearApiKey,
                onTap: snapshot.data == true
                    ? () async {
                        await ref.read(litePetApiSecretStoreProvider).clear();
                        if (mounted) setState(_refreshKey);
                      }
                    : null,
              ),
            ),
          ],
        ),
        SettingsSection(
          footer: Text(l10n.litePetAdvancedCapabilitiesHint),
          children: [
            _capability(l10n.litePetAdvancedLaunchApps, prefs.allowAppLaunch, 'appLaunch', controller),
            _capability(l10n.litePetAdvancedPhoneActions, prefs.allowPhoneActions, 'phoneActions', controller),
            _capability(l10n.litePetAdvancedLocalTerminal, prefs.allowLocalTerminal, 'localTerminal', controller),
          ],
        ),
      ],
    );
  }

  SettingsSwitchTile _capability(
    String title,
    bool value,
    String key,
    PetPrefsController controller, {
    bool enabled = true,
  }) => SettingsSwitchTile(
    title: title,
    value: value,
    onChanged: enabled ? (value) => unawaited(controller.setCapability(key: key, enabled: value)) : null,
  );
}
