// Shared CLI presentation and argument handling: a subset of kno-hub/kits/lib/cli.mjs v1.1.0, copied
// verbatim so remind runs without a kno-hub checkout (this repo is public). Refresh by copying the same
// functions again; don't edit them here. Not included: boards, tables, version check, kit upgrade.
import { realpathSync as cliRealpathSync } from 'node:fs'
import { resolve as cliResolve } from 'node:path'
import { fileURLToPath as cliFileURLToPath } from 'node:url'

export function isDirectExecution(url, entry = process.argv[1]) {
  if (!entry) return false
  try { return cliRealpathSync(cliResolve(entry)) === cliFileURLToPath(url) }
  catch { return false }
}
const CLI_SGR = {
  bold: '1', dim: '2', red: '31', green: '32', yellow: '33', blue: '34', magenta: '35', cyan: '36', grey: '38;5;246', white: '97',
  mred: '38;5;167', mgreen: '38;5;71', myellow: '38;5;178', mblue: '38;5;69', mmagenta: '38;5;133', mcyan: '38;5;37',
  bred: '91', bgreen: '92', byellow: '93', bblue: '94', bmagenta: '95', bcyan: '96',
}
export const painter = (on) => (style, text) => on && text
  ? `\x1b[${[...new Set([].concat(style))].map((k) => CLI_SGR[k] || k).join(';')}m${text}\x1b[0m` : text
export const bright = (c) => c === 'grey' ? 'white' : `b${c}`
export const mid = (c) => c === 'grey' ? 'grey' : `m${c}`
export const stripAnsi = (s) => String(s).replace(/\x1b\[[\d;]*m/g, '')
export const cut = (s, n) => n <= 0 ? '' : s.length <= n ? s : `${s.slice(0, n - 1)}~`
export const fit = (s, n) => cut(s, n).padEnd(Math.max(0, n))

/** Wrap before painting; mark omitted content on the final line. */
export function wrapText(text, width, maxLines = Infinity) {
  width = Math.max(1, Math.floor(width) || 1)
  maxLines = Math.max(1, maxLines)
  const lines = []
  let cur = ''
  for (let w of String(text).split(/\s+/).filter(Boolean)) {
    while (w.length > width) {
      if (cur) { lines.push(cur); cur = '' }
      lines.push(w.slice(0, width))
      w = w.slice(width)
    }
    if (cur && cur.length + 1 + w.length > width) { lines.push(cur); cur = w }
    else cur = cur ? `${cur} ${w}` : w
  }
  if (cur) lines.push(cur)
  if (lines.length <= maxLines) return lines.length ? lines : ['']
  return [...lines.slice(0, maxLines - 1), cut(lines.slice(maxLines - 1).join(' '), width)]
}

export function createHelp({ width = 88, color = false, commands = [] } = {}) {
  const requestedCols = Math.max(1, Math.min(96, Math.floor(width) || 88))
  const narrow = requestedCols < 40
  const cols = Math.max(40, requestedCols)
  const paint = painter(color && !narrow)
  const out = []
  let headingIndex = -1
  const words = new Set(commands)
  const syntax = (value) => value.replace(/(--[\w-]+|<[^>]+>|\b[\w-]+\b)/g,
    (t) => t.startsWith('--') ? paint('yellow', t) : t.startsWith('<') ? paint('grey', t) : words.has(t) ? paint(['bold', 'cyan'], t) : t)
  const text = (value, indent = 4) => {
    for (const line of wrapText(value, cols - indent)) out.push(' '.repeat(indent) + line)
  }
  const section = (title) => {
    out.push('', `  ${paint(['bold', 'magenta'], title.toUpperCase())}${narrow ? '' : ` ${paint('grey', '─'.repeat(Math.max(0, cols - title.length - 3)))}`}`)
    headingIndex = out.length - 1
  }
  const command = (value, description) => {
    if (out.length - 1 !== headingIndex) out.push('')
    for (const [i, line] of wrapText(value, cols - 6).entries()) out.push(`${i ? '      ' : '  '}${syntax(line)}`)
    if (description) text(description)
  }
  const row = (label, description, style = label.startsWith('--') ? 'yellow' : 'grey') => {
    if (cols < 70 || label.length > 20) { for (const line of wrapText(label, cols - 4)) out.push(`    ${paint(style, line)}`); text(description, 6) }
    else {
      const lines = wrapText(description, cols - 26)
      out.push(`    ${paint(style, label)}${' '.repeat(Math.max(0, 20 - label.length))}  ${lines[0]}`)
      for (const line of lines.slice(1)) out.push(`                          ${line}`)
    }
  }
  const example = (value, description) => {
    for (const [i, line] of wrapText(value, cols - 6).entries()) out.push(`${i ? '      ' : `  ${paint('green', '›')} `}${syntax(line)}`)
    if (description) text(description)
  }
  const title = (name, version, summary, detail) => {
    out.push('', `  ${paint(['bold', 'cyan'], name.toUpperCase())} ${paint('grey', `v${version}`)}`)
    text(summary, 2)
    if (!narrow) out.push(`  ${paint('cyan', '━'.repeat(cols - 2))}`)
    if (detail) text(detail, 2)
  }
  const finish = () => (narrow ? out.flatMap((line) => {
    if (!line.trim()) return ['']
    const indent = Math.min(line.match(/^ */)[0].length, requestedCols - 1)
    return wrapText(line.trim(), requestedCols - indent).map((part) => ' '.repeat(indent) + part)
  }) : out).join('\n')
  return { out, cols, narrow, paint, syntax, text, section, command, row, example, title, finish }
}

export const terminalColor = (opt, stdout = process.stdout, env = process.env) => opt.color === 'never' ? false
  : opt.color === true || opt.color === 'always' ? true
  : opt['no-color'] ? false : Boolean(stdout.isTTY) && !env.NO_COLOR
export function terminalWidth(fallback = 88, stdout = process.stdout, env = process.env) {
  for (const value of [env.COLUMNS, stdout.columns, fallback]) {
    const width = Number(value)
    if (Number.isFinite(width) && width >= 1) return Math.floor(width)
  }
  return 88
}
/** Schemas supply only domain options; common color/help/version flags are always available. */
export function parseOptions(argv, { booleans = [], values = [], custom = {}, helpFirst = true } = {}) {
  const optionArgs = argv.slice(0, argv.includes('--') ? argv.indexOf('--') : argv.length)
  if (helpFirst && (optionArgs.includes('--help') || optionArgs.includes('-h'))) {
    argv = optionArgs.filter((a) => a === '--help' || a === '-h' || a === '--color' || a.startsWith('--color=') || a === '--no-color')
  }
  const pos = [], opt = {}
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]
    if (a === '--') { pos.push(...argv.slice(i + 1)); break }
    if (!a.startsWith('--')) {
      if (a === '-v') { opt.version = true; continue }
      if (a === '-h') { opt.help = true; continue }
      pos.push(a); continue
    }
    const equal = a.indexOf('=')
    const k = a.slice(2, equal < 0 ? undefined : equal)
    const value = equal < 0 ? undefined : a.slice(equal + 1)
    if (k === 'color') {
      if (value !== undefined && !['always', 'never', 'auto'].includes(value)) throw new Error('--color must be always, never or auto; use --color=<mode>')
      opt.color = value ?? 'always'
    } else if (['help', 'version', 'no-color', ...booleans].includes(k)) {
      if (value !== undefined) throw new Error(`--${k} does not take a value`)
      opt[k] = true
    } else if (Object.hasOwn(custom, k)) {
      const parsed = custom[k](value, argv, i, opt)
      opt[k] = parsed.value
      i = parsed.index
    } else if (values.includes(k)) {
      if (value === undefined && (!argv[i + 1] || ['-h', '-v'].includes(argv[i + 1]) || argv[i + 1].startsWith('--'))) throw new Error(`--${k} requires a value`)
      opt[k] = value ?? argv[++i]
    } else throw new Error(`unknown option "${a}"`)
  }
  return { pos, opt }
}


export function isVersionRequest(cmd, opt = {}) {
  return cmd === 'version' || Boolean(opt.version)
}

export function isHelpRequest(cmd, opt = {}) {
  if (isVersionRequest(cmd, opt)) return false
  return !cmd || cmd === 'help' || Boolean(opt.help)
}
