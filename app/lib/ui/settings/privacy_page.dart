// 隐私与分享: links and configuration you choose to share, plus the official
// DSH session-log upload setting when the host serves it. The fish shell adds
// no analytics of its own. On HarmonyOS, while saved credentials can't be
// read, also the way to clear them.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../desktop/platform.dart';
import '../../l10n/l10n.dart';
import '../../state/credential_recovery.dart';
import '../../state/engine_settings_state.dart';
import '../phone/phone_control_screen.dart';
import '../engine_settings/schema_form.dart';
import '../share_code/profile_share_sheet.dart';
import '../share_hosted/hosted_links_tile.dart';
import '../shell/page_frame.dart';
import 'credential_recovery_dialog.dart';
import 'settings_widgets.dart';

// Official DSH wording, taken verbatim from
// @deepseek-ai/dsh-client-ui-settings-session-log. Other locales fall back to
// the official English copy rather than inventing a different setting name.
const _sessionLogZhTitle = '在使用官方模型 API 时上传 Session Log';
const _sessionLogZhDescription = '帮助改进 DeepSeek 模型与产品';
const _sessionLogEnTitle = 'Upload session log when using the official model API';
const _sessionLogEnDescription = 'Help improve DeepSeek models and products.';
const _localDataZh = '除上述官方 DSH 的 session log 上传设置外，其余数据均完全保留在本地。';
const _localDataEn =
    'Apart from the official DSH session log upload setting above, all other data stays entirely on the device.';

class PrivacyPage extends ConsumerWidget {
  const PrivacyPage({super.key});

  static const logNamespace = 'session-log-deepseek';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final engine = ref.watch(engineSettingsProvider).value;
    return AppPage.list(
      title: l10n.hubPrivacy,
      children: [
        SettingsSection(
          title: l10n.hubPrivacySharing,
          children: [
            const HostedLinksSettingsTile(icon: false),
            SettingsTile(spot: Spots.shareConfig, onTap: () => unawaited(showShareProfileSheet(context))),
          ],
        ),
        if (ref.watch(credentialsUnreadableProvider).value ?? false)
          SettingsSection(
            title: l10n.harmonyCredentialsSection,
            children: [
              SettingsTile(
                title: l10n.harmonyCredentialsClear,
                subtitle: l10n.harmonyCredentialsUnreadable,
                danger: true,
                onTap: () => unawaited(confirmCredentialRecovery(context, ref)),
              ),
            ],
          ),
        if (engine != null && engine.served(logNamespace))
          ...schemaFormGroups([
            SchemaFormSection(
              footer: Localizations.localeOf(context).languageCode == 'zh' ? _localDataZh : _localDataEn,
              fields: [
                SchemaFieldSpec(
                  logNamespace,
                  const ['enabled'],
                  copy: FieldCopy(
                    label: Localizations.localeOf(context).languageCode == 'zh'
                        ? _sessionLogZhTitle
                        : _sessionLogEnTitle,
                    hint: Localizations.localeOf(context).languageCode == 'zh'
                        ? _sessionLogZhDescription
                        : _sessionLogEnDescription,
                  ),
                ),
              ],
            ),
          ], settings: engine),
        if (!isDesktop)
          SettingsSection(
            title: l10n.phoneLocalOcrTitle,
            footer: Text('${l10n.phoneLocalOcrDisclosure}\n\n${l10n.phoneLocalOcrDetails}'),
            children: [
              ListTile(
                title: Text(l10n.phoneLocalOcrTitle),
                onTap: () => unawaited(
                  Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => const PhoneControlScreen())),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
