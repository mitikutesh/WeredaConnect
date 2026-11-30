import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/help/data/help_markdown.dart';
import 'package:wereda_connect/features/help/presentation/widgets/help_markdown_view.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';

import 'help_test_bundle.dart';

/// Every text span on screen with the style it is drawn in.
List<({String text, TextStyle style})> _spans(WidgetTester tester) {
  final found = <({String text, TextStyle style})>[];
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    void visit(InlineSpan span, TextStyle inherited) {
      if (span is! TextSpan) return;
      final style = inherited.merge(span.style);
      final text = span.text;
      if (text != null && text.isNotEmpty) {
        found.add((text: text, style: style));
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    }

    visit(rich.text, const TextStyle());
  }
  return found;
}

TextStyle _styleOf(WidgetTester tester, String text) =>
    _spans(tester).firstWhere((span) => span.text == text).style;

void main() {
  Future<List<String>> pump(
    WidgetTester tester,
    String source, {
    Size size = const Size(360, 2400),
    double textScale = 1,
    Set<String>? chapterIds = const {
      '01-getting-started',
      '05-payments-and-money',
    },
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(role: UserRole.farmer),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: HelpMarkdownView(
            blocks: parseHelpMarkdown(source),
            chapterIds: chapterIds,
            onOpenChapter: opened.add,
          ),
        ),
      ),
    );
    return opened;
  }

  testWidgets('headings h1 to h3 are headers, each smaller than the last',
      (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, helpGettingStarted);

    final sizes = [
      for (final title in [
        'Getting started',
        'Create your account',
        'Good to know',
      ])
        _styleOf(tester, title).fontSize!,
    ];
    expect(sizes[0], greaterThan(sizes[1]));
    expect(sizes[1], greaterThan(sizes[2]));
    expect(sizes[2], greaterThan(_styleOf(tester, 'Open the app.').fontSize!));

    for (final title in ['Getting started', 'Create your account']) {
      expect(
        tester.getSemantics(find.text(title, findRichText: true)),
        isSemantics(isHeader: true, label: title),
      );
    }
    handle.dispose();
  });

  testWidgets('numbered and bullet lists, nested three deep', (tester) async {
    await pump(tester, helpGettingStarted);

    // The numbers of the ordered list, in order.
    for (final number in ['1.', '2.', '3.']) {
      expect(find.text(number), findsOneWidget);
    }
    final farmer = tester.getTopLeft(find.text('Farmer', findRichText: true));
    final truck =
        tester.getTopLeft(find.text('Small truck', findRichText: true));
    final pick =
        tester.getTopLeft(find.text('Pick your role:', findRichText: true));
    // Each level sits further in than the one that holds it.
    expect(farmer.dx, greaterThan(pick.dx));
    expect(truck.dx, greaterThan(farmer.dx));
    // In reading order.
    expect(farmer.dy, greaterThan(pick.dy));
    expect(truck.dy, greaterThan(farmer.dy));
    expect(
      tester.getTopLeft(find.text('Buyer', findRichText: true)).dy,
      greaterThan(truck.dy),
    );
  });

  testWidgets('a list starts at the number the manual gives it',
      (tester) async {
    await pump(tester, '4. Four\n5. Five\n');

    expect(find.text('4.'), findsOneWidget);
    expect(find.text('5.'), findsOneWidget);
    expect(find.text('1.'), findsNothing);
  });

  testWidgets('bold and italic', (tester) async {
    await pump(tester, helpGettingStarted);

    expect(_styleOf(tester, 'phone number').fontWeight, FontWeight.w800);
    expect(_styleOf(tester, 'offline').fontStyle, FontStyle.italic);
    expect(
      _styleOf(tester, 'Enter your ').fontWeight,
      isNot(FontWeight.w800),
    );
  });

  testWidgets('a table shows its head and cells, with bold in a cell',
      (tester) async {
    await pump(tester, helpGettingStarted);

    expect(find.byType(Table), findsOneWidget);
    final table = tester.widget<Table>(find.byType(Table));
    expect(table.children, hasLength(3));
    expect(table.children.first.children, hasLength(3));
    for (final cell in ['Role', 'Creates', 'Sees', 'Crop listings', 'Orders']) {
      expect(find.text(cell, findRichText: true), findsOneWidget);
    }
    expect(_styleOf(tester, 'All').fontWeight, FontWeight.w800);
    // Three columns fit a 360 px phone: no sideways scroll.
    expect(find.byKey(const Key('help_table_scroll')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a table too wide for the phone scrolls sideways',
      (tester) async {
    const wide = '| A | B | C | D | E |\n| - | - | - | - | - |\n'
        '| one | two | three | four | five |\n';
    await pump(tester, wide, size: const Size(320, 800));

    expect(find.byKey(const Key('help_table_scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Large text makes even three columns too wide.
    await pump(
      tester,
      helpGettingStarted,
      size: const Size(320, 4000),
      textScale: 2,
    );
    expect(find.byKey(const Key('help_table_scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a row with fewer cells than the head is filled out',
      (tester) async {
    await pump(tester, '| A | B | C |\n| - | - | - |\n| only |\n');

    expect(find.text('only', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a chapter link opens that chapter', (tester) async {
    final opened = await pump(tester, helpGettingStarted);

    final link = _styleOf(tester, 'Payments and money');
    expect(link.decoration, TextDecoration.underline);
    expect(link.color, RoleColors.farmer.primary);

    await tester.tapOnText(find.textRange.ofSubstring('Payments and money'));

    // The anchor is dropped; the chapter id is what opens.
    expect(opened, ['05-payments-and-money']);
  });

  testWidgets('a link without ./ opens its chapter too', (tester) async {
    final opened = await pump(tester, helpPayments);

    await tester.tapOnText(find.textRange.ofSubstring('Getting started'));

    expect(opened, ['01-getting-started']);
  });

  testWidgets('a web link or a link to a missing chapter is plain text',
      (tester) async {
    final opened = await pump(tester, helpGettingStarted);

    for (final text in ['the website', 'a missing chapter']) {
      final style = _styleOf(tester, text);
      expect(style.decoration, isNot(TextDecoration.underline), reason: text);
      expect(style.color, AppTheme.ink, reason: text);
    }
    // The address is written out so it can be typed.
    expect(
      _spans(tester).map((span) => span.text),
      contains(' (https://example.org/help)'),
    );

    await tester.tapOnText(find.textRange.ofSubstring('the website'));
    expect(opened, isEmpty);
  });

  testWidgets('with no chapters to open every link is plain text',
      (tester) async {
    final opened = await pump(tester, helpGettingStarted, chapterIds: null);

    expect(
      _styleOf(tester, 'Payments and money').decoration,
      isNot(TextDecoration.underline),
    );
    await tester.tapOnText(find.textRange.ofSubstring('Payments and money'));
    expect(opened, isEmpty);
  });

  testWidgets('Markdown the manual does not use falls back to its text',
      (tester) async {
    await pump(
      tester,
      '> A quoted line.\n\n'
      '```\ncode line\n```\n\n'
      '---\n\n'
      'Inline `code`, ~~struck~~ and ![a picture](x.png).\n\n'
      '<div>raw html</div>\n\n'
      '- [ ] a task\n',
    );

    expect(tester.takeException(), isNull);
    final shown = _spans(tester).map((span) => span.text).join('|');
    for (final text in [
      'A quoted line.',
      'code line',
      'code',
      'struck',
      'a picture',
      'raw html',
      'a task',
    ]) {
      expect(shown, contains(text));
    }
  });

  testWidgets('a long chapter builds only the blocks near the screen',
      (tester) async {
    final long = [
      for (var i = 0; i < 400; i++) 'Paragraph number $i.\n',
    ].join('\n');
    await pump(tester, long, size: const Size(360, 640));

    expect(find.text('Paragraph number 0.', findRichText: true), findsOne);
    expect(
      find.text('Paragraph number 399.', findRichText: true),
      findsNothing,
    );
    expect(
      tester.widgetList(find.byType(HelpMarkdownBlock)).length,
      lessThan(80),
    );
  });

  testWidgets('large text does not overflow a small phone', (tester) async {
    await pump(
      tester,
      helpGettingStarted,
      size: const Size(320, 6000),
      textScale: 2,
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('the header scrolls above the first block', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(role: UserRole.buyer),
        home: Scaffold(
          body: HelpMarkdownView(
            header: const Text('HEADER'),
            blocks: parseHelpMarkdown('First paragraph.\n'),
          ),
        ),
      ),
    );

    expect(
      tester.getTopLeft(find.text('HEADER')).dy,
      lessThan(
        tester.getTopLeft(find.text('First paragraph.', findRichText: true)).dy,
      ),
    );
  });
}
