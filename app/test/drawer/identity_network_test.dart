import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/engine/engine_status.dart';
import 'package:dsh_app/ui/shell/sessions_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

class _RemoteHost extends ActiveHostController {
  @override
  HostRef build() => const HostRef.relay('workstation');
}

void main() {
  setUp(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('drawer footer shows local engine status even when a remote host is selected', (tester) async {
    var opened = 0;
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [
          activeHostProvider.overrideWith(_RemoteHost.new),
          localRuntimeProvider.overrideWith(
            () => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus)),
          ),
        ],
        home: Scaffold(
          body: IdentityBar(onEngine: () => opened++, onSettings: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final engine = find.byType(EngineStatusChip);
    expect(engine, findsOneWidget);
    expect(find.descendant(of: engine, matching: find.text('${appL10n.hubSettingsEngine} · ${appL10n.commonRunning}')), findsOneWidget);
    expect(find.byKey(const ValueKey('identity-host-switcher')), findsNothing);
    expect(find.byKey(const ValueKey('identity-host-details')), findsNothing);
    await tester.tap(engine);
    expect(opened, 1);
  });
}
