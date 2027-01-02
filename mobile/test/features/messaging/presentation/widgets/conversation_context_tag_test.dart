import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/features/messaging/domain/conversation_context_resolver.dart';
import 'package:wereda_connect/features/messaging/presentation/widgets/conversation_context_tag.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

/// WC-281: the thread header and the inbox row name the crop and its
/// quantity in kilograms, in the reader's language.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final am = lookupAppLocalizations(const Locale('am'));
  final om = lookupAppLocalizations(const Locale('om'));

  const crop = ConversationContextInfo(
    contextType: 'crop',
    cropTypeKey: 'chickpea',
    // A 4 quintal listing, as the resolvers hand it over.
    quantityKg: 400,
  );

  test('a crop thread shows the listing in kg', () {
    expect(conversationContextLabel(en, 'crop', crop), endsWith('• 400 kg'));
  });

  test('the unit is localized, never a Latin "kg" in Amharic', () {
    for (final l10n in [en, am, om]) {
      expect(
        conversationContextLabel(l10n, 'crop', crop),
        endsWith('• ${l10n.quantityKg('400')}'),
      );
    }
    expect(conversationContextLabel(am, 'crop', crop), isNot(contains('kg')));
  });

  test('a delivery thread carries the same quantity text', () {
    const info = ConversationContextInfo(
      contextType: 'delivery',
      cropTypeKey: 'teff',
      quantityKg: 2100,
    );
    expect(
      conversationContextLabel(en, 'delivery', info),
      '${en.messageContextDelivery} • Teff • 2100 kg',
    );
  });

  test('no quantity: the crop name alone', () {
    const info = ConversationContextInfo(
      contextType: 'crop',
      cropTypeKey: 'teff',
    );
    expect(conversationContextLabel(en, 'crop', info), 'Teff');
  });
}
