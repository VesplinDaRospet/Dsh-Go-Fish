import 'package:dsh_app/state/app_info.dart';
import 'package:dsh_app/ui/settings/about_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';

void main() {
  testWidgets('about page keeps the original author and adds only our fork repository', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(testApp(const AboutPage()));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('about-author-name')), findsOneWidget);
    expect(find.text(AppInfo.author), findsOneWidget);
    for (final key in ['website', 'bilibili', 'x', 'github']) {
      expect(find.byKey(ValueKey('about-author-$key')), findsOneWidget);
    }
    final fork = find.byKey(const ValueKey('about-fork-repository'));
    expect(fork, findsOneWidget);
    expect(find.descendant(of: fork, matching: find.text('GitHub')), findsOneWidget);
    expect(find.descendant(of: fork, matching: find.text(AppInfo.forkRepo)), findsOneWidget);
    expect(AppInfo.forkRepoUrl, 'https://github.com/VesplinDaRospet/Dsh-Go-Fish');

    for (final removed in ['鲸屿', '检查更新', '自动检查更新', '有新版本', '给 DSH Go 点个 star']) {
      expect(find.textContaining(removed), findsNothing, reason: removed);
    }
  });
}
