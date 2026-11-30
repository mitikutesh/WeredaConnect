import 'package:flutter/material.dart';
import 'package:markdown/markdown.dart' as md;

import 'package:wereda_connect/features/help/data/help_library.dart';
import 'package:wereda_connect/features/help/data/help_markdown.dart';
import 'package:wereda_connect/features/help/presentation/widgets/help_markdown_view.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';
import 'package:wereda_connect/shared/widgets/fieldway_lists.dart';
import 'package:wereda_connect/shared/widgets/fw_detail_header.dart';

/// One chapter of the bundled user manual (Profile > Help > a chapter).
/// A link to another chapter opens that chapter on top of this one, so
/// Back returns to where the reader was.
class HelpChapterScreen extends StatefulWidget {
  final HelpChapter chapter;

  /// Every bundled chapter: the ones a link in this chapter may open.
  final List<HelpChapter> chapters;

  final HelpLibrary library;

  const HelpChapterScreen({
    required this.chapter,
    required this.chapters,
    required this.library,
    super.key,
  });

  @override
  State<HelpChapterScreen> createState() => _HelpChapterScreenState();
}

class _HelpChapterScreenState extends State<HelpChapterScreen> {
  late final Future<List<md.Node>> _blocks = _load();

  /// The chapters a link here may open: all but this one (a link to the
  /// chapter being read has nowhere to go, anchors are not followed).
  late final Set<String> _linkable = {
    for (final chapter in widget.chapters)
      if (chapter.id != widget.chapter.id) chapter.id,
  };

  Future<List<md.Node>> _load() async {
    final text = await widget.library.loadText(widget.chapter.assetPath);
    final blocks = parseHelpMarkdown(text);
    // The title is the page header already.
    final first = blocks.isEmpty ? null : blocks.first;
    if (first is md.Element && first.tag == 'h1') return blocks.sublist(1);
    return blocks;
  }

  void _openChapter(String id) {
    final index = widget.chapters.indexWhere((c) => c.id == id);
    if (index < 0) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => HelpChapterScreen(
          chapter: widget.chapters[index],
          chapters: widget.chapters,
          library: widget.library,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final header = Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: FwStackedHeader(
        showBack: Navigator.of(context).canPop(),
        eyebrow: l10n.help,
        title: widget.chapter.title,
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: FwContentWidth(
          child: FutureBuilder<List<md.Node>>(
            future: _blocks,
            builder: (context, snapshot) {
              final blocks = snapshot.data;
              if (blocks != null) {
                return HelpMarkdownView(
                  key: const Key('help_chapter_body'),
                  header: header,
                  blocks: blocks,
                  chapterIds: _linkable,
                  onOpenChapter: _openChapter,
                );
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                children: [
                  header,
                  if (snapshot.hasError)
                    FwInfoNote(
                      key: const Key('help_chapter_unavailable'),
                      icon: Icons.error_outline,
                      text: l10n.helpChapterUnavailable,
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
