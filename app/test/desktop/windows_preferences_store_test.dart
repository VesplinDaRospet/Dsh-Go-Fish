// DSH Go Fish: real-filesystem tests for the patched Windows preferences store.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_windows/src/durable_json_store.dart';

void main() {
  late Directory root;
  late String primaryPath;
  late File primary;
  late File backup;
  late File pending;

  setUp(() {
    root = Directory.systemTemp.createTempSync('dsh-go-fish-prefs-');
    primaryPath = '${root.path}${Platform.pathSeparator}shared_preferences.json';
    primary = File(primaryPath);
    backup = File('$primaryPath.bak');
    pending = File('$primaryPath.tmp');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('writes a durable primary, rotates the previous good copy and keeps UTF-8 data', () {
    const v1 = <String, Object>{
      'theme': '浅色',
      'count': 1,
      'nested': <String, Object>{'yes': true},
    };
    const v2 = <String, Object>{'theme': '深色', 'count': 2};
    const v3 = <String, Object>{
      'theme': '跟随系统',
      'count': 3,
      'list': <Object>['a', '一'],
    };

    writeDurableJsonObject(primaryPath, v1);
    expect(readDurableJsonObject(primaryPath), equals(v1));
    expect(backup.existsSync(), isFalse);
    expect(pending.existsSync(), isFalse);

    writeDurableJsonObject(primaryPath, v2);
    expect(readDurableJsonObject(primaryPath), equals(v2));
    expect(json.decode(backup.readAsStringSync()), equals(v1));
    expect(pending.existsSync(), isFalse);

    writeDurableJsonObject(primaryPath, v3);
    expect(readDurableJsonObject(primaryPath), equals(v3));
    expect(json.decode(backup.readAsStringSync()), equals(v2));
  });

  test('an all-zero primary like the reboot failure recovers the last good backup', () {
    const v1 = <String, Object>{'fontScale': 1.0, 'welcomeSeen': true};
    const v2 = <String, Object>{'fontScale': 1.2, 'welcomeSeen': true, 'extra': 'newer'};
    writeDurableJsonObject(primaryPath, v1);
    writeDurableJsonObject(primaryPath, v2);
    expect(v1.length, lessThan(v2.length));
    primary.writeAsBytesSync(List<int>.filled(primary.lengthSync(), 0), flush: true);
    expect(primary.readAsBytesSync().every((b) => b == 0), isTrue);

    final warnings = <String>[];
    expect(readDurableJsonObject(primaryPath, onWarning: warnings.add), equals(v1));
    expect(warnings, isNotEmpty);
    expect(warnings.join(' '), contains('durable backup'));
  });

  test('zero-filled primary with no backup falls back to defaults then becomes writable', () {
    primary.writeAsBytesSync(List<int>.filled(16384, 0), flush: true);
    final warnings = <String>[];
    expect(readDurableJsonObject(primaryPath, onWarning: warnings.add), isEmpty);
    expect(warnings.join(' '), contains('continuing with defaults'));

    const fresh = <String, Object>{'fresh': true, 'count': 7};
    writeDurableJsonObject(primaryPath, fresh);
    expect(readDurableJsonObject(primaryPath), equals(fresh));
    expect(primary.readAsStringSync(), isNot(isEmpty));
    expect(pending.existsSync(), isFalse);
  });

  test('truncated JSON recovers backup and the next write never overwrites that backup with corruption', () {
    const v1 = <String, Object>{'theme': 'blue', 'stable': true};
    const v2 = <String, Object>{'theme': 'green', 'stable': true};
    writeDurableJsonObject(primaryPath, v1);
    writeDurableJsonObject(primaryPath, v2);
    primary.writeAsStringSync('{"theme":"broken', flush: true);

    expect(readDurableJsonObject(primaryPath), equals(v1));
    const repaired = <String, Object>{'theme': 'red', 'stable': true, 'repaired': true};
    writeDurableJsonObject(primaryPath, repaired);
    expect(readDurableJsonObject(primaryPath), equals(repaired));
    expect(json.decode(backup.readAsStringSync()), equals(v1));
    expect(pending.existsSync(), isFalse);
  });

  test('recovers a flushed pending write when the primary and backup are gone', () {
    const v1 = <String, Object>{'old': true};
    const completedPending = <String, Object>{'pending': 'already flushed', 'n': 2};
    writeDurableJsonObject(primaryPath, v1);
    pending.writeAsStringSync(json.encode(completedPending), flush: true);
    primary.deleteSync();
    final warnings = <String>[];
    expect(readDurableJsonObject(primaryPath, onWarning: warnings.add), equals(completedPending));
    expect(warnings.join(' '), contains('completed pending write'));
  });

  test('an unserializable update leaves the primary and backup untouched', () {
    const v1 = <String, Object>{'state': 'one'};
    const v2 = <String, Object>{'state': 'two'};
    writeDurableJsonObject(primaryPath, v1);
    writeDurableJsonObject(primaryPath, v2);
    expect(() => writeDurableJsonObject(primaryPath, <String, Object>{'bad': Object()}), throwsA(anything));
    expect(readDurableJsonObject(primaryPath), equals(v2));
    expect(json.decode(backup.readAsStringSync()), equals(v1));
  });
}
