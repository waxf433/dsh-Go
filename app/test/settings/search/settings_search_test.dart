// Settings search: what a query finds and in what order, in Chinese and
// English alike; the page around it (common words, recent searches, a result
// opening its page at the row, a row that isn't there right now, 问 AI when
// nothing matched and not in 网页模式, what only Android has on HarmonyOS); and
// the absence of the old search shortcuts in the lite UI.

import 'package:dsh_app/l10n/gen/app_localizations_en.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/ask_ai.dart';
import 'package:dsh_app/state/compose_inbox.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/common/list_page_row.dart';
import 'package:dsh_app/ui/features/feature_catalog.dart';
import 'package:dsh_app/ui/settings/index/spot_anchor.dart';
import 'package:dsh_app/ui/settings/index/spots.dart';
import 'package:dsh_app/ui/settings/search/settings_search.dart';
import 'package:dsh_app/ui/settings/search/settings_search_page.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:dsh_app/ui/shell/sessions_drawer.dart' show IdentityBar;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../phone/support.dart' show FixedActiveHost, FixedHosts;
import '../../shell/golden_harness.dart';

final _zh = lookupL10n(AppLocale.zhCN);
final _en = lookupL10n(AppLocale.en);

List<SearchHit> _search(String q) =>
    searchSettings(q, spots: SettingsIndex.spots, features: featureSections, zh: _zh, en: _en);

List<String> _ids(String q) => [for (final h in _search(q)) h.spot?.id ?? 'feature:${h.feature!.id}'];

List<Override> _overrides({HostRef host = HostRef.local}) => [
  activeHostProvider.overrideWith(() => FixedActiveHost(host)),
  hostsProvider.overrideWith(FixedHosts.new),
  localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus))),
  settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
  guidePageReaderProvider.overrideWithValue((asset) async => '# 设置'),
];

Future<void> _pumpSearch(WidgetTester tester, {List<Override>? overrides}) async {
  usePhoneSurface(tester);
  await tester.pumpWidget(
    goldenApp(home: const SettingsSearchPage(), brightness: Brightness.light, overrides: overrides ?? _overrides()),
  );
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pumpAndSettle();
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('matching', () {
    test('a catalog resolves its words once across query edits', () {
      var titles = 0;
      var keywords = 0;
      final spot = SettingSpot(
        'counted',
        page: SettingsPageId.about,
        title: (_) {
          titles++;
          return 'Alpha';
        },
        keywords: (_) {
          keywords++;
          return 'First, 首个';
        },
      );
      final index = SettingsSearchIndex(spots: [spot], features: const [], zh: _zh, en: _en);
      expect((titles, keywords), (2, 2));
      for (final query in ['a', 'al', 'alpha', 'first', '首个']) {
        expect(index.search(query).single.spot, same(spot));
      }
      expect(index.search('missing'), isEmpty);
      expect((titles, keywords), (2, 2));
      expect(index.search('First').single.synonym, 'First');
    });

    test('iOS search keeps the available PiP setting and filters unsupported renderer controls', () {
      List<String?> ids(String query) => [
        for (final hit in searchSettings(
          query,
          spots: SettingsIndex.spots,
          features: const [],
          zh: _zh,
          en: _en,
          androidFeatures: false,
          ios: true,
        ))
          hit.spot?.id,
      ];
      expect(ids('桌面宠物'), contains(Spots.petOutsideApp.id));
      expect(ids('悬浮窗里显示'), isNot(contains('pet-overlay-shows')));
    });

    test('Android system commands find the phone page, not the engine shell', () {
      final androidShell = SettingsIndex.entry(SettingsPageId.phoneAndroidShell);
      for (final query in ['Android Shell', '系统命令', 'system-command']) {
        expect(_search(query).first.spot, androidShell, reason: query);
      }
      expect(_ids('bash'), isNot(contains(SettingsIndex.entry(SettingsPageId.shell).id)));
    });

    test('「始终允许」 finds the always-allow page', () {
      final alwaysAllow = SettingsIndex.entry(SettingsPageId.phoneAlwaysAllow);
      for (final query in ['始终允许', 'always allow']) {
        expect(_ids(query).first, alwaysAllow.id, reason: query);
      }
      expect(_ids('不再询问'), contains(alwaysAllow.id));
    });

    test('lower case, full width folded, diacritics folded, spaces dropped', () {
      expect(normalizeQuery('ＡＰＩ　Key'), 'apikey');
      expect(normalizeQuery(' Dark  Mode '), 'darkmode');
      expect(normalizeQuery('深 色'), '深色');
      expect(normalizeQuery('Configuración'), 'configuracion');
      expect(normalizeQuery('Español'), 'espanol');
      expect(normalizeQuery('Búsqueda'), 'busqueda');
      expect(normalizeQuery('Pingüino'), 'pinguino');
      expect(normalizeQuery('Configuracio\u0301n'), 'configuracion');
      expect(normalizeQuery('Ещё'), 'еще');
    });

    test('diacritic-folded search matches accented Spanish titles and active catalog', () {
      final spot = SettingSpot(
        'es-spot',
        page: SettingsPageId.about,
        title: (l) => l.localeName == 'es' ? 'Configuración en Español' : 'Settings',
        keywords: (l) => l.localeName == 'es' ? 'Búsqueda, Idioma' : 'Search',
      );
      final fakeEs = _FakeEsL10n();
      final index = SettingsSearchIndex(spots: [spot], features: const [], active: fakeEs, zh: _zh, en: _en);
      expect(index.search('configuracion').single.spot, same(spot));
      expect(index.search('espanol').single.spot, same(spot));
      expect(index.search('busqueda').single.spot, same(spot));
      expect(index.search('settings').single.spot, same(spot));
    });

    test('the hidden appearance page no longer surfaces in the index', () {
      for (final q in ['深色', 'dark', 'Dark mode']) {
        expect(_ids(q), isNot(contains(Spots.darkMode.id)), reason: q);
      }
    });

    test('「保活」 and 「后台保活」 find 后台运行 by the old names, and say so', () {
      final hit = _search('保活').first;
      expect(hit.spot, SettingsIndex.entry(SettingsPageId.background));
      expect(hit.synonym, '保活');
      expect(_search('后台保活').first.spot, SettingsIndex.entry(SettingsPageId.background));
      final title = _search('后台运行').first;
      expect(title.spot, SettingsIndex.entry(SettingsPageId.background));
      expect(title.synonym, isNull);
    });

    test('renamed pages answer to their old names', () {
      for (final (old, page) in [('模型渠道', SettingsPageId.models), ('语音识别', SettingsPageId.voice)]) {
        expect(_ids(old), contains(SettingsIndex.entry(page).id), reason: old);
      }
      expect(_ids('引擎'), contains(SettingsIndex.entry(SettingsPageId.engine).id));
    });

    test('「别问我」 and 「自动执行命令」 both find 权限', () {
      final permission = SettingsIndex.entry(SettingsPageId.permission).id;
      expect(_ids('别问我'), contains(permission));
      expect(_ids('自动执行命令'), contains(permission));
      // Gone from the hub: it is 权限's 完全权限 now.
      expect(_ids('自动执行命令').first, permission);
    });

    test('「api key」 does not surface the hidden account and web search entries', () {
      final ids = _ids('api key');
      expect(ids, isNot(contains(SettingsIndex.entry(SettingsPageId.account).id)));
      expect(ids, isNot(contains(Spots.webSearchKey.id)));
    });

    test('「宠物」: the pets page first', () {
      expect(_ids('宠物').first, SettingsIndex.entry(SettingsPageId.pets).id);
      expect(_ids('pets').first, SettingsIndex.entry(SettingsPageId.pets).id);
    });

    test('a title beats a synonym, a synonym the path; frequent wins a tie', () {
      final hits = _search(_zh.hubSettingsPhoneControl);
      expect(hits.first.match, SearchMatch.titleExact);
      for (final (a, b) in [for (var i = 1; i < hits.length; i++) (hits[i - 1], hits[i])]) {
        expect(a.score, greaterThanOrEqualTo(b.score));
      }
    });

    test('全部功能 cards are searched too, but not the ones that open a settings page', () {
      expect(_ids('自动化'), contains('feature:schedules'));
      expect(_ids('Automations'), contains('feature:schedules'));
      expect(_ids('权限').where((id) => id.startsWith('feature:')), isEmpty);
    });

    test('at most twenty, none for an empty query', () {
      expect(_search('设置').length, lessThanOrEqualTo(searchLimit));
      expect(_search('  '), isEmpty);
    });
  });

  group('the page', () {
    testWidgets('before typing: common words fill the field', (tester) async {
      await _pumpSearch(tester);
      for (final word in SettingsSearchPage.suggestions(_zh)) {
        expect(find.text(word), findsOneWidget);
      }
      await tester.tap(find.text(_zh.botsPets));
      await tester.pumpAndSettle();
      expect(find.text(_zh.botsPets), findsWidgets);
    });

    testWidgets('a synonym hit names the synonym after the title', (tester) async {
      await _pumpSearch(tester);
      await _type(tester, '别问我');
      expect(find.textContaining(' · 别问我'), findsWidgets);
    });

    testWidgets('a result opens its page at the row, back comes here, and the search is remembered', (tester) async {
      await _pumpSearch(tester);
      final target = Spots.phoneConfirm;
      final query = target.title(_zh);
      await _type(tester, query);
      await tester.tap(find.widgetWithText(ListPageRow, query).last);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.widget<SpotFocus>(find.byType(SpotFocus)).target, target.id);
      await tester.pump(const Duration(seconds: 2));

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSearchPage), findsOneWidget);
      expect(_container(tester).read(recentSearchesProvider), [query]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(RecentSearches.key), [query]);
    });

    testWidgets('recent searches show before typing and fill the field', (tester) async {
      SharedPreferences.setMockInitialValues({
        RecentSearches.key: ['保活', 'api key'],
      });
      await _pumpSearch(tester);
      expect(find.text('最近'), findsOneWidget);
      await tester.tap(find.text('保活'));
      await tester.pumpAndSettle();
      expect(find.text('后台运行 · 保活'), findsOneWidget);
    });

    testWidgets('a row that isn\'t there right now says why', (tester) async {
      await _pumpSearch(tester, overrides: _overrides(host: const HostRef.ssh('lab')));
      await _type(tester, Spots.phoneFiles.title(_zh));
      expect(find.text('连接本机时可用'), findsWidgets);
    });

    testWidgets('nothing found: 问 AI with the question as typed, into a new chat', (tester) async {
      await _pumpSearch(tester);
      await _type(tester, '怎么把对话导出成 PDF');
      expect(find.text('没有找到相关设置'), findsOneWidget);
      await tester.tap(find.text('问 AI：「怎么把对话导出成 PDF」'));
      await tester.pumpAndSettle();
      expect(_container(tester).read(composeInboxProvider).single.text, '/dsh-go-guide 怎么把对话导出成 PDF');
    });

    testWidgets('no 问 AI in 网页模式', (tester) async {
      await _pumpSearch(tester, overrides: [..._overrides(), askAiAvailableProvider.overrideWithValue(false)]);
      await _type(tester, '怎么把对话导出成 PDF');
      expect(find.text('没有找到相关设置'), findsOneWidget);
      expect(find.textContaining('问 AI'), findsNothing);
    });

    testWidgets('on HarmonyOS: the lite index does not surface launcher appearance entries', (tester) async {
      await _pumpSearch(tester, overrides: [..._overrides(), operatingSystemProvider.overrideWithValue('ohos')]);
      for (final q in [_zh.pluginsAppIcon, _zh.launchScreenTitle, _zh.iconShortcutRow]) {
        await _type(tester, q);
        expect(find.text(q), findsOneWidget, reason: q); // The query itself.
        expect(find.text(_zh.harmonySearchUnavailable), findsNothing, reason: q);
      }
    });

    testWidgets('on HarmonyOS: what only Android has says so, a typo stays a typo', (tester) async {
      await _pumpSearch(tester, overrides: [..._overrides(), operatingSystemProvider.overrideWithValue('ohos')]);
      for (final q in ['Android Shell']) {
        await _type(tester, q);
        expect(find.text(_zh.harmonySearchUnavailable), findsOneWidget, reason: q);
        expect(find.text('没有找到相关设置'), findsNothing, reason: q);
      }
      // 手机操控 by its old name finds what stands in for it there.
      for (final q in ['手机操控', 'phone control']) {
        await _type(tester, q);
        expect(find.text(_zh.harmonySearchUnavailable), findsNothing, reason: q);
        expect(find.textContaining(_zh.systemActionsTitle, findRichText: true), findsWidgets, reason: q);
      }
      await _type(tester, '怎么把对话导出成 PDF');
      expect(find.text('没有找到相关设置'), findsOneWidget);
      expect(find.text(_zh.harmonySearchUnavailable), findsNothing);
      await _type(tester, '后台运行');
      expect(find.text('没有找到相关设置'), findsNothing);
      expect(find.text(_zh.harmonySearchUnavailable), findsNothing);
    });

    testWidgets('on HarmonyOS: hidden progress notification settings stay out of search', (tester) async {
      await _pumpSearch(tester, overrides: [..._overrides(), operatingSystemProvider.overrideWithValue('ohos')]);
      await _type(tester, '进度通知');
      expect(find.text(_zh.harmonyLiveSwitch), findsNothing);
      expect(find.text(_zh.liveSettingsSwitch), findsNothing);
    });

    testWidgets('on Android: those words find their pages, and it never says so', (tester) async {
      await _pumpSearch(tester, overrides: [..._overrides(), operatingSystemProvider.overrideWithValue('android')]);
      for (final q in ['悬浮窗', '手机操控', '无障碍', 'phone control', '电池优化']) {
        await _type(tester, q);
        expect(find.text('没有找到相关设置'), findsNothing, reason: q);
        expect(find.text(_zh.harmonySearchUnavailable), findsNothing, reason: q);
      }
      await _type(tester, '怎么把对话导出成 PDF');
      expect(find.text('没有找到相关设置'), findsOneWidget);
      expect(find.text(_zh.harmonySearchUnavailable), findsNothing);
    });
  });

  group('ways in', () {
    testWidgets('the lite hub does not expose a search capsule', (tester) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(
        goldenApp(home: const SettingsScreen(), brightness: Brightness.light, overrides: _overrides()),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-search')), findsNothing);
    });

    testWidgets('holding the drawer gear does nothing; a tap opens settings', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        goldenApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: IdentityBar(onSettings: () => tapped++),
            ),
          ),
          brightness: Brightness.light,
          overrides: _overrides(),
        ),
      );
      await tester.pumpAndSettle();
      final gear = find.byKey(const ValueKey('identity-settings'));
      await tester.longPress(gear);
      await tester.pumpAndSettle();
      expect(tapped, 0);
      await tester.tap(gear);
      await tester.pumpAndSettle();
      expect(tapped, 1);
    });
  });
}

class _FakeEsL10n extends L10nEn {
  _FakeEsL10n() : super('es');
}
