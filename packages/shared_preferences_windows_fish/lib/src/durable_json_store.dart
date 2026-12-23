// DSH Go Fish: crash-safe storage for the Windows preferences plugin.
//
// The upstream implementation truncates the live JSON file in place without
// flushing it. A power loss or hard reset can therefore leave a zero-filled or
// partially written primary file. This store keeps the live file atomic and
// retains the previous decodable version as a sibling backup.

import 'dart:convert';
import 'dart:io';

const String _backupSuffix = '.bak';
const String _pendingSuffix = '.tmp';

Map<String, Object>? _decodeObject(File file) {
  if (!file.existsSync()) return null;
  try {
    final String encoded = file.readAsStringSync();
    if (encoded.isEmpty) return null;
    final Object? decoded = json.decode(encoded);
    if (decoded is! Map) return null;
    final Map<String, Object> values = <String, Object>{};
    for (final entry in decoded.entries) {
      final Object? key = entry.key;
      final Object? value = entry.value;
      if (key is! String || value == null) return null;
      values[key] = value;
    }
    return values;
  } catch (_) {
    return null;
  }
}

/// Reads [primaryPath], falling back to the last good backup and then to an
/// already-flushed pending write. Missing or unreadable files never escape as
/// an exception: with no usable copy the caller gets fresh empty defaults.
Map<String, Object> readDurableJsonObject(
  String primaryPath, {
  void Function(String message)? onWarning,
}) {
  final File primary = File(primaryPath);
  final bool primaryWasPresent = primary.existsSync();
  final Map<String, Object>? current = _decodeObject(primary);
  if (current != null) return current;
  if (primaryWasPresent) {
    onWarning
        ?.call('Saved preferences are unreadable; checking recovery copies.');
  }

  final Map<String, Object>? backup =
      _decodeObject(File('$primaryPath$_backupSuffix'));
  if (backup != null) {
    onWarning?.call('Recovered preferences from the last durable backup.');
    return backup;
  }
  final Map<String, Object>? pending =
      _decodeObject(File('$primaryPath$_pendingSuffix'));
  if (pending != null) {
    onWarning?.call('Recovered preferences from a completed pending write.');
    return pending;
  }
  if (primaryWasPresent) {
    onWarning?.call(
        'No readable preferences copy remains; continuing with defaults.');
  }
  return <String, Object>{};
}

/// Publishes [values] without ever truncating the last readable version.
///
/// 1. Write and flush a sibling temporary file, then read it back and decode it.
/// 2. Keep the old primary as `.bak` (or discard it if it was already corrupt).
/// 3. Atomically rename the verified temporary file onto the primary name.
///
/// Throws if the durable temporary write cannot be completed; the caller's
/// existing primary and backup are left untouched in that case.
void writeDurableJsonObject(String primaryPath, Map<String, Object> values) {
  final String encoded = json.encode(values);
  final List<int> bytes = utf8.encode(encoded);
  final File primary = File(primaryPath);
  final File temporary = File('$primaryPath$_pendingSuffix');
  final File backup = File('$primaryPath$_backupSuffix');
  primary.parent.createSync(recursive: true);

  final RandomAccessFile handle = temporary.openSync(mode: FileMode.write);
  try {
    handle.writeFromSync(bytes);
    handle.flushSync();
  } finally {
    handle.closeSync();
  }
  if (_decodeObject(temporary) == null) {
    throw const FileSystemException(
        'Preferences temporary write failed verification');
  }

  if (primary.existsSync()) {
    if (_decodeObject(primary) != null) {
      if (backup.existsSync()) backup.deleteSync();
      primary.renameSync(backup.path);
    } else {
      // Never rotate a damaged primary over a still-good backup.
      primary.deleteSync();
    }
  }
  temporary.renameSync(primary.path);
}
