/**
 * This oracle owns which issues a pull request body closes and which of its lines are rewritten, checked on what
 * `create-linked-pr.sh --link` links and on the body it leaves on GitHub. It owns `closing` in
 * `skills/create-pr/scripts/create-linked-pr.sh` and the use of its result.
 *
 * ```sh
 * create-linked-pr.sh --link 7   # body: Closes #5
 * // → #5 is linked
 * // → the line becomes "Related #5 (2 open sub-issues remain)", unlinked, when #5 has 2 open sub-issues
 * // → nothing is linked or rewritten when the line is inside a code block or an HTML comment
 * // → the same body and links when run again
 * ```
 *
 * Why is this example not a closing line?
 *
 *     ````md
 *     ```
 *     Closes #5
 *     ```
 *     ````
 *
 * The inner run of three backticks cannot close a block that four opened, so GitHub shows the whole text as code. A
 * script that flips a flag at every line of three backticks believes the example is outside, links #5, and the merge
 * closes an issue the author only quoted. A `~~~` inside a backtick block fails the other way round: the block seems
 * never to end, and a real closing line after it is neither linked nor guarded.
 *
 * Three parts decide a line. The block is open from an opening fence to the first fence of the same character that is
 * at least as long and has nothing after it, or to the end of the body. The comment is open from a line that starts
 * with `<!--` to the first line that holds `-->`, and neither opens inside the other. The parent is an issue with
 * open sub-issues.
 *
 * Linking: for every body, the linked issues are exactly those named by a closing line, alone on its line and outside
 * a block and a comment, that are not parents ("Lists issue numbers of closing lines outside code blocks and HTML
 * comments"). Parent guard: for every closing line outside both that names a parent, the line becomes Related with
 * the open count ("An issue with open sub-issues gets Related instead of Closes, naming how many remain, so a partial
 * PR never closes its parent"). Other lines: for every body, all remaining lines keep their text and order. Rerun:
 * for every body, a second run changes neither the body nor the links. Success: for every body whose issues exist,
 * the script exits 0.
 *
 * The model reads the lines and the open counts and applies the CommonMark rules for fences and comments, never the
 * script's awk program. The driver runs the real script twice against a fake `gh` that holds the body, the counts,
 * and the links, so the check compares what a person would find on GitHub after each run. That GitHub counts a
 * closing line by the fence rule was compared with its own renderer on 40 generated bodies on 2026-12-27, and by the
 * comment rule on 10 written ones on 2026-12-28, which all agreed.
 *
 * Limits: a closing keyword that shares its line with other text is not linked or guarded, although GitHub honors it;
 * the owner decided to keep that. The oracle does not cover a fence in a block quote, a fence, a comment, or a
 * closing line indented by four or more columns, a comment that starts inside a line and ends on another, blank lines
 * at the very end of a body, creating a pull request, a non-default base, or a failing GitHub.
 *
 * Laws and limits approved by maro114510 (GitHub maro114510) on 2026-12-27, and extended to HTML comments on
 * 2026-12-28.
 */
import { execFile } from 'node:child_process'
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { differs, oracleProperty, pass } from '@tanstack/oracles'
import fc from 'fast-check'
import { afterAll } from 'vitest'

const script = resolve(
  process.env.CLOSING_LINES_TARGET ?? '../skills/create-pr/scripts/create-linked-pr.sh',
)

// ---- Histories: one body, the open sub-issues of each issue it can name, and the links GitHub already made.

interface History {
  lines: ReadonlyArray<string>
  crlf: boolean
  /** Open sub-issues of #5 to #8, in order; above 0 makes the issue a parent. */
  open: readonly [number, number, number, number]
  /** Whether #5 to #8, in order, are already linked before the first run. */
  linked: readonly [boolean, boolean, boolean, boolean]
}

const fences = [
  '```', '```sh', '   ```', '````', '````md', '`````', '~~~', '~~~~', '  ~~~ text', '``` ', '``` a b', '~~~ a`b',
]
const closers = [
  'Closes #5', 'closes #6', 'FIXES #7', 'Resolved: #8', 'fix #5', '  close: #6', 'Closes #07', 'resolve   #8 ',
  'fixed #6', 'Closed #7',
]
const others = [
  '', 'text', '- item', '```x``` is code', '`~~~`', '``', '~~', 'This closes #5.', '- Closes #6', 'Closes #7, closes #8',
  'Related #5', 'Closes 5', 'Closes: thing #6', 'Discloses #7',
]
const comments = ['<!--', '<!-- note', '-->', '<!-- one line -->', '  <!--', 'end --> text', '`<!--` in a line']
const line = fc.oneof(
  { weight: 4, arbitrary: fc.constantFrom(...fences) },
  { weight: 4, arbitrary: fc.constantFrom(...closers) },
  { weight: 3, arbitrary: fc.constantFrom(...others) },
  { weight: 2, arbitrary: fc.constantFrom(...comments) },
)
const count = fc.integer({ min: 0, max: 12 })
const arbitrary: fc.Arbitrary<History> = fc.record({
  lines: fc.array(line, { minLength: 1, maxLength: 16 }),
  crlf: fc.boolean(),
  open: fc.tuple(count, count, count, count),
  linked: fc.tuple(fc.boolean(), fc.boolean(), fc.boolean(), fc.boolean()),
})

// ---- Model: the CommonMark fence and comment rules, then one decision per line.

const keywords = new Set(['close', 'closes', 'closed', 'fix', 'fixes', 'fixed', 'resolve', 'resolves', 'resolved'])

/** The issue a line closes when it holds a closing reference and nothing else. */
function closes(text: string): number | undefined {
  const words = text.trim().split(/\s+/)
  if (words.length !== 2) return undefined
  const [keyword, reference] = words
  if (!keywords.has(keyword.toLowerCase().replace(/:$/, ''))) return undefined
  return /^#\d+$/.test(reference) ? Number(reference.slice(1)) : undefined
}

const run = (text: string, mark: string) => {
  let n = 0
  while (text[n] === mark) n++
  return n
}

interface Expected {
  body: string[]
  linked: number[]
  added: number[]
  states: string[]
}

function model({ lines, crlf, open, linked }: History): Expected {
  let block: { mark: string; length: number } | undefined
  const states = new Set<string>(crlf ? ['crlf'] : [])
  const link = new Set<number>()
  let comment = false
  let strayFence = false
  const body = lines.map((text) => {
    const bare = text.trim()
    if (comment || (!block && bare.startsWith('<!--'))) {
      if (closes(text) !== undefined) states.add('closing line in a comment')
      if (comment && /^(`{3}|~{3})/.test(bare)) states.add('fence in a comment')
      comment = !text.includes('-->')
      return text
    }
    if (block && bare.startsWith('<!--')) states.add('comment mark in a block')
    const mark = bare[0]
    const length = mark === '`' || mark === '~' ? run(bare, mark) : 0
    const rest = bare.slice(length)
    if (block) {
      if (mark === block.mark && length >= block.length && rest === '') block = undefined
      else {
        if (length >= 3 && mark !== block.mark) { states.add('other marker inside a block'); strayFence = true }
        if (length >= 3 && mark === block.mark && length < block.length) { states.add('shorter fence inside a block'); strayFence = true }
        if (length >= 3 && mark === block.mark && rest !== '') { states.add('labelled fence inside a block'); strayFence = true }
        if (closes(text) !== undefined) states.add('example inside a block')
      }
      return text
    }
    if (length >= 3 && !(mark === '`' && rest.includes('`'))) {
      block = { mark, length }
      return text
    }
    if (length >= 3) { states.add('code span of three backticks'); strayFence = true }
    const issue = closes(text)
    if (issue === undefined) return text
    if (strayFence) states.add('closing line after a stray fence')
    if (open[issue - 5] > 0) {
      states.add('parent')
      return `Related #${issue} (${open[issue - 5]} open sub-issues remain)`
    }
    link.add(issue)
    return text
  })
  if (block) states.add('block open to the end')
  const all = [...link].sort((a, b) => a - b)
  return { body, linked: all, added: all.filter((n) => !linked[n - 5]), states: [...states] }
}

// ---- Driver: the real script, twice, against a fake GitHub kept in files.

const fakeGh = `#!/usr/bin/env bash
args="$*"
case "$args" in
"api repos/o/r --jq "*) printf 'main\\to\\n' ;;
"api -X PATCH repos/o/r/pulls/7 "*) for a in "$@"; do [[ "$a" != body=@* ]] || cp "\${a#body=@}" "$FAKE/body"; done ;;
"api repos/o/r/pulls/7 --jq .body // \\"\\"") cat "$FAKE/body"; echo ;;
"api repos/o/r/pulls/7 --jq .base.ref") echo main ;;
"api repos/o/r/pulls/7 --jq .node_id") echo PR7 ;;
"api repos/o/r/issues/"[5-8]" --jq "*) n="\${2##*/}"; printf 'I%s\\t%s\\n' "$n" "$(<"$FAKE/open$n")" ;;
"pr view 7 "*) cat "$FAKE/links" ;;
"api graphql "*) for a in "$@"; do [[ "$a" != i=I* ]] || { echo "\${a#i=I}" >>"$FAKE/links"; echo "\${a#i=I}" >>"$FAKE/added"; }; done ;;
*) echo "unexpected gh call: $args" >&2; exit 1 ;;
esac
`

// One file for every history, because macOS spends about a second on the first run of each new executable.
const bin = mkdtempSync(join(tmpdir(), 'closing-lines-bin-'))
writeFileSync(join(bin, 'gh'), fakeGh)
chmodSync(join(bin, 'gh'), 0o755)
afterAll(() => rmSync(bin, { recursive: true, force: true }))

interface Run {
  exit: number
  linked: number[]
  added: number[]
  body: string[]
  stderr: string
}

const numbers = (text: string) => text.split('\n').filter(Boolean).map(Number)

async function driver(history: History, observe: (checkpoint: string, value: unknown) => void) {
  const dir = mkdtempSync(join(tmpdir(), 'closing-lines-'))
  try {
    writeFileSync(join(dir, 'gitconfig'), '')
    writeFileSync(join(dir, 'body'), history.lines.join(history.crlf ? '\r\n' : '\n'))
    writeFileSync(join(dir, 'links'), history.linked.map((l, i) => (l ? `${i + 5}\n` : '')).join(''))
    history.open.forEach((n, i) => writeFileSync(join(dir, `open${i + 5}`), String(n)))
    for (const checkpoint of ['first run', 'second run']) {
      writeFileSync(join(dir, 'added'), '')
      const result = await new Promise<{ exit: number; stdout: string; stderr: string }>((done) =>
        execFile('bash', [script, '--link', '7', '--repo', 'o/r'], {
          cwd: dir,
          timeout: 30_000,
          env: {
            PATH: `${bin}:${process.env.PATH}`, HOME: dir, TMPDIR: dir, FAKE: dir,
            GIT_CONFIG_GLOBAL: join(dir, 'gitconfig'), GIT_CONFIG_NOSYSTEM: '1',
            LINK_POLL_ATTEMPTS: '1', LINK_POLL_INTERVAL: '0',
          },
        }, (error, stdout, stderr) =>
          done({ exit: error ? (typeof error.code === 'number' ? error.code : -1) : 0, stdout, stderr })),
      )
      observe(checkpoint, {
        exit: result.exit,
        linked: [...result.stdout.matchAll(/^LINKED #(\d+)$/gm)].map((m) => Number(m[1])),
        added: numbers(readFileSync(join(dir, 'added'), 'utf8')),
        body: readFileSync(join(dir, 'body'), 'utf8').split('\n'),
        stderr: result.stderr,
      } satisfies Run)
    }
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
}

// ---- Check: each law on the first run, then the second run against the first.

/** Drops blank lines at the end of a body, which the limits leave open. */
function trimEnd(body: ReadonlyArray<string>): string[] {
  const kept = [...body]
  while (kept.length > 0 && kept[kept.length - 1].trim() === '') kept.pop()
  return kept
}

const quiet: History = { lines: ['text'], crlf: false, open: [0, 0, 0, 0], linked: [false, false, false, false] }
const body = (enters: string[], name: string, lines: string[], more: Partial<History> = {}) => ({
  name,
  enters,
  build: (): History => ({ ...quiet, ...more, lines }),
})

oracleProperty<History, Expected>({
  id: 'create-pr/closing-lines',
  owns: ['../skills/create-pr/scripts/create-linked-pr.sh'],
  law: {
    statement:
      'For every pull request body, create-linked-pr.sh --link links exactly the issues that a line outside a code block and an HTML comment closes and that have no open sub-issues, rewrites the closing lines of the others to Related with the open count, keeps every other line, exits 0, and changes nothing when run again.',
    authority:
      'skills/create-pr/scripts/create-linked-pr.sh, header and the comment on closing; the CommonMark rules for fences and HTML comments, which GitHub renders; decisions by maro114510 (GitHub maro114510), 2026-12-27 and 2026-12-28',
    limits:
      'Closing keywords that share their line, fences in block quotes, indents of four or more columns, comments that start inside a line, blank lines at the end of a body, creating a pull request, non-default bases, and GitHub failures.',
  },
  histories: {
    arbitrary,
    runs: 25,
    fixedSeeds: [20261227],
    bases: 1,
    states: [
      'other marker inside a block', 'shorter fence inside a block', 'labelled fence inside a block',
      'code span of three backticks', 'example inside a block', 'closing line after a stray fence', 'parent',
      'block open to the end', 'crlf', 'closing line in a comment', 'fence in a comment', 'comment mark in a block',
    ],
    constructed: [
      body(['shorter fence inside a block', 'example inside a block'], 'quoted example in a longer block',
        ['````md', '```', 'Closes #5', '```', '````', 'closes #6']),
      body(['other marker inside a block', 'closing line after a stray fence', 'parent'], 'parent after a tilde in a block',
        ['```', '~~~', '```', 'closes #6'], { open: [0, 2, 0, 0] }),
      body(['other marker inside a block', 'closing line after a stray fence'], 'backticks in a tilde block',
        ['~~~', '```', '~~~', 'Closes #5']),
      body(['code span of three backticks', 'closing line after a stray fence'], 'one-line code span',
        ['```x``` is code', 'FIXES #7']),
      body(['labelled fence inside a block', 'example inside a block'], 'labelled fence does not close',
        ['```', '```sh', 'Closes #5', '```', 'closes #6']),
      body(['block open to the end', 'example inside a block'], 'unclosed block', ['Closes #5', '```', 'closes #6']),
      body(['crlf', 'parent'], 'parent with Windows line ends', ['text', 'Closes #07', 'text', '``` ', 'fix #5', '``` '],
        { crlf: true, open: [0, 0, 12, 0] }),
      body([], 'a fence with trailing blanks closes', ['```', 'text', '``` ', 'closes #6']),
      body(['example inside a block'], 'a tilde fence may name a backtick', ['~~~ a`b', 'Closes #5', '~~~', 'closes #6']),
      body([], 'two backticks open nothing', ['``', 'Closes #5']),
      body([], 'two issues, one named twice', ['closes #6', 'Closes #5', 'fix #5']),
      body(['example inside a block'], 'an indented fence opens a block', ['   ```', 'Closes #5', '```', 'closes #6']),
      body(['closing line in a comment', 'fence in a comment', 'parent'], 'parent named in a comment and after it',
        ['<!-- note', 'closes #6', '```', '-->', 'closes #6'], { open: [0, 3, 0, 0] }),
      body(['closing line in a comment'], 'a comment without an end', ['Closes #5', '  <!--', 'closes #6']),
      body([], 'a comment of one line', ['<!-- one line -->', 'Closes #5', 'text']),
      body(['closing line in a comment'], 'text after the end of a comment', ['<!--', 'Closes #5', 'end --> text', 'closes #6']),
      body(['comment mark in a block'], 'a comment mark in a block', ['```', '<!--', '```', 'closes #6']),
      body([], 'a comment mark in a line', ['`<!--` in a line', 'Closes #5']),
      // Every issue is a parent, so each form of a closing line shows on its own line whether it was read.
      body(['parent'], 'every form of a closing line', ['~~', ...closers], { open: [2, 2, 2, 2] }),
      body([], 'lines that only mention a closing line', ['text', ...others.filter((text) => text !== '')], { open: [2, 2, 2, 2] }),
      body(['parent'], 'a parent next to another issue', ['Closes #5', 'closes #6'], { open: [2, 0, 0, 0] }),
      body([], 'a longer fence closes', ['```', 'Closes #5', '`````', 'closes #6'], { linked: [false, true, false, false] }),
    ],
  },
  model,
  reached: (_plan, _trace, expected) => expected.states,
  driver,
  check: (plan, observations, expected) => {
    const seen = (checkpoint: string) => observations.find((o) => o.checkpoint === checkpoint)?.value as Run
    const first = seen('first run')
    const second = seen('second run')
    const parentLines = expected.body.flatMap((text, i) => (text === plan.lines[i] ? [] : [i]))
    const end = plan.crlf ? '\r' : ''
    const owed = trimEnd(expected.body.map((text, i) => (parentLines.includes(i) ? text : text + end)))
    // The last line of a body has no line end of its own.
    const strip = (lines: string[]) => lines.map((text, i) => (i === lines.length - 1 || parentLines.includes(i) ? text.replace(/\r$/, '') : text))
    const got = strip(trimEnd(first.body))
    return (
      differs('first run', 'success', [first.exit, first.stderr], [0, '']) ??
      differs('first run', 'linking', first.linked, expected.linked) ??
      differs('first run', 'linking', first.added, expected.added) ??
      differs('first run', 'parent guard', parentLines.map((i) => got[i]), parentLines.map((i) => expected.body[i])) ??
      differs('first run', 'other lines', got, strip(owed)) ??
      differs('second run', 'success', [second.exit, second.stderr], [0, '']) ??
      differs('second run', 'rerun', [second.linked, second.added, second.body], [first.linked, [], first.body]) ??
      pass
    )
  },
  calibrations: [
    corrupted('links a quoted example', 'linking', 'quoted example in a longer block', 'first run', (r) => ({ ...r, linked: [5, 6] })),
    corrupted('leaves the parent closing', 'parent guard', 'parent with Windows line ends', 'first run', (r) => ({
      ...r, body: r.body.map((text) => (text.startsWith('Related') ? 'Closes #07' : text)),
    })),
    corrupted('drops a line', 'other lines', 'parent with Windows line ends', 'first run', (r) => ({ ...r, body: r.body.filter((_, i) => i !== 4) })),
    corrupted('adds the link again', 'rerun', 'a longer fence closes', 'second run', (r) => ({ ...r, added: [6] })),
    corrupted('fails on a valid body', 'success', 'unclosed block', 'first run', (r) => ({ ...r, exit: 1 })),
  ],
  timeout: 180_000,
})

function corrupted(name: string, law: string, constructed: string, checkpoint: string, change: (run: Run) => Run) {
  return {
    name,
    law,
    history: { constructed },
    corrupt: (trace: ReadonlyArray<{ checkpoint: string; value: unknown }>) =>
      trace.map((o) => (o.checkpoint === checkpoint ? { ...o, value: change(structuredClone(o.value) as Run) } : o)),
  }
}
