import 'dart:io';

import 'package:dsh_app/themes/bundled_theme.dart';
import 'package:dsh_app/themes/theme_library.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _ArchiveBundle extends AssetBundle {
  @override
  Future<ByteData> load(String key) async {
    expect(key, fatFishThemeAsset);
    final bytes = await File(fatFishThemeAsset).readAsBytes();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }

  @override
  Future<T> loadStructuredData<T>(String key, Future<T> Function(String value) parser) async =>
      parser(await loadString(key));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('bundled FatFish is a valid renamed pack with attribution, typography and fonts', () async {
    final root = await Directory.systemTemp.createTemp('fatfish-bundle-');
    addTearDown(() => root.delete(recursive: true));
    final library = ThemeLibrary(() async => root);
    final id = await ensureBundledFatFishTheme(bundle: _ArchiveBundle(), library: library, rootDirectory: () async => root);
    expect(id, fatFishThemeId);
    final pack = await library.load(id!);
    expect(pack.publicId, 'fish-theme');
    expect(pack.name, 'FatFish');
    expect(pack.titleZh, '肥鱼肥鱼肥');
    expect(pack.titleEn, 'FatFish');
    expect(pack.author, 'YOUNG-FELIX');
    expect(pack.license, 'LicenseRef-Author-Permission');
    expect(pack.description, startsWith('FatFish：'));
    expect(pack.description, isNot(contains('Fish-theme-v3')));
    expect(pack.typography.readingScale, 1.10);
    expect(pack.typography.readingLineHeight, 1.55);
    expect(pack.typography.readingLetterSpacing, -0.2);
    expect(pack.typography.uiFont, 'Poppins.ttf');
    expect(pack.typography.headingFont, 'TerraPaperSerif-SemiBold.ttf');
    final folder = pack.folderPath!;
    for (final name in ['theme.json', 'Poppins.ttf', 'TerraPaperSerif-SemiBold.ttf']) {
      expect(await File('$folder/$name').exists(), isTrue, reason: '$folder/$name');
    }
    expect(await ensureBundledFatFishTheme(bundle: _ArchiveBundle(), library: library, rootDirectory: () async => root), id);
  });
}
