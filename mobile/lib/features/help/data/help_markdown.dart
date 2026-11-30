import 'package:markdown/markdown.dart' as md;

/// Reading the user manual's Markdown (docs/manual/user, bundled under
/// assets/help/en/): the parse, the chapter title and the chapter links.
/// Pure Dart, so the same code runs on Android and the web build.

/// A chapter file name: two digits, a dash, a name ("02-farmer-guide.md").
/// The copy script (docs/manual/scripts/copy-user-manual.mjs) and the drift
/// test use the same rule.
final RegExp helpChapterFileName = RegExp(r'^\d{2}-.+\.md$');

/// A link to another chapter: `./05-payments-and-money.md` or
/// `05-payments-and-money.md`, with an optional `#anchor`. Group 1 is the
/// chapter id.
final RegExp _chapterHref = RegExp(r'^(?:\./)?(\d{2}-[^/#?]+)\.md(?:#.*)?$');

/// The chapter id a link points at ("05-payments-and-money"), or null when
/// the link is not a chapter link (a web address, a mail link, an anchor in
/// the same chapter). The anchor is dropped: a chapter opens at its top.
String? helpChapterIdFromHref(String? href) {
  if (href == null) return null;
  return _chapterHref.firstMatch(href.trim())?.group(1);
}

/// The manual's text without what only the manual site uses: YAML front
/// matter at the top and VitePress container fences (`::: tip`, `:::`).
/// The text inside a container stays.
String prepareHelpMarkdown(String source) {
  var lines = source.replaceAll('\r\n', '\n').split('\n');
  if (lines.isNotEmpty && lines.first.trim() == '---') {
    final end = lines.indexWhere((line) => line.trim() == '---', 1);
    if (end > 0) lines = lines.sublist(end + 1);
  }
  return lines.where((line) => !line.trimLeft().startsWith(':::')).join('\n');
}

/// The top-level blocks of [source], parsed with GitHub flavoured Markdown
/// (tables). Text is kept as written: the app draws it, nothing turns it
/// into HTML.
List<md.Node> parseHelpMarkdown(String source) {
  final document = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );
  return document.parse(prepareHelpMarkdown(source));
}

final RegExp _h1 = RegExp(r'^#\s+(.+?)\s*#*\s*$');

/// The chapter's title: the text of its first `# ` heading, without
/// Markdown marks, or null when the chapter has none.
String? helpChapterTitle(String source) {
  for (final line in prepareHelpMarkdown(source).split('\n')) {
    final match = _h1.firstMatch(line);
    if (match == null) continue;
    final nodes = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parseInline(match.group(1)!);
    final title = nodes.map((node) => node.textContent).join().trim();
    if (title.isNotEmpty) return title;
  }
  return null;
}

/// A readable name from a chapter id when its file has no heading:
/// "02-farmer-guide" reads "Farmer guide".
String helpTitleFromId(String id) {
  final words = id.replaceFirst(RegExp(r'^\d{2}-'), '').replaceAll('-', ' ');
  if (words.isEmpty) return id;
  return words[0].toUpperCase() + words.substring(1);
}
