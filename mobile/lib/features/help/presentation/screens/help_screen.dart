import 'package:flutter/material.dart';

import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/help/data/help_library.dart';
import 'package:wereda_connect/features/help/presentation/screens/help_chapter_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';
import 'package:wereda_connect/shared/widgets/fieldway_lists.dart';
import 'package:wereda_connect/shared/widgets/fw_detail_header.dart';

/// Profile > Help: the chapters of the user manual bundled with the app,
/// the signed-in person's own guide first. Everything is in the app
/// package, so it reads the same offline, on the phone and on the web.
///
/// The same screen for every role; [role] only decides which guide leads.
class HelpScreen extends StatefulWidget {
  /// The signed-in person's role, null when unknown.
  final UserRole? role;

  /// Where the chapters come from; the app's bundle when null. Tests pass
  /// their own.
  final HelpLibrary? library;

  const HelpScreen({this.role, this.library, super.key});

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  late final HelpLibrary _library = widget.library ?? HelpLibrary();
  late final Future<List<HelpChapter>> _chapters = _library.loadChapters(
    role: widget.role,
  );

  void _open(HelpChapter chapter, List<HelpChapter> chapters) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => HelpChapterScreen(
          chapter: chapter,
          chapters: chapters,
          library: _library,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: SafeArea(
        child: FwContentWidth(
          child: FutureBuilder<List<HelpChapter>>(
            future: _chapters,
            builder: (context, snapshot) {
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                children: [
                  FwStackedHeader(
                    showBack: Navigator.of(context).canPop(),
                    eyebrow: l10n.profile,
                    title: l10n.help,
                    subtitle: l10n.helpIntro,
                  ),
                  const SizedBox(height: 16),
                  ..._body(context, l10n, snapshot),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    AppLocalizations l10n,
    AsyncSnapshot<List<HelpChapter>> snapshot,
  ) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const [
        Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    // A bundle that cannot be listed reads the same as one with no
    // chapters: there is nothing to show, and updating the app is the fix.
    final chapters = snapshot.data ?? const <HelpChapter>[];
    if (chapters.isEmpty) {
      return [
        FwInfoNote(
          key: const Key('help_empty'),
          icon: Icons.menu_book_outlined,
          text: l10n.helpEmpty,
        ),
      ];
    }

    final ownGuide = HelpLibrary.isRoleGuide(chapters.first, widget.role)
        ? chapters.first
        : null;
    final others = ownGuide == null ? chapters : chapters.sublist(1);
    final english = Localizations.localeOf(context).languageCode == 'en';
    return [
      if (!english) ...[
        FwInfoNote(
          key: const Key('help_english_only'),
          icon: Icons.translate,
          text: l10n.helpEnglishOnly,
        ),
        const SizedBox(height: 16),
      ],
      if (ownGuide != null) ...[
        FwSectionLabel(l10n.helpYourGuide),
        const SizedBox(height: 8),
        _ChapterGroup(
          chapters: [ownGuide],
          onOpen: (chapter) => _open(chapter, chapters),
        ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 20),
          FwSectionLabel(l10n.helpMoreChapters),
          const SizedBox(height: 8),
        ],
      ],
      if (others.isNotEmpty)
        _ChapterGroup(
          chapters: others,
          onOpen: (chapter) => _open(chapter, chapters),
        ),
    ];
  }
}

/// A card of chapter rows, as the Profile menu's groups.
class _ChapterGroup extends StatelessWidget {
  final List<HelpChapter> chapters;
  final ValueChanged<HelpChapter> onOpen;

  const _ChapterGroup({required this.chapters, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return FwCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < chapters.length; i++) ...[
            if (i > 0) const Divider(indent: 16, endIndent: 16),
            _ChapterRow(
              key: Key('help_chapter_${chapters[i].id}'),
              chapter: chapters[i],
              onTap: () => onOpen(chapters[i]),
            ),
          ],
        ],
      ),
    );
  }
}

/// A chapter row: the book icon on the role's tint, the title, a chevron.
/// At least 62 tall, as the Profile menu rows.
class _ChapterRow extends StatelessWidget {
  final HelpChapter chapter;
  final VoidCallback onTap;

  const _ChapterRow({required this.chapter, required this.onTap, super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: context.roleColors.tint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.menu_book_outlined,
                  size: 18,
                  color: context.roleColors.primary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  chapter.title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.15,
                    height: 1.3,
                    color: AppTheme.ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right,
                size: 20,
                color: AppTheme.slate,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
