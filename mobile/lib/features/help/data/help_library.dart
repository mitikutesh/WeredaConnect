import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/help/data/help_markdown.dart';

/// One chapter of the bundled user manual.
@immutable
class HelpChapter {
  /// The file name without `.md` ("02-farmer-guide"). Chapter links point
  /// at it.
  final String id;

  /// Where the chapter is bundled ("assets/help/en/02-farmer-guide.md").
  final String assetPath;

  /// The text of the chapter's first `# ` heading.
  final String title;

  const HelpChapter({
    required this.id,
    required this.assetPath,
    required this.title,
  });

  @override
  bool operator ==(Object other) =>
      other is HelpChapter &&
      other.id == id &&
      other.assetPath == assetPath &&
      other.title == title;

  @override
  int get hashCode => Object.hash(id, assetPath, title);

  @override
  String toString() => 'HelpChapter($id, "$title")';
}

/// The user manual bundled with the app (Profile > Help). The chapters are
/// files under [assetDirectory], copied from docs/manual/user by
/// `npm run build:user-manual`; the list is read from the asset manifest,
/// so a new chapter needs no code change. Everything is in the app
/// package: Help works offline and on the web build alike.
class HelpLibrary {
  /// Where the chapters are bundled. English only for now.
  static const String assetDirectory = 'assets/help/en/';

  final AssetBundle _bundle;

  /// Reads from the app's bundle; tests pass their own.
  HelpLibrary({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  /// Whether [assetPath] is a chapter: a numbered `.md` file directly in
  /// [assetDirectory].
  static bool isChapterAsset(String assetPath) {
    if (!assetPath.startsWith(assetDirectory)) return false;
    final name = assetPath.substring(assetDirectory.length);
    return !name.contains('/') && helpChapterFileName.hasMatch(name);
  }

  /// The chapter id of a chapter's asset path ("02-farmer-guide").
  static String chapterIdOf(String assetPath) {
    final name = assetPath.substring(assetPath.lastIndexOf('/') + 1);
    return name.endsWith('.md') ? name.substring(0, name.length - 3) : name;
  }

  /// The name part of [role]'s own guide ("farmer-guide" in
  /// "02-farmer-guide"), matched without the number so a renumbered manual
  /// still finds it.
  static String? roleGuideName(UserRole? role) {
    return switch (role) {
      UserRole.farmer => 'farmer-guide',
      UserRole.trucker => 'trucker-guide',
      UserRole.buyer => 'buyer-guide',
      null => null,
    };
  }

  /// Whether [chapter] is [role]'s own guide.
  static bool isRoleGuide(HelpChapter chapter, UserRole? role) {
    final guide = roleGuideName(role);
    if (guide == null) return false;
    return chapter.id.replaceFirst(RegExp(r'^\d{2}-'), '') == guide;
  }

  /// [chapters] by file name, with [role]'s own guide moved to the front.
  static List<HelpChapter> orderForRole(
    Iterable<HelpChapter> chapters,
    UserRole? role,
  ) {
    final ordered = chapters.toList()..sort((a, b) => a.id.compareTo(b.id));
    final guide = ordered.indexWhere((c) => isRoleGuide(c, role));
    if (guide > 0) ordered.insert(0, ordered.removeAt(guide));
    return ordered;
  }

  /// Every bundled chapter, [role]'s own guide first, then the rest by file
  /// name. Empty when the app ships no chapters.
  Future<List<HelpChapter>> loadChapters({UserRole? role}) async {
    final manifest = await AssetManifest.loadFromAssetBundle(_bundle);
    final paths = manifest.listAssets().where(isChapterAsset).toList();
    final chapters = await Future.wait(
      paths.map((path) async {
        final id = chapterIdOf(path);
        // A chapter that cannot be read still gets its row (named from
        // its file); opening it shows that it is unavailable.
        String? title;
        try {
          title = helpChapterTitle(await loadText(path));
        } on Object {
          // The bundle reports a missing asset with an Error, not an
          // Exception.
          title = null;
        }
        return HelpChapter(
          id: id,
          assetPath: path,
          title: title ?? helpTitleFromId(id),
        );
      }),
    );
    return orderForRole(chapters, role);
  }

  /// The Markdown of the chapter at [assetPath]. Read uncached: a chapter
  /// is open one at a time, so nothing is kept in memory after it closes.
  Future<String> loadText(String assetPath) async {
    final data = await _bundle.load(assetPath);
    return utf8.decode(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }
}
