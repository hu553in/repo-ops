import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import test from 'node:test';

const script = resolve('.github/actions/release-notes/release-notes.mjs');

function repository(t) {
  const cwd = mkdtempSync(join(tmpdir(), 'release-notes-'));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  const env = {
    PATH: process.env.PATH,
    GIT_CONFIG_GLOBAL: '/dev/null',
    GIT_CONFIG_NOSYSTEM: '1',
    GITHUB_REPOSITORY: 'owner/project',
    GITHUB_OUTPUT: join(cwd, 'output'),
    RUNNER_TEMP: cwd,
  };
  const options = { cwd, env, encoding: 'utf8', stdio: 'pipe' };
  const git = (...args) => execFileSync('git', args, options).trim();
  git('init');
  git('config', 'user.name', 'Test');
  git('config', 'user.email', 'test@example.org');
  const tree = git('mktree');
  const commit = (subject, ...parents) =>
    git('commit-tree', tree, '-m', subject, ...parents.flatMap(parent => ['-p', parent]));
  const first = commit('chore: update dependencies');
  git('update-ref', 'HEAD', first);
  git('tag', '-a', 'v1.0.0', '-m', 'v1.0.0');

  function generate(input) {
    execFileSync(process.execPath, [script], { ...options, env: { ...env, ...input } });
    const changelog = join(cwd, 'release-notes.md');
    assert.equal(readFileSync(env.GITHUB_OUTPUT, 'utf8'), `changelog=${changelog}\n`);
    return readFileSync(changelog, 'utf8');
  }
  return { git, commit, first, generate };
}

test('a first tag on a single chore includes the tagged commit', t => {
  const { first, generate } = repository(t);
  const initial = generate({ GITHUB_REF_TYPE: 'tag', GITHUB_REF_NAME: 'v1.0.0' });
  assert.ok(initial.includes('https://github.com/owner/project/commits/v1.0.0'));
  assert.ok(initial.includes('chore: update dependencies'));
  assert.ok(initial.includes(`/commit/${first})`));
});

test('a later tag keeps a release subject for a different version', t => {
  const { git, commit, first, generate } = repository(t);
  const tip = commit('chore(release): v1.0.1-rc.1', first);
  git('update-ref', 'HEAD', tip);
  git('tag', 'v1.0.1');
  const notes = generate({ INPUT_TAG: 'v1.0.1' });
  assert.ok(notes.includes(`/commit/${tip})`));
  assert.ok(!notes.includes(first));
});

test('keeps a final release commit that includes a body', t => {
  const { git, commit, first, generate } = repository(t);
  const tip = commit('chore(release): v1.0.1\n\nIncludes a manual fix.', first);
  git('update-ref', 'HEAD', tip);
  git('tag', 'v1.0.1');
  const notes = generate({ INPUT_TAG: 'v1.0.1' });
  assert.ok(notes.includes(`/commit/${tip})`));
});

test('renders only the commit subject and link for breaking commits', t => {
  const { git, commit, first, generate } = repository(t);
  const tip = commit('feat!: update endpoint\n\nBREAKING CHANGE: Drop v1.', first);
  git('update-ref', 'HEAD', tip);
  git('tag', 'v2.0.0');
  const short = git('rev-parse', '--short', tip);
  assert.equal(
    generate({ INPUT_TAG: 'v2.0.0' }),
    [
      '## [2.0.0](https://github.com/owner/project/compare/v1.0.0...v2.0.0)',
      '',
      '### Features',
      '',
      `- \`feat!: update endpoint\` ([${short}](https://github.com/owner/project/commit/${tip}))`,
      '',
    ].join('\n')
  );
});

test('a prerelease includes both merge parents and skips only the final bump', t => {
  const { git, commit, first, generate } = repository(t);
  const tag = 'v1.1.0-rc.1';
  const bump = `chore(release): ${tag}`;
  const prior = commit(bump, first);
  const docs = commit('docs: update usage', prior);
  const side = commit('docs: update usage', first);
  const fix = commit('fix: `[test](url)`\n\nBREAKING CHANGE: remove --old\nUse --new.', side);
  const merge = commit('Merge changes', docs, fix);
  const tip = commit(bump, merge);
  git('tag', 'v1', merge);
  git('update-ref', 'HEAD', tip);
  git('tag', tag);
  const notes = generate({ INPUT_TAG: tag });
  assert.deepEqual(notes.match(/^### .+$/gmu), [
    '### Bug Fixes',
    '### Documentation',
    '### Miscellaneous Tasks',
    '### Other (unconventional)',
  ]);
  const shas = [...notes.matchAll(/\/commit\/([a-f0-9]+)/gu)].map(match => match[1]);
  assert.deepEqual(shas.toSorted(), [prior, docs, side, fix, merge].toSorted());
  assert.ok(notes.includes('/compare/v1.0.0...v1.1.0-rc.1)'));
  assert.ok(!notes.includes('BREAKING CHANGE'));
  assert.ok(notes.includes('- `` fix: `[test](url)` `` ('));
});

test('keeps skipped and subjectless commits in Git order under Other (unconventional)', t => {
  const { git, commit, first, generate } = repository(t);
  const feature = commit('feat: add option', first);
  const empty = commit('', feature);
  const skipped = commit('chore(release): prepare for v1.1.0', empty);
  git('update-ref', 'HEAD', skipped);
  git('tag', 'v1.1.0');
  const featureShort = git('rev-parse', '--short', feature);
  const emptyShort = git('rev-parse', '--short', empty);
  const skippedShort = git('rev-parse', '--short', skipped);
  assert.equal(
    generate({ INPUT_TAG: 'v1.1.0' }),
    [
      '## [1.1.0](https://github.com/owner/project/compare/v1.0.0...v1.1.0)',
      '',
      '### Features',
      '',
      `- \`feat: add option\` ([${featureShort}](https://github.com/owner/project/commit/${feature}))`,
      '',
      '### Other (unconventional)',
      '',
      `- \`chore(release): prepare for v1.1.0\` ([${skippedShort}](https://github.com/owner/project/commit/${skipped}))`,
      `- [${emptyShort}](https://github.com/owner/project/commit/${empty})`,
      '',
    ].join('\n')
  );
});

test('rejects invalid and misplaced tags and releases without changes', t => {
  const { git, commit, first, generate } = repository(t);
  git('update-ref', 'HEAD', commit('chore(release): v1.1.0', first));
  git('tag', 'v1.1.0');
  git('tag', 'v1');
  assert.throws(() => generate({ INPUT_TAG: 'v1' }), /release tag/u);
  assert.throws(() => generate({ INPUT_TAG: 'v1.0.0' }), /HEAD/u);
  assert.throws(() => generate({ INPUT_TAG: 'v1.1.0' }), /No changes/u);
});
