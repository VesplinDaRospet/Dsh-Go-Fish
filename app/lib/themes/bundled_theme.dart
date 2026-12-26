import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme_library.dart';

/// The bundled appearance pack and its local library id.
const fatFishThemeAsset = 'assets/themes/fish-theme.zip';
const fatFishThemeId = 'user-fish-theme';
const _installedMarker = '.fatfish-default-v3';

/// Appearance preferences shared with [AppearanceController].
const themePackPrefKey = 'appearance.theme_pack';
const themePackChosenPrefKey = 'appearance.theme_pack_chosen';

/// Installs the bundled FatFish pack on first use. The archive is the original
/// author pack, renamed with attribution retained; its fonts stay inside the pack.
Future<String?> ensureBundledFatFishTheme({
  AssetBundle? bundle,
  ThemeLibrary? library,
  Future<Directory> Function()? rootDirectory,
}) async {
  try {
    final root = await (rootDirectory ?? themeLibraryRoot)();
    final marker = File('${root.path}/$_installedMarker');
    final folder = Directory('${root.path}/$fatFishThemeId');
    if (await marker.exists() && await folder.exists()) return fatFishThemeId;
    final data = await (bundle ?? rootBundle).load(fatFishThemeAsset);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    await root.create(recursive: true);
    final staging = File('${root.path}/.fatfish-install.zip');
    await staging.writeAsBytes(bytes, flush: true);
    try {
      final result = await (library ?? ThemeLibrary(themeLibraryRoot)).install(staging, replaceExisting: true);
      if (result.id != fatFishThemeId) return null;
      await marker.writeAsString('FatFish / 肥鱼肥鱼肥\n', flush: true);
      return result.id;
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  } catch (error) {
    debugPrint('FatFish bundled theme unavailable: $error');
    return null;
  }
}

/// Called during startup before the first frame. Only a profile that has never
/// chosen a palette or background receives the bundled appearance, and an
/// explicitly chosen glass theme is never overridden on later launches.
Future<void> prepareBundledDefaultTheme() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(themePackPrefKey) != null || (prefs.getBool(themePackChosenPrefKey) ?? false)) return;
    final id = await ensureBundledFatFishTheme();
    if (id != null) await prefs.setString(themePackPrefKey, id);
  } catch (error) {
    debugPrint('FatFish default theme could not be prepared: $error');
  }
}
