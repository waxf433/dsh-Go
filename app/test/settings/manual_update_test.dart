import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/app_info.dart';
import 'package:dsh_app/state/star_prompt.dart';
import 'package:dsh_app/ui/settings/about_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('About uses build metadata and links to manual updates without changing preferences', (tester) async {
    final saved = {'update_auto_check': true, 'update_latest': 'old cached offer', 'user-setting': 'keep'};
    SharedPreferences.setMockInitialValues(saved);
    final opened = <Uri>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          starLinkOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: MaterialApp(
          theme: buildLightTheme(),
          locale: AppLocale.zhCN,
          supportedLocales: AppLocale.supported,
          localizationsDelegates: L10n.localizationsDelegates,
          home: const AboutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppInfo.displayVersion), findsOneWidget);
    expect(find.text(lookupL10n(AppLocale.zhCN).updateCheck), findsNothing);
    expect(find.text(lookupL10n(AppLocale.zhCN).updateAutoCheck), findsNothing);
    await tester.tap(find.byKey(const ValueKey('about-source-repo')));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse(AppInfo.sourceRepoUrl)]);
    final prefs = await SharedPreferences.getInstance();
    expect({for (final key in prefs.getKeys()) key: prefs.get(key)}, saved);
    expect(tester.takeException(), isNull);
  });
}
