import { execFileSync } from 'node:child_process';
import { readdirSync, readFileSync } from 'node:fs';
import { basename, join } from 'node:path';

const tap = { owner: 'hu553in', repo: 'homebrew-tap' };
const repositoryNameWithOwner = `${tap.owner}/${tap.repo}`;

function readProposal(file) {
  const name = basename(file, '.json');
  const { base, version, title, body, casks, formulae } = JSON.parse(readFileSync(file, 'utf8'));
  const files = casks ?? formulae;
  if (
    (casks !== undefined && formulae !== undefined) ||
    !files ||
    typeof files !== 'object' ||
    Array.isArray(files) ||
    !Object.hasOwn(files, name) ||
    Object.keys(files).length !== 1
  ) {
    throw new Error(`Expected one update for ${name}`);
  }
  if (
    ![version, title, files[name]].every(value => typeof value === 'string' && value.trim()) ||
    typeof body !== 'string' ||
    (base !== undefined && typeof base !== 'string')
  ) {
    throw new Error(`Invalid Homebrew proposal for ${name}`);
  }
  const path = `${casks ? 'Casks' : 'Formula'}/${name}.rb`;
  const arch = casks && title.match(/ \((arm|intel) only\)$/u)?.[1];
  const branchName = `bump-${name}-${version.replaceAll(/[,:]/gu, '-')}${arch ? `-${arch}-only` : ''}`;
  return { base, branchName, name, arch, body, path, text: files[name], version };
}

function updateTitle({ name, version, arch }, added) {
  const action = added ? `feat: add ${name}` : `chore: bump ${name} to`;
  return `${action} ${version}${arch ? ` (${arch} only)` : ''}`;
}

async function commitUpdate(github, { main, title }, { branchName, path, text }) {
  const contents = Buffer.from(text).toString('base64');
  const { createCommitOnBranch } = await github.graphql(
    `mutation($input: CreateCommitOnBranchInput!) {
      createCommitOnBranch(input: $input) { commit { oid signature { isValid } } }
    }`,
    {
      input: {
        branch: { repositoryNameWithOwner, branchName },
        expectedHeadOid: main,
        message: { headline: title },
        fileChanges: { additions: [{ path, contents }] },
      },
    }
  );
  return createCommitOnBranch.commit;
}

async function readBranchState(github, proposal, open) {
  const { base, branchName, path, text } = proposal;
  const ref = `refs/heads/${branchName}`;
  const { repository } = await github.graphql(
    `query($repo: String!, $owner: String!, $ref: String!, $current: String!, $proposed: String!) {
      repository(owner: $owner, name: $repo) {
        main: ref(qualifiedName: "refs/heads/main") { target { oid } }
        head: ref(qualifiedName: $ref) { target { oid ... on Commit { signature { isValid } } } }
        current: object(expression: $current) { ... on Blob { text } }
        proposed: object(expression: $proposed) { ... on Blob { text } }
      }
    }`,
    { ...tap, ref, current: `refs/heads/main:${path}`, proposed: `${ref}:${path}` }
  );
  const merged = repository.current?.text === text;
  const main = repository.main.target.oid;
  const head = repository.head?.target;
  const stale = base !== undefined && base !== main;
  if (head && head.oid !== main && (open || !merged)) {
    const { data } = await github.rest.repos.compareCommitsWithBasehead({
      ...tap,
      basehead: `${main}...${head.oid}`,
    });
    const empty = data.ahead_by === 0 && data.merge_base_commit.sha === head.oid;
    if (!empty) {
      if (!head.signature?.isValid || repository.proposed?.text !== text) {
        throw new Error(`Refusing to overwrite ${branchName}: unsigned or different update`);
      }
      if (
        data.ahead_by !== 1 ||
        data.commits[0].parents.length !== 1 ||
        data.files.length !== 1 ||
        data.files[0].filename !== path ||
        !['added', 'modified'].includes(data.files[0].status)
      ) {
        throw new Error(`Unexpected changes on ${branchName}`);
      }
      if (!merged && (open || !stale)) {
        return { commit: head.oid, title: updateTitle(proposal, data.files[0].status === 'added') };
      }
    }
  }
  if (merged) return { merged: true };
  if (stale) {
    throw new Error(`Stale Homebrew proposal for ${path}. Rerun against the latest main.`);
  }
  const title = updateTitle(proposal, !repository.current);
  return { main, head: head?.oid, needsRef: head?.oid !== main, title };
}

async function ensureCommit(github, proposal, open) {
  const { branchName } = proposal;
  let state = await readBranchState(github, proposal, open);
  if (state.needsRef) {
    const ref = `heads/${branchName}`;
    try {
      if (state.head) {
        await github.rest.git.updateRef({ ...tap, ref, sha: state.main, force: false });
      } else {
        await github.rest.git.createRef({ ...tap, ref: `refs/${ref}`, sha: state.main });
      }
    } catch (error) {
      if (error.status !== 409 && error.status !== 422) throw error;
      state = await readBranchState(github, proposal, open);
      if (state.needsRef) throw error;
    }
  }
  if (state.merged || state.commit) return state;

  let commit;
  try {
    commit = await commitUpdate(github, state, proposal);
  } catch (error) {
    const observed = await readBranchState(github, proposal, open);
    if (!observed.merged && !observed.commit) throw error;
    return observed;
  }
  if (!commit?.oid || !commit.signature?.isValid) {
    throw new Error(`GitHub did not verify the commit on ${branchName}`);
  }
  return { commit: commit.oid, title: state.title };
}

async function openBump(github, pulls, proposal) {
  const { branchName, body } = proposal;
  const open = pulls.has(branchName);
  const { commit: oid, title } = await ensureCommit(github, proposal, open);
  if (!oid || open) return;

  let pull;
  try {
    const request = { ...tap, base: 'main', head: branchName, title, body };
    pull = (await github.rest.pulls.create(request)).data;
  } catch (error) {
    if (error.status !== 409 && error.status !== 422) throw error;
    pull = (await listPulls(github)).get(branchName);
    if (!pull) {
      if ((await readBranchState(github, proposal, false)).merged) return;
      throw error;
    }
  }
  if (pull.head.sha !== oid) throw new Error(`Pull request head changed for ${branchName}`);
  pulls.set(branchName, pull);
}

async function listPulls(github) {
  const open = await github.paginate(github.rest.pulls.list, {
    ...tap,
    state: 'open',
    base: 'main',
  });
  const pulls = new Map();
  for (const pr of open) {
    if (pr.head.repo?.full_name === repositoryNameWithOwner && pr.head.ref.startsWith('bump-')) {
      pulls.set(pr.head.ref, pr);
    }
  }
  return pulls;
}

function coversRelease(version, release) {
  return (
    /^\d+\.\d+\.\d+$/u.test(version) && version.localeCompare(release, 'en', { numeric: true }) >= 0
  );
}

function checkSkippedCask(cask, release, pulls) {
  const info = execFileSync('brew', ['info', '--cask', '--json=v2', cask], { encoding: 'utf8' });
  if (coversRelease(JSON.parse(info).casks[0].version, release)) return;

  const prefix = `bump-${basename(cask)}-`;
  for (const branch of pulls.keys()) {
    if (!branch.startsWith(prefix)) continue;
    const version = branch.slice(prefix.length).replace(/-(?:arm|intel)-only$/u, '');
    if (coversRelease(version, release)) return;
  }
  throw new Error(`Missing Homebrew update for ${cask} v${release} or newer`);
}

export async function publish(github, core, directory, cask) {
  const pulls = await listPulls(github);
  const release = cask && process.env.GITHUB_REF?.match(/^refs\/tags\/v(\d+\.\d+\.\d+)$/u)?.[1];
  const caskName = release && basename(cask);
  const caskPath = release && `Casks/${caskName}.rb`;
  let invalidCask = false;
  const proposals = [];
  for (const file of readdirSync(directory, { recursive: true })) {
    if (!file.endsWith('.json')) continue;
    try {
      proposals.push({ file, ...readProposal(join(directory, file)) });
    } catch (error) {
      if (basename(file, '.json') === caskName) invalidCask = true;
      core.setFailed(`${file}: ${error.message}`);
    }
  }

  if (release && !invalidCask && !proposals.some(proposal => proposal.path === caskPath)) {
    checkSkippedCask(cask, release, pulls);
  }

  await Promise.all(
    proposals.map(async proposal => {
      try {
        if (proposal.path === caskPath && !coversRelease(proposal.version, release)) {
          throw new Error(`Proposed ${proposal.version} is behind v${release}`);
        }
        await openBump(github, pulls, proposal);
      } catch (error) {
        core.setFailed(`${proposal.file}: ${error.message}`);
      }
    })
  );

  const unassigned = [...pulls.values()].filter(
    pr => !pr.assignees.some(user => user.login === tap.owner)
  );
  await Promise.all(
    unassigned.map(({ number }) =>
      github.rest.issues.addAssignees({ ...tap, issue_number: number, assignees: [tap.owner] })
    )
  );
}
