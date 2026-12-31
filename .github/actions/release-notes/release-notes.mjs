import { execFileSync } from 'node:child_process';
import { appendFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { env } from 'node:process';

const repository = `${env.GITHUB_SERVER_URL ?? 'https://github.com'}/${env.GITHUB_REPOSITORY}`;
const versionTag =
  /^v(\d+\.\d+\.\d+)(?:-([\dA-Za-z-]+(?:\.[\dA-Za-z-]+)*))?(?:\+[\dA-Za-z-]+(?:\.[\dA-Za-z-]+)*)?$/u;
const execOptions = { encoding: 'utf8', maxBuffer: Number.POSITIVE_INFINITY };

function git(...args) {
  return execFileSync('git', args, execOptions);
}

function versionTags(filter) {
  const tags = git('tag', filter, 'HEAD', '--list', 'v*.*.*');
  return tags.split('\n').filter(tag => {
    const match = versionTag.exec(tag);
    if (!match) return false;
    const [, version, prerelease = ''] = match;
    return ![...version.split('.'), ...prerelease.split('.')].some(part => /^0\d+$/u.test(part));
  });
}

function inlineCode(text) {
  let fence = '`';
  for (const [run] of text.matchAll(/`+/gu)) {
    if (run.length >= fence.length) fence = run + '`';
  }
  const padding = text.startsWith('`') || text.endsWith('`') ? ' ' : '';
  return `${fence}${padding}${text}${padding}${fence}`;
}

if (git('rev-parse', '--is-shallow-repository').trim() === 'true') {
  throw new Error('Release notes require a full checkout (fetch-depth: 0).');
}

const atHead = versionTags('--points-at');
const tag = env.INPUT_TAG || (env.GITHUB_REF_TYPE === 'tag' ? env.GITHUB_REF_NAME : atHead[0]);
if (tag && !atHead.includes(tag)) {
  throw new Error('Expected a valid vMAJOR.MINOR.PATCH release tag pointing at HEAD.');
}

const matches = versionTags('--merged')
  .filter(name => name !== tag)
  .map(name => `--match=${name}`);
const previous =
  matches.length > 0 ? git('describe', '--tags', '--abbrev=0', ...matches).trim() : undefined;
const head = git('rev-parse', 'HEAD').trim();
const range = previous ? `refs/tags/${previous}..${head}` : head;
const commits = git('log', '-z', '--format=%H%n%h%n%s', range, '--').split('\0').filter(Boolean);
if (tag && git('log', '-1', '--format=%B', head, '--').trimEnd() === `chore(release): ${tag}`) {
  commits.shift();
}
if (commits.length === 0) throw new Error('No changes to include in the release notes.');

const context = execFileSync(
  'git-cliff',
  ['--offline', '--no-exec', '-c', 'unconventional', '--context', '--tag-pattern=^$', '--', range],
  execOptions
);
const groups = new Map(
  JSON.parse(context).flatMap(release => release.commits.map(({ id, group }) => [id, group]))
);
const entries = commits.map(commit => commit.split('\n'));
const sections = Object.groupBy(entries, ([sha]) => groups.get(sha) || 'Other (unconventional)');
const changes = Object.keys(sections)
  .toSorted()
  .map(name => {
    const items = sections[name].map(([sha, short, subject]) => {
      const commitLink = `[${short}](${repository}/commit/${sha})`;
      return subject ? `- ${inlineCode(subject)} (${commitLink})` : `- ${commitLink}`;
    });
    return `### ${name}\n\n${items.join('\n')}`;
  });

const target = tag || head;
const link = previous ? `compare/${previous}...${target}` : `commits/${target}`;
const heading = `## [${tag ? tag.slice(1) : 'Unreleased'}](${repository}/${link})`;
const changelog = join(env.RUNNER_TEMP, 'release-notes.md');
writeFileSync(changelog, `${heading}\n\n${changes.join('\n\n')}\n`);
appendFileSync(env.GITHUB_OUTPUT, `changelog=${changelog}\n`);
