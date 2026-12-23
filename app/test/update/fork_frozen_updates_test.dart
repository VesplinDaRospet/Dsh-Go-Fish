import 'package:dsh_app/state/update_state.dart';
import 'package:dsh_app/update/update_config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  group('stable fork update policy', () {
    test('frozen sources have no metadata or download routes', () {
      final sources = frozenUpdateSources();
      expect(sources.channel, isNull);
      expect(sources.feed, isNull);
      expect(sources.useGithubApi, isFalse);
      expect(sources.mirrors, isEmpty);
      expect(sources.metadataEndpoints(), isEmpty);
      expect(sources.metadataEndpoints(preferred: 'api'), isEmpty);
      expect(sources.downloadUrls([Uri.parse('https://github.com/example/release.exe')]), isEmpty);
    });

    test('frozen controller loads no offers and never reaches the network', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({
        'update_auto_check': true,
        'update_last_checked': 0,
        'update_last_attempt': 0,
      });
      final http = FakeHttp();
      final installer = FakeInstaller();
      const upstream = UpdateSources(mirrors: [UpdateMirror.github]);
      final container = ProviderContainer(
        overrides: [
          forkFrozenUpdatesProvider.overrideWithValue(true),
          updateHttpProvider.overrideWithValue(http),
          updateInstallerProvider.overrideWithValue(installer),
          // Even a provider override naming upstream cannot activate a frozen build.
          updateSourcesProvider.overrideWithValue(upstream),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(appUpdateProvider.notifier);
      await controller.ready;
      final state = container.read(appUpdateProvider);
      expect(state.loaded, isTrue);
      expect(state.installable, isFalse);
      expect(state.checkable, isFalse);
      expect(state.autoCheck, isFalse);
      expect(state.check, UpdateCheckPhase.idle);
      expect(state.latest, isNull);
      expect(state.hasUpdate, isFalse);
      expect(await controller.autoCheckIfDue(), isFalse);
      expect(await controller.check(), UpdateCheckPhase.idle);
      expect(http.requests, isEmpty);
    });
  });
}
