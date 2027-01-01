import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/screens/splash_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/l10n/app_localizations_am.dart';
import 'package:wereda_connect/shared/l10n/app_localizations_en.dart';
import 'package:wereda_connect/shared/l10n/app_localizations_om.dart';
import 'package:wereda_connect/shared/l10n/fallback_material_localizations.dart';

/// WC-281, `specs/contracts/lite-mode.md`: Lite holds no money, so the first
/// screen of a first launch promises no escrow, in any of the 3 languages.
void main() {
  tearDown(() => Environment.debugLiteOverride = null);

  Widget app(Locale locale) => MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          FallbackMaterialLocalizationsDelegate(),
          GlobalWidgetsLocalizations.delegate,
          FallbackCupertinoLocalizationsDelegate(),
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: SplashScreen(onGetStarted: () {}),
      );

  final cases = <(Locale, AppLocalizations)>[
    (const Locale('en'), AppLocalizationsEn()),
    (const Locale('am'), AppLocalizationsAm()),
    (const Locale('om'), AppLocalizationsOm()),
  ];

  for (final (locale, l10n) in cases) {
    testWidgets('Lite, ${locale.languageCode}: no escrow promise',
        (tester) async {
      Environment.debugLiteOverride = true;
      await tester.pumpWidget(app(locale));
      await tester.pumpAndSettle();

      expect(find.text(l10n.liteSplashSubtitle), findsOneWidget);
      expect(find.text(l10n.splashSubtitle), findsNothing);
      expect(find.textContaining('scrow'), findsNothing);
      expect(find.textContaining('ኢስክሮ'), findsNothing);
      expect(find.textContaining('eeskiroo'), findsNothing);
    });

    testWidgets('full app, ${locale.languageCode}: the subtitle is unchanged',
        (tester) async {
      Environment.debugLiteOverride = false;
      await tester.pumpWidget(app(locale));
      await tester.pumpAndSettle();

      expect(find.text(l10n.splashSubtitle), findsOneWidget);
      expect(find.text(l10n.liteSplashSubtitle), findsNothing);
    });
  }
}
