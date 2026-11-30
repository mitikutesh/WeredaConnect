import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/help/data/help_library.dart';
import 'package:wereda_connect/features/help/presentation/screens/help_chapter_screen.dart';
import 'package:wereda_connect/features/help/presentation/screens/help_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/l10n/fallback_material_localizations.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/fw_detail_header.dart';

import 'help_test_bundle.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    UserRole? role,
    Map<String, String>? files,
    Set<String> unreadable = const {},
    Locale locale = const Locale('en'),
    Size size = const Size(400, 3000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(role: role),
        // As the app: Material has no Afan Oromo, so it falls back.
        localizationsDelegates: const [
          ...AppLocalizations.localizationsDelegates,
          FallbackMaterialLocalizationsDelegate(),
          FallbackCupertinoLocalizationsDelegate(),
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: HelpScreen(
          role: role,
          library: HelpLibrary(
            bundle: FakeHelpBundle(
              files ?? helpFixtureFiles(),
              unreadable: unreadable,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The chapter titles from top to bottom.
  List<String> titlesInOrder(WidgetTester tester) {
    const titles = [
      'Getting started',
      'Farmer guide',
      'Trucker guide',
      'Buyer guide',
      'Payments and money',
    ];
    final shown = [
      for (final title in titles)
        if (find.text(title).evaluate().isNotEmpty) title,
    ]..sort(
        (a, b) => tester
            .getTopLeft(find.text(a))
            .dy
            .compareTo(tester.getTopLeft(find.text(b)).dy),
      );
    return shown;
  }

  const ownGuide = {
    UserRole.farmer: 'Farmer guide',
    UserRole.trucker: 'Trucker guide',
    UserRole.buyer: 'Buyer guide',
  };
  const byFileName = [
    'Getting started',
    'Farmer guide',
    'Trucker guide',
    'Buyer guide',
    'Payments and money',
  ];

  for (final role in UserRole.values) {
    testWidgets('${role.name}: own guide first under "Your guide"',
        (tester) async {
      await pump(tester, role: role);

      final guide = ownGuide[role]!;
      expect(titlesInOrder(tester), [
        guide,
        ...byFileName.where((title) => title != guide),
      ]);
      // Every role sees every chapter.
      expect(titlesInOrder(tester), hasLength(5));

      final yourGuide = tester.getTopLeft(find.text('YOUR GUIDE')).dy;
      final more = tester.getTopLeft(find.text('MORE CHAPTERS')).dy;
      final guideAt = tester.getTopLeft(find.text(guide)).dy;
      expect(yourGuide, lessThan(guideAt));
      expect(guideAt, lessThan(more));
      expect(find.byKey(const Key('help_empty')), findsNothing);
      expect(find.byKey(const Key('help_english_only')), findsNothing);
    });
  }

  testWidgets('no role: chapters by file name, no "Your guide"',
      (tester) async {
    await pump(tester);

    expect(titlesInOrder(tester), byFileName);
    expect(find.text('YOUR GUIDE'), findsNothing);
    expect(find.text('MORE CHAPTERS'), findsNothing);
  });

  testWidgets('no chapters bundled: a friendly empty state', (tester) async {
    await pump(
      tester,
      role: UserRole.farmer,
      files: {'assets/help/en/.gitkeep': ''},
      // The note about English only belongs to a list of chapters.
      locale: const Locale('am'),
    );

    expect(find.byKey(const Key('help_empty')), findsOneWidget);
    expect(find.byKey(const Key('help_english_only')), findsNothing);
    expect(titlesInOrder(tester), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('English: the empty state says to update the app',
      (tester) async {
    await pump(tester, files: const {});

    expect(
      find.text(
        'The guide is not in this version of the app yet. '
        'Update the app to read it here.',
      ),
      findsOneWidget,
    );
  });

  for (final code in ['am', 'om']) {
    testWidgets('$code: a note says the guide is English only', (tester) async {
      await pump(tester, role: UserRole.trucker, locale: Locale(code));

      expect(find.byKey(const Key('help_english_only')), findsOneWidget);
      // The chapters are still listed, in English.
      expect(titlesInOrder(tester).first, 'Trucker guide');
      // The screen's own words are translated.
      expect(find.text('YOUR GUIDE'), findsNothing);
      expect(find.text('Help'), findsNothing);
    });
  }

  testWidgets('a chapter opens, and its links move between chapters',
      (tester) async {
    await pump(tester, role: UserRole.buyer, size: const Size(400, 1600));

    await tester.tap(find.byKey(const Key('help_chapter_01-getting-started')));
    await tester.pumpAndSettle();

    expect(find.byType(HelpChapterScreen), findsOneWidget);
    // The title is the page header, not repeated as the first block.
    expect(find.text('Getting started'), findsOneWidget);
    expect(find.text('Getting started', findRichText: true), findsOneWidget);
    expect(
      find.text('Create your account', findRichText: true),
      findsOneWidget,
    );

    await tester.tapOnText(find.textRange.ofSubstring('Payments and money'));
    await tester.pumpAndSettle();

    expect(find.text('Payments and money'), findsOneWidget);
    expect(
      find.text('Money is held until delivery.', findRichText: true),
      findsOneWidget,
    );

    // Back returns to the chapter the link was in, then to the list.
    await tester.tap(find.byType(FwBackButton).last);
    await tester.pumpAndSettle();
    expect(
      find.text('Create your account', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.byType(FwBackButton).last);
    await tester.pumpAndSettle();
    expect(find.byType(HelpChapterScreen), findsNothing);
    expect(find.byKey(const Key('help_chapter_04-buyer-guide')), findsOne);
  });

  testWidgets('a chapter that cannot be read says so', (tester) async {
    await pump(
      tester,
      unreadable: {'assets/help/en/02-farmer-guide.md'},
    );

    await tester.tap(find.byKey(const Key('help_chapter_02-farmer-guide')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('help_chapter_unavailable')), findsOneWidget);
    expect(find.text('This chapter could not be opened.'), findsOneWidget);
  });

  testWidgets('wide (web) layout lists the chapters too', (tester) async {
    await pump(tester, role: UserRole.farmer, size: const Size(1280, 2000));

    expect(titlesInOrder(tester).first, 'Farmer guide');
    expect(tester.takeException(), isNull);
  });
}
