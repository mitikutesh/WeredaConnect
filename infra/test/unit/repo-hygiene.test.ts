import { execFileSync } from 'child_process';
import * as fs from 'fs';
import * as path from 'path';

// WC-281 (audit of 2027-01-01): repository guards that no stack synthesizes, so nothing else tests
// them. They read the checkout only: .gitignore, .github/dependabot.yml and the Lite manual.

const repo = path.join(__dirname, '..', '..', '..');
const read = (rel: string) => fs.readFileSync(path.join(repo, rel), 'utf8');
const git = (...args: string[]) => execFileSync('git', args, { cwd: repo, encoding: 'utf8' });

describe('WC-281: .gitignore keeps signing keys, private keys and local settings out of git', () => {
  const secretPaths = [
    'mobile/android/key.properties',
    'mobile/android/app/release.jks',
    'mobile/android/app/upload.keystore',
    'server/appsettings.Development.json',
    'infra/deploy.pem',
    'server/private.key',
    'mobile/ios/cert.p12',
    'admin/.env',
    'mobile/.env.production',
  ];

  test.each(secretPaths)('%s is ignored', (file) => {
    // Exit 0 when ignored, 1 (a throw) when not.
    expect(() => git('check-ignore', '-q', file)).not.toThrow();
  });

  test('no tracked file is a keystore, a key file or a per-environment settings file', () => {
    const tracked = git('ls-files').split('\n');
    const secretLike = /(\.(jks|keystore|pem|key|p12|pfx)$)|((^|\/)key\.properties$)|((^|\/)appsettings\.[^/]+\.json$)/;
    expect(tracked.filter((file) => secretLike.test(file))).toEqual([]);
  });
});

describe('WC-281: Dependabot covers every npm project that is deployed', () => {
  const config = read('.github/dependabot.yml');
  // One block per `- package-ecosystem:` entry.
  const entries = config.split(/^ {2}- package-ecosystem: /m).slice(1).map((block) => ({
    ecosystem: (block.match(/^"([^"]+)"/) ?? [])[1],
    directory: (block.match(/^ {4}directory: "([^"]+)"/m) ?? [])[1],
    weekly: /^ {6}interval: "weekly"/m.test(block),
  }));

  test.each(['/infra', '/server/fraud-ai-reviewer', '/admin', '/website'])('npm in %s is checked weekly', (directory) => {
    expect(entries).toContainEqual({ ecosystem: 'npm', directory, weekly: true });
  });

  test.each(['admin', 'website'])('%s has the lockfile Dependabot reads', (folder) => {
    expect(fs.existsSync(path.join(repo, folder, 'package-lock.json'))).toBe(true);
  });
});

describe('WC-281: the Lite manual', () => {
  const manual = path.join(repo, 'docs', 'manual');
  const liteDir = path.join(manual, 'lite');
  const guides = fs.readdirSync(liteDir).filter((name) => name.endsWith('.md'));

  test('has its contents page and the three guides, and the manual README links to them', () => {
    expect(guides.sort()).toEqual(['01-user-guide.md', '02-admin-guide.md', '03-api-differences.md', 'index.md']);
    const readme = fs.readFileSync(path.join(manual, 'README.md'), 'utf8');
    for (const name of guides) {
      expect(readme).toContain(`./lite/${name}`);
    }
  });

  test.each(guides)('%s: every relative link opens a file inside the manual', (name) => {
    const text = fs.readFileSync(path.join(liteDir, name), 'utf8');
    const links = [...text.matchAll(/\]\(([^)\s]+)\)/g)].map((m) => m[1]);
    const broken = links
      .filter((link) => !/^[a-z]+:/i.test(link) && !link.startsWith('#'))
      .filter((link) => {
        const target = path.resolve(liteDir, link.split('#')[0]);
        // The site build refuses a link that leaves docs/manual, so that counts as broken too.
        return !target.startsWith(manual + path.sep) || !fs.existsSync(target);
      });
    expect(broken).toEqual([]);
  });

  test.each(guides)('%s follows the manual writing rules (no em dash, no en dash)', (name) => {
    const text = fs.readFileSync(path.join(liteDir, name), 'utf8');
    expect(text).not.toMatch(/[\u2013\u2014]/);
  });
});
