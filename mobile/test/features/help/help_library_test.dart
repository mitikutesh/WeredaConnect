import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/features/help/data/help_library.dart';

import 'help_test_bundle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<String> ids(List<HelpChapter> chapters) =>
      [for (final chapter in chapters) chapter.id];

  const byFileName = [
    '01-getting-started',
    '02-farmer-guide',
    '03-trucker-guide',
    '04-buyer-guide',
    '05-payments-and-money',
  ];

  test('lists only numbered chapters directly in assets/help/en/', () async {
    final library = HelpLibrary(bundle: FakeHelpBundle(helpFixtureFiles()));

    final chapters = await library.loadChapters();

    expect(ids(chapters), byFileName);
    expect(chapters.first.title, 'Getting started');
    expect(chapters.first.assetPath, 'assets/help/en/01-getting-started.md');
  });

  const ownGuide = {
    UserRole.farmer: '02-farmer-guide',
    UserRole.trucker: '03-trucker-guide',
    UserRole.buyer: '04-buyer-guide',
  };

  for (final role in UserRole.values) {
    test('${role.name}: own guide first, the rest by file name', () async {
      final library = HelpLibrary(bundle: FakeHelpBundle(helpFixtureFiles()));

      final chapters = await library.loadChapters(role: role);

      final guide = ownGuide[role]!;
      expect(ids(chapters), [
        guide,
        ...byFileName.where((id) => id != guide),
      ]);
    });
  }

  test('a renumbered manual still finds the role guide', () async {
    final library = HelpLibrary(
      bundle: FakeHelpBundle({
        'assets/help/en/01-start.md': '# Start\n',
        'assets/help/en/07-buyer-guide.md': '# Buyer guide\n',
      }),
    );

    final chapters = await library.loadChapters(role: UserRole.buyer);

    expect(ids(chapters), ['07-buyer-guide', '01-start']);
  });

  test('no chapters bundled: an empty list', () async {
    final library = HelpLibrary(
      bundle: FakeHelpBundle({'assets/help/en/.gitkeep': ''}),
    );

    expect(await library.loadChapters(role: UserRole.farmer), isEmpty);
  });

  test('a chapter without a heading, or unreadable, is named from its file',
      () async {
    final library = HelpLibrary(
      bundle: FakeHelpBundle(
        {
          'assets/help/en/06-trust-and-safety.md': 'No heading here.\n',
          'assets/help/en/08-faq.md': '# Questions\n',
        },
        unreadable: {'assets/help/en/08-faq.md'},
      ),
    );

    final chapters = await library.loadChapters();

    expect(chapters.map((c) => c.title), ['Trust and safety', 'Faq']);
  });

  test('loadText reads UTF-8', () async {
    final library = HelpLibrary(
      bundle: FakeHelpBundle({'assets/help/en/01-a.md': '# ሰላም 50 ETB\n'}),
    );

    expect(await library.loadText('assets/help/en/01-a.md'), '# ሰላም 50 ETB\n');
  });
}
