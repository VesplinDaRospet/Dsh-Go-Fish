import 'dart:io';

import 'package:dsh_app/desktop/channels.dart';
import 'package:dsh_app/desktop/native/files_channel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory downloads;

  setUp(() async {
    downloads = await Directory.systemTemp.createTemp('dsh-media-desktop-');
    debugFilesOperatingSystem = 'windows';
    debugFilesEnvironment = const {};
    debugDownloadsDirectory = () async => downloads;
  });

  tearDown(() async {
    debugResetFilesChannel();
    if (await downloads.exists()) await downloads.delete(recursive: true);
  });

  test("desktop saveImage writes the picture bytes into the current Downloads root", () async {
    final bytes = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x42]);
    final saved =
        await handleMediaChannel('saveImage', {'bytes': bytes, 'name': '图片.png', 'mime': 'image/png'}) as String;

    expect(saved, '${downloads.path}${Platform.pathSeparator}图片.png');
    expect(await File(saved).readAsBytes(), bytes);
    expect(Directory('${downloads.path}${Platform.pathSeparator}DSH-Go').existsSync(), isFalse);
  });

  test('existing downloads are never overwritten and collision names stay readable', () async {
    final first = await handleMediaChannel('saveImage', {
      'bytes': Uint8List.fromList([1, 2, 3]),
      'name': 'schedule.png',
      'mime': 'image/png',
    }) as String;
    final second = await handleMediaChannel('saveImage', {
      'bytes': Uint8List.fromList([4, 5, 6, 7]),
      'name': 'schedule.png',
      'mime': 'image/png',
    }) as String;

    expect(second, '${downloads.path}${Platform.pathSeparator}schedule (1).png');
    expect(await File(first).readAsBytes(), [1, 2, 3]);
    expect(await File(second).readAsBytes(), [4, 5, 6, 7]);
  });

  test('a supplied path is reduced to a file name inside Downloads', () async {
    final saved = await handleMediaChannel('saveImage', {
      'bytes': Uint8List.fromList([9, 8, 7]),
      'name': r'..\..\escape.png',
      'mime': 'image/png',
    }) as String;

    expect(saved, '${downloads.path}${Platform.pathSeparator}escape.png');
    expect(await File(saved).readAsBytes(), [9, 8, 7]);
  });

  test('invalid arguments are refused without creating a file', () async {
    for (final args in <Object?>[
      {'bytes': Uint8List(0), 'name': 'empty.png'},
      {'bytes': 'not bytes', 'name': 'text.png'},
      {
        'bytes': Uint8List.fromList([1]),
        'name': '',
      },
      {
        'bytes': Uint8List.fromList([1]),
        'name': '..',
      },
      null,
    ]) {
      await expectLater(
        handleMediaChannel('saveImage', args),
        throwsA(isA<PlatformException>().having((error) => error.code, 'code', 'invalid')),
      );
    }
    expect(downloads.listSync(), isEmpty);
  });

  test('no Downloads folder is reported as downloads_unavailable', () async {
    debugDownloadsDirectory = () async => null;
    await expectLater(
      handleMediaChannel('saveImage', {
        'bytes': Uint8List.fromList([1]),
        'name': 'picture.png',
      }),
      throwsA(isA<PlatformException>().having((error) => error.code, 'code', 'downloads_unavailable')),
    );
  });

  test('methods that exist only on phones stay unavailable on desktop', () async {
    expect(identical(await handleMediaChannel('saveVideoFile', const {}), DesktopChannels.notAvailable), isTrue);
    expect(identical(await handleMediaChannel('openSettings', const {}), DesktopChannels.notAvailable), isTrue);
    expect(identical(DesktopChannels.handlers['dsh/media'], handleMediaChannel), isTrue);
  });
}
