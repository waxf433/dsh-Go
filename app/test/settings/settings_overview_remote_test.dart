import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:dsh_app/ui/settings/settings_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_test/flutter_test.dart';

import '../phone/support.dart' show FixedActiveHost, FixedHosts;
import '../shell/golden_harness.dart';

void main() {
  testWidgets('a remote-only phone keeps Models and Engine without account overview or performance', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const SettingsScreen(),
        brightness: Brightness.light,
        overrides: [
          localRuntimeProvider.overrideWith(
            () => FakeRuntime(const LocalRuntimeState(loaded: true, status: RuntimeStatus(phase: RuntimePhase.notInstalled))),
          ),
          settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
          activeHostProvider.overrideWith(() => FixedActiveHost(const HostRef.ssh('lab'))),
          hostsProvider.overrideWith(FixedHosts.new),
          activeConnectionProvider.overrideWithValue(const AsyncData(null)),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(appL10n.hubSettingsProviders), findsOneWidget);
    final engine = find.byKey(SpotKey(SettingsIndex.entry(SettingsPageId.engine).id));
    await tester.scrollUntilVisible(engine, 200);
    expect(engine, findsOneWidget);
    expect(find.byKey(const ValueKey('settings-search')), findsNothing);
    expect(find.byKey(SpotKey(SettingsIndex.entry(SettingsPageId.account).id)), findsNothing);
    expect(find.byKey(SpotKey(SettingsIndex.entry(SettingsPageId.performance).id)), findsNothing);
  });
}
