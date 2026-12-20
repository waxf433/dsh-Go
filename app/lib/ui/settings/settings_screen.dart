import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../desktop/platform.dart';
import '../../desktop/ui/desktop_bits.dart';
import '../../desktop/ui/desktop_layout_state.dart' show desktopFirstRunDoneProvider;
import '../../desktop/window.dart';
import '../../l10n/l10n.dart';
import '../../runtime/runtime_state.dart';
import '../../state/android_features.dart';
import '../../state/connection_state.dart';
import '../../state/features_state.dart' show permissionStateProvider;
import '../../state/hosts_state.dart';
import '../../state/phone_state.dart';
import '../../state/sessions_state.dart';
import '../../state/settings_state.dart';
import '../../state/slim_mode_state.dart';
import '../../state/system_actions_state.dart';
import '../common/status_chip.dart';
import '../engine/engine_screen.dart';
import '../engine/engine_status.dart';
import '../features/feature_format.dart' show permissionName;
import '../features/permission_page.dart';
import '../pets/pet_settings_page.dart';
import '../phone/phone_control_screen.dart';
import '../phone/system_actions_page.dart';
import '../plugins/seats/seat_probe.dart';
import '../providers/providers_page.dart';
import '../shell/brand_mark.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'about_page.dart';
import 'backup_restore_page.dart';
import 'index/spot_anchor.dart' show SpotFocus;
import 'settings_widgets.dart';
import 'system_access_page.dart';
import 'voice_settings_page.dart';

/// One hue per group on the hub: rows of a group share it.
abstract final class SettingsHues {
  static const ai = 0;
  static const phone = 4;
  static const appearance = 1;
  static const system = 5;
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.initialSection});

  /// A deep link can focus a section that still has a row in the lite hub.
  final String? initialSection;

  String? get _initialSpot => switch (initialSection) {
    'ai' => SettingsIndex.entry(SettingsPageId.models).id,
    'phone' || 'abilities' when !isDesktop => SettingsIndex.entry(SettingsPageId.systemAccess).id,
    'appearance' => SettingsIndex.entry(SettingsPageId.pets).id,
    'general' || 'system' || 'hosts' => SettingsIndex.entry(SettingsPageId.backupRestore).id,
    'help' => SettingsIndex.entry(SettingsPageId.about).id,
    _ => null,
  };

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final desktop = isDesktop;
    final runtime = desktop ? null : ref.watch(localRuntimeProvider);
    final engine = runtime == null ? null : EngineStatusView.of(runtime);
    final colors = DshColors.of(context);
    final android = !desktop && ref.watch(androidSystemFeaturesProvider);
    final ios = !desktop && ref.watch(operatingSystemProvider) == 'ios';
    final slim = ref.watch(slimModeProvider);
    Widget? text(String? value, {Color? color}) =>
        value == null ? null : Text(value, style: color == null ? null : TextStyle(color: color));

    final permission = _permissionValue(ref);
    final phone = android || ios ? ref.watch(phoneProvider) : null;
    final phoneValue = phone == null || !phone.loaded || !phone.status.ready
        ? null
        : !phone.status.enabled
        ? l10n.hubValueOff
        : (ios ? phone.status.bridgeListening : phone.status.a11y.ok)
        ? l10n.pluginsTurnedOn
        : l10n.hubValueOneStep;
    final page = AppPage.list(
      title: l10n.commonSettings,
      children: [
        SettingsSection(
          title: l10n.hubGroupAi,
          children: [
            SettingsTile(
              icon: AppIcons.providers,
              tint: SettingsHues.ai,
              spot: SettingsIndex.entry(SettingsPageId.models),
              onTap: () => _push(context, const ProvidersPage()),
            ),
            SettingsTile(
              icon: AppIcons.permissions,
              tint: SettingsHues.ai,
              spot: SettingsIndex.entry(SettingsPageId.permission),
              value: text(permission?.$1, color: permission?.$2 == true ? colors.warning : null),
              onTap: () => _push(context, PermissionPage(sessionId: ref.read(currentSessionProvider))),
            ),
          ],
        ),
        SettingsSection(
          title: l10n.hubPermissionPhone,
          children: [
            if (!desktop) ...[
              if (android || ios)
                SettingsTile(
                  icon: AppIcons.phoneControl,
                  tint: SettingsHues.phone,
                  spot: SettingsIndex.entry(SettingsPageId.phone),
                  value: text(phoneValue, color: phoneValue == l10n.hubValueOneStep ? colors.warning : null),
                  onTap: () => _push(context, const PhoneControlScreen()),
                )
              else
                SettingsTile(
                  icon: AppIcons.phoneControl,
                  tint: SettingsHues.phone,
                  spot: SettingsIndex.entry(SettingsPageId.systemActions),
                  value: text(
                    ref.watch(systemActionsProvider.select((s) => s.enabled)) ? l10n.pluginsTurnedOn : l10n.hubValueOff,
                  ),
                  onTap: () => _push(context, const SystemActionsPage()),
                ),
              SettingsTile(
                icon: AppIcons.systemAccess,
                tint: SettingsHues.phone,
                spot: SettingsIndex.entry(SettingsPageId.systemAccess),
                onTap: () => _push(context, const SystemAccessPage()),
              ),
            ],
          ],
        ),
        SettingsSection(
          title: l10n.hubGroupAppearanceVoice,
          children: [
            if (slim.shows(SlimFeature.pets)) const PetEntryTile(tint: SettingsHues.appearance),
            if (!desktop) const VoiceSettingsTile(tint: SettingsHues.appearance),
          ],
        ),
        SettingsSection(
          title: l10n.pluginsSystem,
          children: [
            if (engine != null)
              SettingsTile(
                icon: AppIcons.engine,
                tint: SettingsHues.system,
                spot: SettingsIndex.entry(SettingsPageId.engine),
                value: StatusChip(tone: engine.tone, label: engine.label),
                onTap: () => _push(context, const EngineScreen()),
              ),
            SettingsTile(
              icon: AppIcons.archive,
              tint: SettingsHues.system,
              spot: SettingsIndex.entry(SettingsPageId.backupRestore),
              onTap: () => _push(context, const BackupRestorePage()),
            ),
            SettingsTile(
              icon: AppIcons.info,
              tint: SettingsHues.system,
              spot: SettingsIndex.entry(SettingsPageId.about),
              onTap: () => _push(context, const AboutPage()),
            ),
            if (desktop) ...[
              ValueListenableBuilder<bool>(
                valueListenable: DesktopWindow.instance.autoStart,
                builder: (context, autoStart, _) => SettingsSwitchTile(
                  key: const ValueKey('settings-auto-start'),
                  icon: AppIcons.autostart,
                  tint: SettingsHues.system,
                  title: l10n.desktopAutoStart,
                  subtitle: l10n.desktopAutoStartHint,
                  value: autoStart,
                  onChanged: (v) => unawaited(DesktopWindow.instance.setAutoStart(v)),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: DesktopWindow.instance.closeToTray,
                builder: (context, closeToTray, _) => SettingsSwitchTile(
                  key: const ValueKey('settings-close-to-tray'),
                  icon: AppIcons.computer,
                  tint: SettingsHues.system,
                  title: l10n.desktopCloseToTray,
                  subtitle: l10n.desktopCloseToTrayHint,
                  value: closeToTray,
                  onChanged: (v) => unawaited(DesktopWindow.instance.setCloseToTray(v)),
                ),
              ),
              SettingsTile(
                key: const ValueKey('settings-reopen-wizard'),
                icon: AppIcons.featured,
                tint: SettingsHues.system,
                title: l10n.desktopReopenWizard,
                subtitle: l10n.desktopReopenWizardHint,
                onTap: () {
                  unawaited(ref.read(desktopFirstRunDoneProvider.notifier).reopen());
                  Navigator.of(context).maybePop();
                },
              ),
            ],
          ],
        ),
        Padding(
          padding: EdgeInsets.only(top: desktop ? 12 : 8, bottom: desktop ? 8 : 0),
          child: Center(child: BrandMark(size: 18, color: colors.textDisabled)),
        ),
      ],
    );
    final themedPage = desktop
        ? Theme(
            data: Theme.of(context).copyWith(
              hoverColor: desktopHoverFill(context),
              highlightColor: desktopHoverFill(context, pressed: true),
            ),
            child: page,
          )
        : page;
    // Reads which plugins sit where when the engine hasn't said yet; outside
    // the list, so it is built at once and never part of its layout.
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        themedPage,
        const Positioned(left: 0, top: 0, child: SeatProbe()),
      ],
    );
    final target = _initialSpot;
    return target == null ? stack : SpotFocus(target: target, child: stack);
  }

  /// 权限's value: the default for new conversations, and whether it is one
  /// that stops asking (shown in the warning colour).
  (String, bool)? _permissionValue(WidgetRef ref) {
    final local = ref.watch(activeHostProvider).isLocal;
    final auto = ref.watch(settingsProvider.select((s) => s.autoApproveCommands));
    final safe = ref.watch(localRuntimeProvider.select((s) => s.status.inSafeMode));
    // On the phone, 完全权限 for new conversations is the app's own switch.
    if (local && auto && !safe) return (permissionName('danger-full-access'), true);
    if (ref.watch(activeConnectionProvider).value == null) return null;
    final state = ref.watch(permissionStateProvider(null)).value;
    final value = state?.hostDefault;
    if (state == null || value == null || state.invalidDefault) return null;
    final name = state.options.where((o) => o.value == value).firstOrNull?.name;
    return (permissionName(value, name), value == 'danger-full-access' || value == 'auto');
  }
}
