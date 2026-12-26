// Messages delivered by another ordinary agent (remote harness / ACP).
// The Fish shell has no Hive rooms or collaborative state: this is only a
// small, read-only transcript bubble and the collapsible tool talk row.

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../common/expand_reveal.dart';
import '../../common/text_shimmer.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../agent/agent_mark.dart';
import '../chat_rows.dart';
import '../empty_actions.dart' show quietCardRim;
import '../render/markdown_body.dart';
import '../tool_view.dart';
import 'stream_row.dart';

/// What people call the agent at [address].
String peerName(String address) {
  return switch (peerBackendOf(address)) {
    AgentMark.dshId || 'acp:dsh' => 'DSH',
    'claude' => 'Claude',
    'codex' => 'Codex',
    'acp:agy' => 'Antigravity',
    'acp:gemini' => 'Gemini',
    'acp:qwen' => 'Qwen',
    'acp:opencode' => 'OpenCode',
    'acp:pi' => 'Pi',
    final other => other.startsWith('acp:') ? other.substring(4) : other,
  };
}

/// The mark of the agent at [address], for a tool row or peer bubble.
Widget peerMark(String address, {required double size}) {
  final id = peerBackendOf(address);
  if (id.isEmpty) return AgentMark.icon(AppIcons.bot, size: size, quiet: true);
  return AgentMark(id: id, label: peerName(address), size: size, quiet: true);
}

/// What this agent asked as [ask] (`a7`), from its own `send` call in [items].
String? askedIn(List<ChatItem> items, String ask) {
  for (final item in items.reversed) {
    if (item is! ToolChatItem || item.name != 'peers_send' || !item.resultText.startsWith('$ask is with ')) continue;
    return ToolView.of(item).arg('message');
  }
  return null;
}

String _nameFor(String address, String label) {
  final canonical = peerName(address);
  if (label.isEmpty) return canonical;
  return switch (peerBackendOf(address)) {
    AgentMark.dshId || 'acp:dsh' || 'claude' || 'codex' || 'acp:agy' => canonical,
    _ => label,
  };
}

Color _bubbleFill(ThemeData theme, {bool own = false}) =>
    Colors.white.withValues(alpha: theme.brightness == Brightness.dark ? (own ? 0.035 : 0.08) : (own ? 0.34 : 0.78));

ShapeBorder _bubbleShape(ThemeData theme) => RoundedSuperellipseBorder(
  borderRadius: const BorderRadius.only(
    topLeft: Radius.circular(AppShape.xs),
    topRight: Radius.circular(AppShape.lg),
    bottomLeft: Radius.circular(AppShape.lg),
    bottomRight: Radius.circular(AppShape.lg),
  ),
  side: BorderSide(color: quietCardRim(theme), width: 0.5),
);

/// The agent messages carried by one conversation item.
class PeerMessages extends ConsumerWidget {
  const PeerMessages({super.key, required this.delivery, required this.items, this.attachments, this.hive});

  final PeerDelivery delivery;
  final List<ChatItem> items;
  final Widget? attachments;

  /// Kept only for source compatibility with older callers; Hive is removed.
  final Object? hive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = delivery.entries;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, entry) in entries.indexed) ...[
          if (index > 0)
            SizedBox(height: entries[index - 1].address == entry.address && entries[index - 1].roomId == entry.roomId ? 6 : 14),
          _PeerBubble(
            entry: entry,
            items: items,
            goesOn: index > 0 && entries[index - 1].address == entry.address && entries[index - 1].roomId == entry.roomId,
            attachments: index == entries.length - 1 ? attachments : null,
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

class _PeerBubble extends StatefulWidget {
  const _PeerBubble({required this.entry, required this.items, this.speaker, this.goesOn = false, this.attachments});

  final PeerEntry entry;
  final List<ChatItem> items;
  final String? speaker;
  final bool goesOn;
  final Widget? attachments;

  @override
  State<_PeerBubble> createState() => _PeerBubbleState();
}

class _PeerBubbleState extends State<_PeerBubble> {
  late final String? _question = switch (widget.entry) {
    PeerEntry(:final quote?) when quote.isNotEmpty => quote,
    PeerEntry(kind: PeerEntryKind.answer || PeerEntryKind.noAnswer, :final ask?) => askedIn(widget.items, ask),
    _ => null,
  };
  late final bool _long = widget.entry.text.length > 420 || '\n'.allMatches(widget.entry.text).length > 10;
  bool _open = false;

  String _role(L10n l10n) => switch (widget.entry.kind) {
    PeerEntryKind.ask => l10n.peersAsks,
    PeerEntryKind.answer => l10n.peersAnswers,
    PeerEntryKind.note => l10n.peersNotes,
    _ => l10n.peersSilent,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final entry = widget.entry;
    final address = widget.speaker ?? entry.address;
    final name = _nameFor(address, widget.speaker != null ? '' : entry.label);
    final quiet = entry.kind == PeerEntryKind.noAnswer || entry.emptyReply;
    final muted = theme.textTheme.labelMedium?.copyWith(color: colors.textTertiary);
    final role = switch (entry.kind) {
      PeerEntryKind.ask || PeerEntryKind.answer || PeerEntryKind.note || PeerEntryKind.noAnswer => _role(l10n),
      _ => '',
    };
    return Semantics(
      container: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          widget.goesOn ? const SizedBox(width: 28) : Opacity(opacity: quiet ? 0.55 : 1, child: peerMark(address, size: 28)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: widget.goesOn && role.isEmpty ? 4 : 28,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text.rich(
                      TextSpan(children: [
                        if (!widget.goesOn)
                          TextSpan(text: name, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
                        if (role.isNotEmpty) TextSpan(text: widget.goesOn ? role : '  $role', style: muted),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (quiet) ...[
                  if (_question case final question?) Padding(padding: const EdgeInsets.only(bottom: 4), child: _Quote(text: question)),
                  if (entry.emptyReply)
                    Text(l10n.hiveMsgEmptyReply, style: muted)
                  else if (entry.text.isNotEmpty)
                    Text(entry.text, style: muted),
                ] else
                  Padding(padding: const EdgeInsets.only(top: 2, right: 16), child: _bubble(theme, l10n, colors, name)),
                if (widget.attachments case final att?) Padding(padding: const EdgeInsets.only(top: 8, right: 16), child: att),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(ThemeData theme, L10n l10n, DshColors colors, String name) {
    final entry = widget.entry;
    final folded = _long && !_open;
    return Material(
      color: _bubbleFill(theme, own: widget.speaker != null),
      shape: _bubbleShape(theme),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _long ? () => setState(() => _open = !_open) : null,
        child: AnimatedSize(
          duration: AppMotion.of(context, AppMotion.standard),
          curve: AppMotion.std,
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_question case final question?) Padding(padding: const EdgeInsets.only(bottom: 8), child: _Quote(text: question)),
                if (entry.taskTitle case final title? when title.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(bottom: entry.text.isNotEmpty ? 5 : 0),
                    child: Text(title, style: AppType.chatBody(context).copyWith(fontWeight: FontWeight.w500)),
                  ),
                if (entry.text.isNotEmpty)
                  if (folded) ...[
                    Text(entry.headline, maxLines: 4, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
                    const SizedBox(height: 4),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(l10n.peersWhole(entry.fullLength ?? entry.text.length), style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary)),
                      const SizedBox(width: 4),
                      const StreamChevron(open: false),
                    ]),
                  ] else
                    MarkdownBody(text: entry.text, selectable: false),
                if (entry.files.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: entry.text.isNotEmpty ? 8 : 0),
                    child: Wrap(spacing: 10, runSpacing: 4, children: [
                      for (final file in entry.files)
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(file.isImage ? AppIcons.image : AppIcons.file, size: 14, color: colors.textTertiary),
                          const SizedBox(width: 4),
                          Flexible(child: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
                        ]),
                    ]),
                  ),
                if (entry.fullLength case final length? when !folded && length > entry.text.length)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(l10n.peersCut(length - entry.text.length, name), style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Quote extends StatelessWidget {
  const _Quote({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(border: Border(left: BorderSide(color: quietCardRim(theme), width: 2))),
      child: Text(text, style: theme.textTheme.bodySmall, maxLines: 4, overflow: TextOverflow.ellipsis),
    );
  }
}

/// One collapsible run of peer tool calls and what the agents said to each other.
class PeerTalk extends ConsumerStatefulWidget {
  const PeerTalk({super.key, required this.row, required this.self, this.hive});

  final PeerTalkRow row;
  final String self;

  /// Kept only for source compatibility with older callers; Hive is removed.
  final Object? hive;

  @override
  ConsumerState<PeerTalk> createState() => _PeerTalkState();
}

class _PeerTalkState extends ConsumerState<PeerTalk> {
  bool? _chosen;
  String _speaker(PeerLine line) => line.mine ? '' : line.message.address;

  Widget _bubble(PeerLine line, {bool goesOn = false}) => _PeerBubble(
    entry: PeerEntry.fromPeerMessage(line.message),
    items: const [],
    speaker: line.mine ? widget.self : null,
    goesOn: goesOn,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final row = widget.row;
    final before = row.earlier.isEmpty ? const <PeerLine>[] : peerTalkOf(row.earlier);
    final lines = peerTalkOf(row.tools, before: before);
    String nameFor(String address, [String label = '']) => _nameFor(address, label);
    final others = {
      for (final line in lines)
        if (line.message.address.isNotEmpty) peerBackendOf(line.message.address): nameFor(line.message.address, line.message.label),
    };
    final waiting = row.tools.last.name == 'peers_wait' && ToolView.of(row.tools.last).isActive;
    final awaited = waiting ? peersAwaited([...before, ...lines]) : const <String>{};
    if (others.isEmpty) others.addAll({for (final address in awaited) peerBackendOf(address): nameFor(address)});
    String together(Iterable<String> names) => names.toSet().join(l10n.botsNameSeparator);
    final open = _chosen ?? row.live;
    final last = switch (lines.lastOrNull) {
      final line? => l10n.peersSays(
        nameFor(line.mine ? widget.self : line.message.address, line.mine ? '' : line.message.label),
        PeerEntry.fromPeerMessage(line.message).headline,
      ),
      null => '',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: StreamRowFrame(
            onTap: () => setState(() => _chosen = !open),
            child: Row(
              children: [
                _Marks(ids: [widget.self, ...others.keys]),
                const SizedBox(width: StreamRow.gap),
                TextShimmer(
                  awaited.isNotEmpty
                      ? l10n.peersWaiting(together(awaited.map(nameFor)))
                      : others.isNotEmpty
                      ? l10n.peersTalk(together(others.values))
                      : l10n.peersToolWait,
                  style: StreamRow.label(context),
                  active: row.live,
                  exclusive: true,
                ),
                if (last.isNotEmpty && !open) ...[
                  const StreamDot(),
                  Expanded(child: Text(last, maxLines: 1, overflow: TextOverflow.ellipsis, style: StreamRow.detail(context))),
                ] else
                  const Spacer(),
                const SizedBox(width: 8),
                StreamChevron(open: open),
              ],
            ),
          ),
        ),
        ExpandReveal(
          open: open,
          child: Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, line) in lines.indexed)
                  if (index > 0 && _speaker(lines[index - 1]) == _speaker(line)) ...[
                    const SizedBox(height: 6),
                    _bubble(line, goesOn: true),
                  ] else ...[
                    if (index > 0) const SizedBox(height: 12),
                    _bubble(line),
                  ],
                for (final (index, address) in awaited.indexed) ...[
                  if (index > 0 || lines.isNotEmpty) const SizedBox(height: 12),
                  _Typing(address: address),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Typing extends StatefulWidget {
  const _Typing({required this.address});
  final String address;
  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AppMotion.reduced(context) ? _beat.stop() : _beat.repeat();
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: context.l10n.peersWaiting(peerName(widget.address)),
      excludeSemantics: true,
      child: Row(children: [
        peerMark(widget.address, size: 28),
        const SizedBox(width: 10),
        DecoratedBox(
          decoration: ShapeDecoration(color: _bubbleFill(theme), shape: _bubbleShape(theme)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: RepaintBoundary(child: CustomPaint(size: const Size(28, 8), painter: _DotsPainter(_beat, DshColors.of(context).textTertiary))),
          ),
        ),
      ]),
    );
  }
}

class _DotsPainter extends CustomPainter {
  _DotsPainter(this.beat, this.color) : super(repaint: beat);
  final Animation<double> beat;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var i = 0; i < 3; i++) {
      final at = (beat.value - i * 0.16) % 1;
      final lift = at < 0.4 ? Curves.easeInOut.transform(1 - (at / 0.2 - 1).abs()) : 0.0;
      paint.color = color.withValues(alpha: 0.45 + 0.55 * lift);
      canvas.drawCircle(Offset(3 + i * 11, size.height - 3 - 2.5 * lift), 3, paint);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.color != color;
}

class _Marks extends StatelessWidget {
  const _Marks({required this.ids});
  static const _step = 19.0;
  final List<String> ids;

  @override
  Widget build(BuildContext context) {
    final shown = ids.where((id) => id.isNotEmpty).take(3).toList();
    if (shown.isEmpty) return const SizedBox(width: StreamRow.lead, height: StreamRow.lead);
    final page = Theme.of(context).colorScheme.surface;
    return SizedBox(
      width: StreamRow.lead + _step * (shown.length - 1),
      height: StreamRow.lead,
      child: Stack(children: [
        for (final (index, id) in shown.indexed)
          Positioned(
            left: _step * index,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: page,
                borderRadius: BorderRadius.circular(StreamRow.lead * 0.3 + 1),
                border: Border.all(color: page, width: 1),
              ),
              child: peerMark(id, size: StreamRow.lead - 2),
            ),
          ),
      ]),
    );
  }
}
