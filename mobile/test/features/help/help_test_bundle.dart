import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// An asset bundle holding only [files] (asset path to text), with the
/// asset manifest the real build writes, so `HelpLibrary` lists chapters
/// the same way it does in the app.
class FakeHelpBundle extends CachingAssetBundle {
  final Map<String, String> files;

  /// Paths listed in the manifest whose read fails.
  final Set<String> unreadable;

  FakeHelpBundle(this.files, {this.unreadable = const {}});

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      final manifest = <String, Object>{
        for (final path in files.keys)
          path: [
            <String, Object>{'asset': path},
          ],
      };
      return const StandardMessageCodec().encodeMessage(manifest)!;
    }
    final text = files[key];
    if (text == null || unreadable.contains(key)) {
      throw FlutterError('Unable to load asset: "$key".');
    }
    final bytes = Uint8List.fromList(utf8.encode(text));
    return ByteData.sublistView(bytes);
  }
}

/// A small manual: the three role guides and two shared chapters, plus
/// files that are not chapters and must never be listed.
Map<String, String> helpFixtureFiles() => {
      'assets/help/en/.gitkeep': '',
      'assets/help/en/index.md': '# Manual home\n',
      'assets/help/en/notes/09-nested.md': '# Nested\n',
      'assets/data/01-not-help.md': '# Elsewhere\n',
      'assets/help/en/01-getting-started.md': helpGettingStarted,
      'assets/help/en/02-farmer-guide.md': '# Farmer guide\n\nSell crops.\n',
      'assets/help/en/03-trucker-guide.md': '# Trucker guide\n\nCarry.\n',
      'assets/help/en/04-buyer-guide.md': '# Buyer guide\n\nBuy crops.\n',
      'assets/help/en/05-payments-and-money.md': helpPayments,
    };

const String helpGettingStarted = '''
# Getting started

Welcome to the app. Read about money in
[Payments and money](./05-payments-and-money.md#escrow) first.

## Create your account

1. Open the app.
2. Enter your **phone number**.
3. Pick your role:
   - Farmer
   - Trucker
     - Small truck
   - Buyer

### Good to know

- Works *offline*.
- See [the website](https://example.org/help) or [a missing
  chapter](./99-not-there.md).

| Role | Creates | Sees |
| --- | --- | --- |
| A farmer | Crop listings | Own crops |
| A buyer | Orders | **All** crops |
''';

const String helpPayments = '''
# Payments and money

Money is held until delivery.

Back to [Getting started](01-getting-started.md).
''';
