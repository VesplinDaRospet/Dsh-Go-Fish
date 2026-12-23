// The self-managed release keeps its own Windows identity and state.
import 'dart:io';

import 'package:dsh_app/desktop/local_computer.dart';
import 'package:dsh_app/state/app_info.dart';
import 'package:dsh_app/state/fork_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fork layout isolates host binaries, agent data and the managed DSH engine', () {
    final temp = Directory.systemTemp.createTempSync('dsh-fork-profile-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final env = {'USERPROFILE': temp.path};
    final place = LocalHostPlace.ofThisComputer(
      environment: env,
      executablePath: '${temp.path}/bin/dsh_go.exe',
      forkLayout: true,
    );
    final root = '${temp.path}/.dsh-go-fish';
    expect(place.forkProfile, isTrue);
    expect(place.root.path, root);
    expect(place.data.path, '$root/agents');
    expect(place.environment['DSH_GO_HOST_HOME'], '$root/host');
    expect(place.environment['DSH_HOME'], '$root/engine');
    expect(place.environment['DSH_GO_AUTOSTART_NAME'], 'dsh-go-fish-agents');
    expect(place.environment.containsKey('HOME'), isFalse, reason: 'still starts in the real user home');
  });

  test('upstream layout remains the default outside a fork release', () {
    final temp = Directory.systemTemp.createTempSync('dsh-upstream-profile-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final env = {'USERPROFILE': temp.path};
    final place = LocalHostPlace.ofThisComputer(
      environment: env,
      executablePath: '${temp.path}/bin/dsh_go.exe',
      forkLayout: false,
    );
    expect(place.forkProfile, isFalse);
    expect(place.root.path, '${temp.path}/.dsh-go');
    expect(place.data.path, '${temp.path}/.dsh-go/agents');
    expect(place.dataRoot, isNull);
    expect(place.environment, isEmpty);
  });

  test('release defines select the fork profile and its visible product name', () {
    expect(forkProductName, 'DSH Go Fish');
    expect(AppInfo.name, forkProfileEnabled ? 'DSH Go Fish' : 'DSH Go');
    final temp = Directory.systemTemp.createTempSync('dsh-profile-default-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final place = LocalHostPlace.ofThisComputer(
      environment: {'USERPROFILE': temp.path},
      executablePath: '${temp.path}/bin/dsh_go.exe',
    );
    expect(place.forkProfile, forkProfileEnabled);
    expect(
      place.root.path,
      '${temp.path}/${forkProfileEnabled ? forkStorageDirectoryName : upstreamStorageDirectoryName}',
    );
    if (forkProfileEnabled) {
      expect(place.dataRoot?.path, '${place.root.path}/agents');
      expect(place.environment['DSH_HOME'], '${place.root.path}/engine');
    }
  });
}
