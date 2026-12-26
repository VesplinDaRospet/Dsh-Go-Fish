import 'package:dsh_app/state/app_info.dart';
import 'package:dsh_app/ui/onboarding/official_channels_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';

void main() {
  testWidgets('first-run introduction describes DSH Go Fish and keeps upstream attribution', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1600);
    addTearDown(tester.view.reset);
    var continued = false;
    await tester.pumpWidget(testApp(OfficialChannelsPage(onContinue: () => continued = true)));
    await tester.pumpAndSettle();

    expect(find.text('DSH Go Fish'), findsOneWidget);
    expect(find.textContaining('移除应用内自动更新、鲸屿、桌宠、社区、创意工坊与酒馆'), findsOneWidget);
    expect(find.textContaining('FatFish'), findsOneWidget);
    expect(find.textContaining('Session Log 上传开关'), findsOneWidget);
    expect(find.textContaining('盗版'), findsNothing);
    expect(find.textContaining('投毒'), findsNothing);

    expect(find.text('DSH Go 原作者渠道'), findsOneWidget);
    for (final key in ['github', 'website', 'bilibili', 'x', 'author-github']) {
      expect(find.byKey(ValueKey('official-channel-$key')), findsOneWidget, reason: key);
    }
    expect(find.text(AppInfo.officialRepoHost), findsOneWidget);
    expect(find.text(AppInfo.officialWebsiteHost), findsOneWidget);
    expect(find.text(AppInfo.authorBilibiliName), findsOneWidget);
    expect(find.text('@${AppInfo.author}'), findsOneWidget);

    expect(find.text('DSH Go Fish 仓库'), findsOneWidget);
    final fork = find.byKey(const ValueKey('official-channel-fork-repository'));
    expect(fork, findsOneWidget);
    expect(find.descendant(of: fork, matching: find.text('GitHub')), findsOneWidget);
    expect(find.descendant(of: fork, matching: find.text(AppInfo.forkRepo)), findsOneWidget);
    expect(AppInfo.forkRepoUrl, 'https://github.com/VesplinDaRospet/Dsh-Go-Fish');

    await tester.ensureVisible(find.byKey(const ValueKey('official-channels-continue')));
    await tester.tap(find.byKey(const ValueKey('official-channels-continue')));
    expect(continued, isTrue);
  });
}
