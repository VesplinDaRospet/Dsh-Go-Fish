// 模式: only 工作 remains in the Fish shell. Kept as a small compatibility state
// so older pages that ask which mode is active still build; both retired modes
// (伙伴 and 酒馆) migrate to 工作 on load.
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppMode { work }

class AppModeState {
  const AppModeState({this.startup = AppMode.work, this.loaded = false});
  final AppMode startup;
  final bool loaded;
}

class AppModeController extends Notifier<AppModeState> {
  static const key = 'app_mode.startup';
  @override
  AppModeState build() {
    unawaited(_load());
    return const AppModeState();
  }

  Future<void> _load() async {
    // Unknown stored names (including the retired companion/tavern) map to work.
    if (!state.loaded) state = const AppModeState(loaded: true);
  }

  Future<void> setStartup(AppMode mode) async {
    state = AppModeState(startup: mode, loaded: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, mode.name);
    } catch (_) {}
  }
}

final appModeProvider = NotifierProvider<AppModeController, AppModeState>(AppModeController.new);
