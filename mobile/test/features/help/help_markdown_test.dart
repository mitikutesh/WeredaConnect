import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;

import 'package:wereda_connect/features/help/data/help_markdown.dart';

void main() {
  group('helpChapterIdFromHref', () {
    test('reads a chapter link, with or without ./ and an anchor', () {
      expect(
        helpChapterIdFromHref('./05-payments-and-money.md'),
        '05-payments-and-money',
      );
      expect(
        helpChapterIdFromHref('05-payments-and-money.md'),
        '05-payments-and-money',
      );
      expect(
        helpChapterIdFromHref('./05-payments-and-money.md#escrow'),
        '05-payments-and-money',
      );
    });

    test('is null for anything that is not a chapter', () {
      for (final href in [
        null,
        '',
        'https://example.org/05-payments-and-money.md',
        'mailto:help@example.org',
        '#section',
        './index.md',
        './coming-later.md',
        '../admin/01-overview.md',
        './05-payments-and-money.html',
      ]) {
        expect(helpChapterIdFromHref(href), isNull, reason: '$href');
      }
    });
  });

  group('helpChapterTitle', () {
    test('is the first # heading, without Markdown marks', () {
      expect(
        helpChapterTitle('Intro line\n\n# The **farmer** guide\n\n# Later'),
        'The farmer guide',
      );
    });

    test('skips front matter and ignores ## headings', () {
      expect(
        helpChapterTitle('---\ntitle: Site title\n---\n## Sub\n# Real\n'),
        'Real',
      );
    });

    test('is null without a # heading', () {
      expect(helpChapterTitle('Just text\n\n## Sub\n'), isNull);
    });
  });

  test('helpTitleFromId names a chapter from its file', () {
    expect(helpTitleFromId('02-farmer-guide'), 'Farmer guide');
    expect(helpTitleFromId('08-faq'), 'Faq');
  });

  test('helpChapterFileName accepts numbered chapters only', () {
    expect(helpChapterFileName.hasMatch('01-getting-started.md'), isTrue);
    expect(helpChapterFileName.hasMatch('index.md'), isFalse);
    expect(helpChapterFileName.hasMatch('coming-later.md'), isFalse);
    expect(helpChapterFileName.hasMatch('.gitkeep'), isFalse);
    expect(helpChapterFileName.hasMatch('1-short.md'), isFalse);
  });

  group('parseHelpMarkdown', () {
    List<String> tags(String source) => [
          for (final node in parseHelpMarkdown(source))
            node is md.Element ? node.tag : 'text',
        ];

    test('parses the blocks the manual uses, tables included', () {
      expect(
        tags('# T\n\nPara\n\n- a\n- b\n\n1. x\n\n| A | B |\n| - | - |\n'
            '| 1 | 2 |\n'),
        ['h1', 'p', 'ul', 'ol', 'table'],
      );
    });

    test('drops front matter and manual-site container fences', () {
      final nodes = parseHelpMarkdown(
        '---\ntitle: x\n---\n# T\n\n::: tip\nKeep this.\n:::\n',
      );
      expect(nodes.map((n) => n.textContent).join('|'), 'T|Keep this.');
    });

    test('keeps text as written (no HTML escaping)', () {
      final nodes = parseHelpMarkdown('Fish & chips "now" <5 ETB\n');
      expect(nodes.single.textContent, 'Fish & chips "now" <5 ETB');
    });
  });
}
