// Run: node --test tests/remind/
import { test, after } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdtempSync, mkdirSync, readdirSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { stripVTControlCharacters } from 'node:util'
import { renderHelp, VERSION } from '../../agent-skills/remind/scripts/remind.mjs'

const script = fileURLToPath(new URL('../../agent-skills/remind/scripts/remind.mjs', import.meta.url))
const skill = fileURLToPath(new URL('../../agent-skills/remind', import.meta.url))
const launcher = fileURLToPath(new URL('../../common/.local/bin/remind', import.meta.url))
const temp = mkdtempSync(join(tmpdir(), 'remind-test-'))
after(() => rmSync(temp, { recursive: true, force: true }))
let cases = 0
// Each run gets an empty folder as both HOME and cwd, so nothing reaches the real ~/.config/remind.
const sandbox = () => { const dir = join(temp, String(++cases)); mkdirSync(dir); return dir }
const cli = (args, { cwd = sandbox(), env = {}, run = [process.execPath, script] } = {}) => spawnSync(run[0], [...run.slice(1), ...args], {
  cwd, encoding: 'utf8', env: { ...process.env, HOME: cwd, NO_COLOR: '', COLUMNS: '88', ...env },
})

test('importing the script runs nothing', () => {
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', `await import(${JSON.stringify(new URL('../../agent-skills/remind/scripts/remind.mjs', import.meta.url).href)})`], { encoding: 'utf8' })
  assert.equal(result.status, 0, result.stderr)
  assert.equal(result.stdout, '')
})

for (const args of [[], ['help'], ['--help'], ['-h'], ['new', '--help'], ['push', '-h'], ['--agent', 'codex', 'help']]) {
  test(`help ${JSON.stringify(args)} prints the help and changes no files`, () => {
    const cwd = sandbox()
    const result = cli(args, { cwd })
    assert.equal(result.status, 0, result.stderr)
    assert.equal(result.stdout, `${renderHelp({ width: 88 })}\n`)
    assert.deepEqual(readdirSync(cwd), [])
  })
}

for (const width of [1, 20, 39, 40, 70, 88, 96, 120]) {
  test(`help: plain and colored text agree and fit ${width} columns`, () => {
    const plain = renderHelp({ width })
    const colored = renderHelp({ width, color: true })
    assert.equal(stripVTControlCharacters(colored), plain)
    for (const line of plain.split('\n')) assert.ok(line.length <= Math.min(width, 96), `line exceeds ${width} columns: ${line}`)
    if (width < 40) assert.doesNotMatch(colored, /\x1b|[━─]/)
    else assert.match(colored, /\x1b\[/)
  })
}

test('help follows COLUMNS and is plain when piped unless color is forced', () => {
  assert.equal(cli(['help'], { env: { COLUMNS: '50' } }).stdout, `${renderHelp({ width: 50 })}\n`)
  assert.equal(cli(['help', '--color'], { env: { COLUMNS: '50' } }).stdout, `${renderHelp({ width: 50, color: true })}\n`)
})

test('help lists every command before the reference and documents every option', () => {
  const help = renderHelp()
  for (const command of ['auth', 'new', 'push', 'show', 'list', 'sync', 'done', 'cancel', 'version', 'help']) assert.ok(help.includes(`remind ${command}`), command)
  for (const flag of ['client', 'due', 'time', 'duration', 'source', 'no-calendar', 'all', 'reason', 'agent', 'color', 'no-color']) assert.ok(help.includes(`--${flag}`), flag)
  assert.ok(help.indexOf('COMMANDS') < help.indexOf('USAGE'))
})

test('version aliases print the version', () => {
  for (const args of [['version'], ['--version'], ['-v'], ['help', '-v']]) assert.equal(cli(args).stdout, `remind ${VERSION}\n`, JSON.stringify(args))
})

test('bad usage fails with a remind: message and changes no files', () => {
  for (const args of [['--bogus'], ['bogus'], ['new', '--due'], ['new', 'x', '--source'], ['help', '--color=wrong'], ['push'], ['show', 'A-1', 'B-2'], ['list', 'extra']]) {
    const cwd = sandbox()
    const result = cli(args, { cwd })
    assert.equal(result.status, 1, JSON.stringify(args))
    assert.match(result.stderr, /^remind: /, JSON.stringify(args))
    assert.deepEqual(readdirSync(cwd), [], JSON.stringify(args))
  }
})

test('runs through the symlinks install.sh and stow create', () => {
  const dir = sandbox()
  symlinkSync(skill, join(dir, 'skill'))
  symlinkSync(launcher, join(dir, 'remind'))
  for (const run of [[process.execPath, join(dir, 'skill', 'scripts', 'remind.mjs')], ['sh', join(dir, 'remind')]]) {
    const result = cli(['version'], { run })
    assert.equal(result.status, 0, result.stderr)
    assert.equal(result.stdout, `remind ${VERSION}\n`, run.join(' '))
  }
})

test('new: options may precede the command, --source repeats, an unquoted title is joined', () => {
  const cwd = sandbox()
  assert.equal(spawnSync('git', ['init', '-q', cwd]).status, 0)
  const result = cli(['--agent', 'codex', 'new', 'Review', 'launch', '--due', '2026-12-15', '--source', 'one.md', '--source=two.md'], { cwd })
  assert.equal(result.status, 0, result.stderr)
  const reminder = readdirSync(join(cwd, 'reminders')).find((f) => f.endsWith('.md'))
  const text = readFileSync(join(cwd, 'reminders', reminder), 'utf8')
  assert.match(text, /^title: Review launch$/m)
  assert.match(text, /^updated_by: codex$/m)
  assert.match(text, /^sources: \[one\.md, two\.md\]$/m)
})

test('new: a value that starts with a YAML indicator such as @ is written quoted', () => {
  const cwd = sandbox()
  assert.equal(spawnSync('git', ['init', '-q', cwd]).status, 0)
  assert.equal(cli(['new', 'Quote check', '--due', '2026-12-15', '--source', '@default'], { cwd }).status, 0)
  assert.match(readFileSync(join(cwd, 'reminders', readdirSync(join(cwd, 'reminders')).find((f) => f.endsWith('.md'))), 'utf8'), /^sources: \['@default'\]$/m)
})

test('new: a worktree cut before config.json existed keeps the repo code and numbers past main', () => {
  const cwd = sandbox()
  const git = (...args) => spawnSync('git', ['-C', cwd, '-c', 'user.name=t', '-c', 'user.email=t@example.com', ...args], { encoding: 'utf8' })
  assert.equal(git('init', '-q', '-b', 'main').status, 0)
  assert.equal(git('commit', '-q', '--allow-empty', '-m', 'before reminders').status, 0)
  mkdirSync(join(cwd, 'reminders'))
  writeFileSync(join(cwd, 'reminders', 'config.json'), '{"code":"WT","list":"Worktrees"}\n')
  writeFileSync(join(cwd, 'reminders', 'WT-4.md'), '---\nid: WT-4\n---\n')
  git('add', '-A'); assert.equal(git('commit', '-q', '-m', 'add reminders').status, 0)
  const tree = join(cwd, '.worktrees', 'old')
  assert.equal(git('worktree', 'add', '-q', '--detach', tree, 'HEAD~1').status, 0)
  const result = cli(['new', 'From a worktree', '--due', '2026-12-15'], { cwd: tree, env: { HOME: cwd } })
  assert.equal(result.status, 0, result.stderr)
  assert.match(result.stdout, /^WT-5\t/)
  assert.equal(readdirSync(join(tree, 'reminders')).includes('config.json'), false)
})
