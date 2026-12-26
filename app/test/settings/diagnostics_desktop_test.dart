// Desktop has no LocalRuntimeState: the phone diagnostics page showed an
// unsupported, disconnected shell there, so Windows must neither list it as a
// hub row nor return it from settings search. Phones keep it.

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/settings/index/spots.dart';
import 'package:dsh_app/ui/settings/search/settings_search.dart';
import 'package:flutter_test/flutter_test.dart';

final _zh = lookupL10n(AppLocale.zhCN);
final _en = lookupL10n(AppLocale.en);

Iterable<SettingsPageId> _pages(String query, {required bool desktop}) => searchSettings(
  query,
  spots: SettingsIndex.spots,
  features: const [],
  zh: _zh,
  en: _en,
  desktop: desktop,
).map((hit) => hit.spot?.page).whereType<SettingsPageId>();

void main() {
  test('desktop settings search never offers the phone-only diagnostics page', () {
    for (final query in ['诊断', 'diagnostics', '运行环境', '导出诊断包']) {
      expect(_pages(query, desktop: true), isNot(contains(SettingsPageId.diagnostics)), reason: query);
    }
  });

  test('mobile builds keep the diagnostics page, desktop does not expose it', () {
    final page = SettingsIndex.page(SettingsPageId.diagnostics);
    expect(page.title(_zh), _zh.phoneEngineDiagnostics);
    expect(SettingsIndex.entry(SettingsPageId.diagnostics).opens, SettingsPageId.diagnostics);
  });
}
