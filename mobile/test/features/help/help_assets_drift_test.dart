import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/features/help/data/help_markdown.dart';

/// The chapters bundled in the app (assets/help/en/) are copies of the user
/// manual's numbered chapters (docs/manual/user/). This fails when a copy
/// differs from its chapter, when a chapter has no copy, or when a copy has
/// no chapter any more.
///
/// To fix a failure: `npm run build:user-manual` in docs/manual, then
/// commit the changed files under mobile/assets/help/en/.
void main() {
  // `flutter test` runs from mobile/.
  final assets = Directory('assets/help/en');
  final manual = Directory('../docs/manual/user');
  const fix = 'Run `npm run build:user-manual` in docs/manual.';

  Map<String, File> chaptersIn(Directory directory) {
    if (!directory.existsSync()) return {};
    return {
      for (final entity in directory.listSync())
        if (entity is File &&
            helpChapterFileName.hasMatch(entity.uri.pathSegments.last))
          entity.uri.pathSegments.last: entity,
    };
  }

  test('the help asset folder exists', () {
    expect(assets.existsSync(), isTrue, reason: '${assets.path} is missing');
  });

  test('every user manual chapter is bundled, and nothing else', () {
    final bundled = chaptersIn(assets).keys.toList()..sort();
    final written = chaptersIn(manual).keys.toList()..sort();

    expect(bundled, written, reason: fix);
  });

  test('every bundled chapter is the same as its manual chapter', () {
    final written = chaptersIn(manual);
    for (final MapEntry(key: name, value: copy) in chaptersIn(assets).entries) {
      final source = written[name];
      if (source == null) continue; // Reported by the test above.
      expect(
        copy.readAsBytesSync(),
        source.readAsBytesSync(),
        reason: '$name differs from docs/manual/user/$name. $fix',
      );
    }
  });

  test('only chapters (and .gitkeep) sit in the help asset folder', () {
    final others = [
      for (final entity in assets.listSync())
        if (entity is! File ||
            (!helpChapterFileName.hasMatch(entity.uri.pathSegments.last) &&
                entity.uri.pathSegments.last != '.gitkeep'))
          entity.path,
    ];

    expect(others, isEmpty);
  });
}
