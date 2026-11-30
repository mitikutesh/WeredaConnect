import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/help/data/help_markdown.dart';
import 'package:wereda_connect/features/help/presentation/widgets/help_markdown_view.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';

/// The bundled chapters themselves, drawn with the app's renderer on a small
/// phone: no layout overflow, no exception, a title, and every link between
/// chapters points at a chapter that is bundled.
void main() {
  final chapters = Directory('assets/help/en')
      .listSync()
      .whereType<File>()
      .where(
        (file) => helpChapterFileName.hasMatch(file.uri.pathSegments.last),
      )
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final ids = {
    for (final file in chapters)
      file.uri.pathSegments.last.replaceFirst(RegExp(r'\.md$'), ''),
  };

  test('the app bundles the eight chapters of the user manual', () {
    expect(ids, hasLength(8));
  });

  for (final file in chapters) {
    final name = file.uri.pathSegments.last;
    final source = file.readAsStringSync();

    test('$name has a title and links only to bundled chapters', () {
      expect(helpChapterTitle(source), isNotNull);
      final links = RegExp(r'\]\(([^)]+)\)').allMatches(source);
      for (final link in links) {
        final id = helpChapterIdFromHref(link.group(1));
        expect(id, isNotNull, reason: '$name links to ${link.group(1)}');
        expect(ids, contains(id), reason: '$name links to ${link.group(1)}');
      }
    });

    for (final textScale in [1.0, 2.0]) {
      testWidgets('$name draws on a 320 px phone at text scale $textScale', (
        tester,
      ) async {
        // Tall enough that the lazy list builds every block of the chapter.
        tester.view.physicalSize = const Size(320, 200000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(role: UserRole.farmer),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: Scaffold(
              body: HelpMarkdownView(
                blocks: parseHelpMarkdown(source),
                chapterIds: ids,
                onOpenChapter: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(HelpMarkdownBlock), findsWidgets);
      });
    }
  }
}
