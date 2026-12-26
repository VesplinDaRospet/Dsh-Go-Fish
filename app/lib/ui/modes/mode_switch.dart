// The Fish shell has one mode: 工作, the ordinary DSH chat. The companion room
// and tavern mode were removed together with their pages and services. This
// small compatibility surface keeps older shared widgets compiling without
// retaining any way into a retired mode.
import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../../state/app_mode_state.dart';

Widget appModePage(AppMode mode) => throw ArgumentError.value(mode, 'mode', '工作 is the home and the only mode');
void openAppMode(BuildContext context, AppMode mode) {}
void feelAppMode(AppMode mode) {}
Future<void> showModeSheet(BuildContext context, {required AppMode current}) async {}

class ModeKey extends StatelessWidget {
  const ModeKey({super.key, this.current = AppMode.work, this.size = 36, this.tier});
  final AppMode current;
  final double size;
  final Object? tier;
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Compact label used by the retired mode picker's remaining caller.
String appModeShortLabel(L10n l10n, AppMode mode) => l10n.modeWork;
