import assert from 'node:assert/strict';
import { chmodSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, join } from 'node:path';
import test from 'node:test';

import { publish } from '../.github/actions/publish-homebrew/publish.mjs';

for (const [name, version, title, current, expected] of [
  ['garrote', 'v0.1.0', 'chore: bump garrote to v0.1.0', null, 'feat: add garrote v0.1.0'],
  ['garrote', 'v0.2.0', 'chore: bump garrote to v0.2.0', 'old', 'chore: bump garrote to v0.2.0'],
  ['gitidk', '0.1.1', 'gitidk 0.1.1 (arm only)', 'old', 'chore: bump gitidk to 0.1.1 (arm only)'],
]) {
  test(expected, async t => {
    const directory = mkdtempSync(join(tmpdir(), 'proposals-'));
    t.after(() => rmSync(directory, { recursive: true, force: true }));
    const kind = name === 'garrote' ? 'formulae' : 'casks';
    const proposal = { version, title, body: '', [kind]: { [name]: 'new' } };
    writeFileSync(join(directory, `${name}.json`), JSON.stringify(proposal));

    const titles = [];
    const github = {
      paginate: () => [],
      graphql: (_, { input }) => {
        if (input) {
          titles.push(input.message.headline);
          return {
            createCommitOnBranch: { commit: { oid: 'signed', signature: { isValid: true } } },
          };
        }
        const main = { target: { oid: 'base' } };
        return { repository: { main, head: main, current: current && { text: current } } };
      },
      rest: {
        pulls: {
          create: request => {
            titles.push(request.title);
            return { data: { head: { sha: 'signed' }, assignees: [{ login: 'hu553in' }] } };
          },
        },
      },
    };
    await publish(github, { setFailed: assert.fail }, directory);
    assert.deepEqual(titles, [expected, expected]);
  });
}

function openPullGithub(branch) {
  return {
    paginate: () => [
      {
        assignees: [{ login: 'hu553in' }],
        head: { repo: { full_name: 'hu553in/homebrew-tap' }, ref: branch },
      },
    ],
    rest: { pulls: { list: () => {} } },
  };
}

test('skipped arch-only cask accepts matching open bump PR and rejects older ones', async t => {
  const directory = mkdtempSync(join(tmpdir(), 'proposals-'));
  const binDir = mkdtempSync(join(tmpdir(), 'fake-brew-'));
  const prevPath = process.env.PATH;
  const prevRef = process.env.GITHUB_REF;
  t.after(() => {
    process.env.PATH = prevPath;
    if (prevRef === undefined) delete process.env.GITHUB_REF;
    else process.env.GITHUB_REF = prevRef;
    rmSync(directory, { recursive: true, force: true });
    rmSync(binDir, { recursive: true, force: true });
  });

  const fakeBrew = join(binDir, 'brew');
  writeFileSync(fakeBrew, '#!/bin/sh\nprintf \'{"casks":[{"version":"0.1.1"}]}\'\n');
  chmodSync(fakeBrew, 0o755);
  process.env.PATH = `${binDir}${delimiter}${prevPath ?? ''}`;
  process.env.GITHUB_REF = 'refs/tags/v0.1.2';

  await publish(
    openPullGithub('bump-gitidk-0.1.2-arm-only'),
    { setFailed: assert.fail },
    directory,
    'hu553in/tap/gitidk'
  );
  await publish(
    openPullGithub('bump-gitidk-0.1.3-intel-only'),
    { setFailed: assert.fail },
    directory,
    'hu553in/tap/gitidk'
  );
  await assert.rejects(
    publish(
      openPullGithub('bump-gitidk-0.1.1-arm-only'),
      { setFailed: assert.fail },
      directory,
      'hu553in/tap/gitidk'
    ),
    /Missing Homebrew update for hu553in\/tap\/gitidk v0\.1\.2 or newer/u
  );
});
