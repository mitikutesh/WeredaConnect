import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/screens/settings_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/l10n/fallback_material_localizations.dart';
import 'package:wereda_connect/shared/providers/language_provider.dart';
import 'package:wereda_connect/shared/providers/settings_provider.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';

/// LT-10: the live trip map draws GeoNames places, so the About dialog
/// carries the credit the CC BY 4.0 licence asks for, in every language.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => Environment.debugLiteOverride = null);

  for (final code in ['en', 'am', 'om']) {
    testWidgets('$code: About shows the GeoNames credit', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final language = LanguageProvider();
      await language.setLocale(Locale(code));
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: language),
            ChangeNotifierProvider.value(value: SettingsProvider()),
          ],
          child: MaterialApp(
            locale: Locale(code),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              FallbackMaterialLocalizationsDelegate(),
              GlobalWidgetsLocalizations.delegate,
              FallbackCupertinoLocalizationsDelegate(),
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = lookupAppLocalizations(Locale(code));

      await tester.tap(find.text(l10n.about));
      await tester.pumpAndSettle();

      final credit = tester.widget<Text>(
        find.byKey(const Key('about_map_data_credit')),
      );
      expect(credit.data, l10n.aboutMapDataCredit(PlaceRepository.attribution));
      expect(credit.data, endsWith('© GeoNames (CC BY 4.0)'));
    });
  }

  /// Settings in [code], with the About dialog open.
  Future<AppLocalizations> openAbout(WidgetTester tester, String code) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final language = LanguageProvider();
    await language.setLocale(Locale(code));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: language),
          ChangeNotifierProvider.value(value: SettingsProvider()),
        ],
        child: MaterialApp(
          locale: Locale(code),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            FallbackMaterialLocalizationsDelegate(),
            GlobalWidgetsLocalizations.delegate,
            FallbackCupertinoLocalizationsDelegate(),
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(Locale(code));
    await tester.tap(find.text(l10n.about));
    await tester.pumpAndSettle();
    return l10n;
  }

  // The edition names the build: a Lite build says so on the About row, as
  // the dialog's name and in its version line. The full app is unchanged.
  for (final code in ['en', 'am', 'om']) {
    testWidgets('$code: a Lite build is named WeredaConnect Lite', (
      tester,
    ) async {
      Environment.debugLiteOverride = true;
      final l10n = await openAbout(tester, code);

      expect(l10n.appNameLite, isNot(l10n.appName));
      // The About row under the dialog, and the dialog's own name.
      expect(find.text(l10n.appNameLite), findsNWidgets(2));
      expect(find.text(l10n.appName), findsNothing);
      // No version defines in a test run: the label is the edition alone.
      expect(find.text('Lite'), findsOneWidget);
    });

    testWidgets('$code: the full app keeps its name and shows no edition', (
      tester,
    ) async {
      final l10n = await openAbout(tester, code);

      expect(find.text(l10n.appName), findsNWidgets(2));
      expect(find.text(l10n.appNameLite), findsNothing);
      expect(find.text('Lite'), findsNothing);
      expect(find.text('1.0.0'), findsNothing);
    });
  }
}
