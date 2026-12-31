import assert from 'node:assert/strict';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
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
