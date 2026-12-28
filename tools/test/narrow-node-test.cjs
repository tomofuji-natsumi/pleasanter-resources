// Called from run-tests.bat when TEST_FILTER is set.
// usage: node narrow-node-test.cjs <npm|pnpm> <junit output file>
// Runs "node --test" with the flags of package.json's "test" script, but with TEST_FILTER
// instead of its fixed paths (and pretest / posttest for npm).
// Exit: 100 = cannot narrow safely (the caller runs the script as usual). Otherwise the test result.
'use strict';
const fs = require('fs');
const { spawnSync } = require('child_process');

const FALLBACK = 100;
// Flags that take no value. Other flags are kept only in the --name=value form,
// because "--name value" cannot be told apart from a flag followed by a path.
const NO_VALUE = ['--experimental-test-coverage', '--experimental-strip-types', '--test-only',
  '--test-force-exit', '--no-warnings', '--enable-source-maps'];

function parse(script) {
  const m = /^node\s+--test(\s+.*)?$/.exec(script || '');
  if (!m || /[&|;<>`$%^]/.test(script)) return null;
  const flags = [];
  for (const raw of (m[1] || '').split(/\s+/).filter(Boolean)) {
    const token = raw.replace(/^(["'])(.*)\1$/, '$2');
    if (/["']/.test(token)) return null;
    if (!token.startsWith('-')) continue; // a fixed path: replaced by TEST_FILTER
    if (token.startsWith('--test-reporter')) return null; // would clash with the report reporters
    if (!NO_VALUE.includes(token) && !/^--[\w-]+=./.test(token)) return null;
    flags.push(token);
  }
  return flags;
}

function main() {
  const [pm, junit] = process.argv.slice(2);
  const filter = process.env.TEST_FILTER;
  let scripts;
  try {
    scripts = JSON.parse(fs.readFileSync('package.json', 'utf8').replace(/^\uFEFF/, '')).scripts || {};
  } catch {
    return FALLBACK;
  }
  const flags = parse(scripts.test);
  if (!flags || !filter || filter.startsWith('-')) return FALLBACK;
  // pnpm runs pre/post scripts only with some settings, so leave that to pnpm itself.
  if (pm !== 'npm' && (scripts.pretest || scripts.posttest)) return FALLBACK;

  const hook = (name) => scripts[name]
    ? spawnSync(`npm run ${name}`, { shell: true, stdio: 'inherit' }).status
    : 0;
  console.log('[run-tests] node --test (fixed paths replaced by TEST_FILTER)');
  if (hook('pretest') !== 0) return 1;
  const run = spawnSync(process.execPath, ['--test', ...flags,
    '--test-reporter=spec', '--test-reporter-destination=stdout',
    '--test-reporter=junit', `--test-reporter-destination=${junit}`, filter], { stdio: 'inherit' });
  if (run.status !== 0) return 1;
  return hook('posttest') === 0 ? 0 : 1;
}

process.exitCode = main();
