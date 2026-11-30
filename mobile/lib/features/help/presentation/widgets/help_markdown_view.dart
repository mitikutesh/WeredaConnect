import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:markdown/markdown.dart' as md;

import 'package:wereda_connect/features/help/data/help_markdown.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';

/// Draws a chapter of the user manual with the app's own widgets: headings,
/// paragraphs, bullet and numbered lists (nested), bold and italic, small
/// tables and links to other chapters. Anything else falls back to plain
/// text, so an unexpected piece of Markdown is still readable.
///
/// The top-level blocks sit in a lazy list: a long chapter builds only what
/// is on screen. Text sizes follow the phone's text scaling.
class HelpMarkdownView extends StatelessWidget {
  /// The chapter's top-level blocks ([parseHelpMarkdown]).
  final List<md.Node> blocks;

  /// Scrolls with the chapter, above its first block (the page header).
  final Widget? header;

  /// The chapters a link may open. A link to any other chapter, and every
  /// link when this is null, is drawn as plain text.
  final Set<String>? chapterIds;

  /// Called with the chapter id of a tapped chapter link.
  final ValueChanged<String>? onOpenChapter;

  final EdgeInsetsGeometry padding;

  const HelpMarkdownView({
    required this.blocks,
    this.header,
    this.chapterIds,
    this.onOpenChapter,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 32),
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final header = this.header;
    final lead = header == null ? 0 : 1;
    return ListView.builder(
      padding: padding,
      itemCount: blocks.length + lead,
      itemBuilder: (context, index) {
        if (index < lead) return header;
        final node = blocks[index - lead];
        return Padding(
          padding: EdgeInsets.only(top: _gapAbove(node, first: index == lead)),
          child: HelpMarkdownBlock(
            node: node,
            chapterIds: chapterIds,
            onOpenChapter: onOpenChapter,
          ),
        );
      },
    );
  }

  static double _gapAbove(md.Node node, {required bool first}) {
    if (first) return 0;
    if (node is md.Element) {
      switch (node.tag) {
        case 'h1' || 'h2':
          return 26;
        case 'h3' || 'h4' || 'h5' || 'h6':
          return 20;
      }
    }
    return 12;
  }
}

/// The tags that stand on their own line. Everything else inside a list
/// item or a quote is text that flows together.
const Set<String> _blockTags = {
  'p',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'ul',
  'ol',
  'table',
  'blockquote',
  'pre',
  'hr',
};

bool _isBlock(md.Node node) =>
    node is md.Element && _blockTags.contains(node.tag);

abstract final class _HelpStyle {
  static const TextStyle body = TextStyle(
    fontSize: 15,
    height: 1.5,
    fontWeight: FontWeight.w500,
    color: AppTheme.ink,
  );
  static const TextStyle h1 = TextStyle(
    fontSize: 26,
    height: 1.15,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.8,
    color: AppTheme.ink,
  );
  static const TextStyle h2 = TextStyle(
    fontSize: 21,
    height: 1.2,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.5,
    color: AppTheme.ink,
  );
  static const TextStyle h3 = TextStyle(
    fontSize: 17,
    height: 1.25,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.3,
    color: AppTheme.ink,
  );
  static const TextStyle tableHead = TextStyle(
    fontSize: 13,
    height: 1.35,
    fontWeight: FontWeight.w800,
    color: AppTheme.ink,
  );
  static const TextStyle tableCell = TextStyle(
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w500,
    color: AppTheme.ink,
  );
}

/// One block of a chapter (a heading, a paragraph, a list, a table).
class HelpMarkdownBlock extends StatelessWidget {
  final md.Node node;
  final Set<String>? chapterIds;
  final ValueChanged<String>? onOpenChapter;

  /// How many lists this block is inside (0 at the top of the chapter).
  final int depth;

  const HelpMarkdownBlock({
    required this.node,
    this.chapterIds,
    this.onOpenChapter,
    this.depth = 0,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final node = this.node;
    if (node is! md.Element) {
      // Raw HTML or a stray text node: shown as written.
      return _text([node], _HelpStyle.body);
    }
    switch (node.tag) {
      case 'h1':
        return _heading(node, _HelpStyle.h1);
      case 'h2':
        return _heading(node, _HelpStyle.h2);
      case 'h3' || 'h4' || 'h5' || 'h6':
        return _heading(node, _HelpStyle.h3);
      case 'p':
        return _text(node.children ?? const [], _HelpStyle.body);
      case 'ul' || 'ol':
        return _list(context, node);
      case 'table':
        return _HelpTable(
          table: node,
          chapterIds: chapterIds,
          onOpenChapter: onOpenChapter,
        );
      case 'blockquote':
        return _quote(node);
      case 'hr':
        return const Divider(height: 1, color: AppTheme.line);
      default:
        // A code block or anything the manual does not use: its text.
        return _plain(node.textContent.trimRight());
    }
  }

  Widget _text(List<md.Node> inlines, TextStyle style) {
    return _HelpRichText(
      nodes: inlines,
      style: style,
      chapterIds: chapterIds,
      onOpenChapter: onOpenChapter,
    );
  }

  Widget _plain(String text) => Text(text, style: _HelpStyle.body);

  Widget _heading(md.Element node, TextStyle style) {
    return Semantics(
      header: true,
      child: _text(node.children ?? const [], style),
    );
  }

  /// The blocks inside a list item or a quote. Text that sits directly in
  /// the item (a tight list) is gathered into paragraphs; lists, tables and
  /// paragraphs inside it are drawn as their own blocks.
  List<Widget> _flow(List<md.Node> children, {required int depth}) {
    final widgets = <Widget>[];
    var run = <md.Node>[];
    void flush() {
      final visible = run.any((n) => n.textContent.trim().isNotEmpty);
      if (visible) widgets.add(_text(run, _HelpStyle.body));
      run = <md.Node>[];
    }

    for (final child in children) {
      if (_isBlock(child)) {
        flush();
        widgets.add(
          HelpMarkdownBlock(
            node: child,
            chapterIds: chapterIds,
            onOpenChapter: onOpenChapter,
            depth: depth,
          ),
        );
      } else {
        run.add(child);
      }
    }
    flush();
    return [
      for (var i = 0; i < widgets.length; i++)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
          child: widgets[i],
        ),
    ];
  }

  Widget _list(BuildContext context, md.Element list) {
    final ordered = list.tag == 'ol';
    final start = int.tryParse(list.attributes['start'] ?? '') ?? 1;
    final items = [
      for (final child in list.children ?? const <md.Node>[])
        if (child is md.Element && child.tag == 'li') child,
    ];
    final scaler = MediaQuery.textScalerOf(context);
    // One line of body text: the bullet is centred on the first line.
    final lineHeight =
        scaler.scale(_HelpStyle.body.fontSize!) * _HelpStyle.body.height!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (ordered)
                  ConstrainedBox(
                    constraints: BoxConstraints(minWidth: scaler.scale(22)),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ExcludeSemantics(
                        child: Text(
                          '${start + i}.',
                          style: _HelpStyle.body.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  SizedBox(
                    width: 20,
                    height: lineHeight,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _Bullet(hollow: depth > 0),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _flow(
                      items[i].children ?? const [],
                      depth: depth + 1,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _quote(md.Element quote) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: AppTheme.paper,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _flow(quote.children ?? const [], depth: depth),
      ),
    );
  }
}

/// A list bullet, drawn (no glyph to go missing in a font): filled at the
/// top level, a ring inside another list.
class _Bullet extends StatelessWidget {
  final bool hollow;

  const _Bullet({required this.hollow});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      height: 6,
      margin: const EdgeInsets.only(left: 4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: hollow ? null : AppTheme.ink,
        border: hollow ? Border.all(color: AppTheme.ink, width: 1.2) : null,
      ),
    );
  }
}

/// A run of text with bold, italic and links. A link to a chapter the app
/// has is in the role colour and opens it; any other link is plain text
/// (the app never leaves for a web address from Help).
class _HelpRichText extends StatefulWidget {
  final List<md.Node> nodes;
  final TextStyle style;
  final Set<String>? chapterIds;
  final ValueChanged<String>? onOpenChapter;

  const _HelpRichText({
    required this.nodes,
    required this.style,
    required this.chapterIds,
    required this.onOpenChapter,
  });

  @override
  State<_HelpRichText> createState() => _HelpRichTextState();
}

class _HelpRichTextState extends State<_HelpRichText> {
  final List<TapGestureRecognizer> _recognizers = [];
  List<InlineSpan> _spans = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _buildSpans();
  }

  @override
  void didUpdateWidget(_HelpRichText oldWidget) {
    super.didUpdateWidget(oldWidget);
    _buildSpans();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  void _buildSpans() {
    _disposeRecognizers();
    final linkColor = context.roleColors.primary;
    _spans = [for (final node in widget.nodes) _span(node, linkColor)];
  }

  /// The span of [node]. [recognizer] is the tap of the link the node is
  /// inside, if any: it goes on every piece of text, since a tap lands on
  /// the innermost span and spans do not inherit one.
  InlineSpan _span(
    md.Node node,
    Color linkColor, {
    TapGestureRecognizer? recognizer,
  }) {
    if (node is! md.Element) {
      // A line break inside a paragraph's source is only a space; a real
      // break is a `br` element.
      return TextSpan(
        text: node.textContent.replaceAll('\n', ' '),
        recognizer: recognizer,
      );
    }
    List<InlineSpan> children({TapGestureRecognizer? tap}) => [
          for (final child in node.children ?? const <md.Node>[])
            _span(child, linkColor, recognizer: tap ?? recognizer),
        ];
    switch (node.tag) {
      case 'strong':
        return TextSpan(
          style: const TextStyle(fontWeight: FontWeight.w800),
          children: children(),
        );
      case 'em':
        return TextSpan(
          style: const TextStyle(fontStyle: FontStyle.italic),
          children: children(),
        );
      case 'br':
        return TextSpan(text: '\n', recognizer: recognizer);
      case 'img':
        return TextSpan(
          text: node.attributes['alt'] ?? '',
          recognizer: recognizer,
        );
      case 'a':
        return _link(node, linkColor, children);
      default:
        // Inline code, strikethrough and the rest: the text as written.
        return TextSpan(children: children());
    }
  }

  InlineSpan _link(
    md.Element node,
    Color color,
    List<InlineSpan> Function({TapGestureRecognizer? tap}) children,
  ) {
    final href = node.attributes['href'];
    final chapterId = helpChapterIdFromHref(href);
    final open = widget.onOpenChapter;
    final known = widget.chapterIds;
    if (chapterId != null &&
        open != null &&
        known != null &&
        known.contains(chapterId)) {
      final recognizer = TapGestureRecognizer()..onTap = () => open(chapterId);
      _recognizers.add(recognizer);
      return TextSpan(
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          decoration: TextDecoration.underline,
          decorationColor: color,
        ),
        children: children(tap: recognizer),
      );
    }
    // Not a chapter of this app: plain text. A web address the words do
    // not already show is written out, so the reader can still type it.
    final address = _readableAddress(href);
    final shown = node.textContent;
    return TextSpan(
      children: [
        ...children(),
        if (address != null && !shown.contains(address))
          TextSpan(text: ' ($address)'),
      ],
    );
  }

  static String? _readableAddress(String? href) {
    if (href == null) return null;
    final value = href.trim();
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }
    for (final scheme in const ['mailto:', 'tel:']) {
      if (value.startsWith(scheme)) return value.substring(scheme.length);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(TextSpan(style: widget.style, children: _spans));
  }
}

/// A small table. The columns share the page's width; when the page is too
/// narrow for them (a small phone, large text, many columns) the table
/// keeps a readable column width and scrolls sideways.
class _HelpTable extends StatelessWidget {
  final md.Element table;
  final Set<String>? chapterIds;
  final ValueChanged<String>? onOpenChapter;

  const _HelpTable({
    required this.table,
    required this.chapterIds,
    required this.onOpenChapter,
  });

  /// The narrowest a column gets before the table scrolls sideways.
  static const double _minColumnWidth = 92;

  static List<md.Element> _elements(md.Element parent, Set<String> tags) => [
        for (final child in parent.children ?? const <md.Node>[])
          if (child is md.Element && tags.contains(child.tag)) child,
      ];

  @override
  Widget build(BuildContext context) {
    final rows = <({List<md.Element> cells, bool head})>[];
    for (final section in _elements(table, const {'thead', 'tbody'})) {
      for (final row in _elements(section, const {'tr'})) {
        final cells = _elements(row, const {'th', 'td'});
        rows.add((cells: cells, head: section.tag == 'thead'));
      }
    }
    final columns = rows.fold<int>(0, (n, r) => math.max(n, r.cells.length));
    if (columns == 0) return const SizedBox.shrink();

    final grid = Table(
      border: const TableBorder(
        horizontalInside: BorderSide(color: AppTheme.line),
      ),
      children: [
        for (final row in rows)
          TableRow(
            decoration:
                row.head ? const BoxDecoration(color: AppTheme.paper) : null,
            children: [
              for (var i = 0; i < columns; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  child: i < row.cells.length
                      ? _HelpRichText(
                          nodes: row.cells[i].children ?? const [],
                          style: row.head
                              ? _HelpStyle.tableHead
                              : _HelpStyle.tableCell,
                          chapterIds: chapterIds,
                          onOpenChapter: onOpenChapter,
                        )
                      : const SizedBox.shrink(),
                ),
            ],
          ),
      ],
    );
    final framed = Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: grid,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final needed =
            columns * MediaQuery.textScalerOf(context).scale(_minColumnWidth);
        if (!constraints.hasBoundedWidth || needed <= constraints.maxWidth) {
          return framed;
        }
        return SingleChildScrollView(
          key: const Key('help_table_scroll'),
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: needed, child: framed),
        );
      },
    );
  }
}
