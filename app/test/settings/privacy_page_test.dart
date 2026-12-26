import 'package:dsh_app/state/engine_settings_state.dart';
import 'package:dsh_app/ui/engine_settings/schema_form.dart';
import 'package:dsh_app/ui/settings/privacy_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';

const _titleZh = '在使用官方模型 API 时上传 Session Log';
const _hintZh = '帮助改进 DeepSeek 模型与产品';
const _footerZh = '除上述官方 DSH 的 session log 上传设置外，其余数据均完全保留在本地。';

final _officialSchema = SchemaNode.fromJson({
  'type': 'object',
  'dict': {
    'enabled': {
      'type': 'boolean',
      'meta': {'default': true},
    },
  },
});

class _Settings extends EngineSettingsController {
  _Settings(this.snapshot);
  final EngineSettings? snapshot;
  @override
  Future<EngineSettings?> build() async => snapshot;
}

class _Editor implements SettingsEditor {
  final sets = <(FieldRef, Object?)>[];

  @override
  void clearError(FieldRef field) {}

  @override
  Future<bool> set(FieldRef field, Object? value, {Object? fallback}) async {
    sets.add((field, value));
    return true;
  }

  @override
  Future<bool> reset(FieldRef field) async => true;

  @override
  Future<void> setSecret(FieldRef field, String value) async {}

  @override
  Future<void> clearSecret(FieldRef field) async {}
}

class _Source extends SchemaFormSource {
  _Source(this.settings, this.capture);
  final EngineSettings settings;
  final _Editor capture;
  @override
  EngineSettings? watch(WidgetRef ref) => settings;
  @override
  SettingsEditor editor(WidgetRef ref, EngineSettings snapshot) => capture;
}

Widget _app({required EngineSettings? settings, _Editor? editor}) {
  final source = settings == null ? null : _Source(settings, editor ?? _Editor());
  Widget page = const PrivacyPage();
  if (source != null) page = SchemaFormScope(source: source, child: page);
  return testApp(page, overrides: [engineSettingsProvider.overrideWith(() => _Settings(settings))]);
}

EngineSettings _served({bool? enabled, bool schemaDefault = true}) => EngineSettings(
  namespaces: {
    PrivacyPage.logNamespace: SettingsNamespaceView(
      ns: PrivacyPage.logNamespace,
      schema: schemaDefault
          ? _officialSchema
          : SchemaNode.fromJson({
              'type': 'object',
              'dict': {
                'enabled': {
                  'type': 'boolean',
                  'meta': {'default': false},
                },
              },
            }),
      value: {'enabled': ?enabled},
      revision: 0,
    ),
  },
);

void main() {
  testWidgets('only the sharing controls appear when the host serves no official session log setting', (tester) async {
    await tester.pumpWidget(
      _app(
        settings: EngineSettings(
          namespaces: {
            'another-plugin': SettingsNamespaceView(
              ns: 'another-plugin',
              schema: _officialSchema,
              value: const {},
              revision: 0,
            ),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(_titleZh), findsNothing);
    expect(find.text(_hintZh), findsNothing);
    expect(find.text(_footerZh), findsNothing);
    expect(find.textContaining('匿名使用统计'), findsNothing);
    expect(find.textContaining('改进 DSH Go'), findsNothing);
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('official enabled setting renders verbatim and switches through its own namespace', (tester) async {
    final editor = _Editor();
    await tester.pumpWidget(_app(settings: _served(enabled: true), editor: editor));
    await tester.pumpAndSettle();
    expect(find.text(_titleZh), findsOneWidget);
    expect(find.text(_hintZh), findsOneWidget);
    expect(find.text(_footerZh), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.text(_titleZh));
    await tester.pumpAndSettle();
    expect(editor.sets, hasLength(1));
    expect(editor.sets.single.$1, const FieldRef('session-log-deepseek', ['enabled']));
    expect(editor.sets.single.$2, isFalse);
  });

  testWidgets('schema default and explicit false both display off and write true back', (tester) async {
    for (final settings in [_served(schemaDefault: false), _served(enabled: false)]) {
      final editor = _Editor();
      await tester.pumpWidget(_app(settings: settings, editor: editor));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tester.tap(find.text(_titleZh));
      await tester.pumpAndSettle();
      expect(editor.sets.single.$1, const FieldRef('session-log-deepseek', ['enabled']));
      expect(editor.sets.single.$2, isTrue);
    }
  });
}
