// Checks every card in decks/: runs JS with Node, type-checks TS with tsc, and
// compares the result with the answer on the card.
//
//   npm install --prefix tool && node tool/check_decks.mjs
//
// A card's answer is its back up to the first blank line. "check" (ignored by the
// app) says how to test it:
//   print     run the code; the output must equal the answer
//   fill      put the answer in the gap, add "test"; the output must equal "prints"
//   type      "target" must be exactly the type in the answer
//   ts-error  the answer is "Line N"; tsc must report errors on that line only
//   ts-fill   put the answer in the gap, add "test"; it must compile
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const deckDir = process.argv[2] ?? path.join(root, 'decks');
const tsc = path.join(root, 'tool/node_modules/.bin/tsc');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'decks-'));
const failures = [];
const tsCards = [];
let count = 0;

const EQUAL =
  '\ntype _Eq<A, B> = (<T>() => T extends A ? 1 : 2) extends (<T>() => T extends B ? 1 : 2) ? true : false;\n';

try {
  for (const file of fs.readdirSync(deckDir).filter((f) => f.endsWith('.json')).sort()) {
    const deck = JSON.parse(fs.readFileSync(path.join(deckDir, file), 'utf8'));
    for (const card of deck.cards) {
      count++;
      const name = `${deck.deck}/${card.id}`;
      const fail = (why) => failures.push(`${name}: ${why}`);
      const { code, check } = card;
      const answer = card.back.split('\n\n')[0];
      const filled = code?.replace('____', () => answer);
      const isFill = check?.kind === 'fill' || check?.kind === 'ts-fill';
      if (isFill !== (code?.split('____').length === 2)) {
        fail('fill cards need exactly one ____ gap, and other cards none');
        continue;
      }
      switch (check?.kind) {
        case 'print':
          runJs(code, answer, fail);
          break;
        case 'fill':
          runJs(`${filled}\n;${check.test}`, check.prints, fail);
          break;
        case 'type':
          tsCards.push({ fail, source: `${code}${EQUAL}const _check: _Eq<${check.target}, ${answer}> = true;`, lines: [] });
          break;
        case 'ts-error':
          tsCards.push({ fail, source: code, lines: [Number(/^Line (\d+)$/.exec(answer)?.[1])] });
          break;
        case 'ts-fill':
          tsCards.push({ fail, source: `${filled}${EQUAL}${check.test}`, lines: [] });
          break;
        default:
          fail(`unknown check "${check?.kind}"`);
      }
    }
  }
  if (tsCards.length) checkTs();
} finally {
  fs.rmSync(tmp, { recursive: true, force: true });
}

if (failures.length) {
  console.error(failures.join('\n'));
  console.error(`\n${failures.length} of ${count} cards failed`);
  process.exitCode = 1;
} else {
  console.log(`All ${count} cards are correct`);
}

function runJs(source, expected, fail) {
  const file = path.join(tmp, 'card.cjs');
  fs.writeFileSync(file, source);
  const r = spawnSync(process.execPath, [file], { encoding: 'utf8', timeout: 10000 });
  if (r.status !== 0) return fail(`did not run: ${r.stderr || r.error}`);
  if (r.stdout.trim() !== expected) {
    fail(`expected ${JSON.stringify(expected)}, got ${JSON.stringify(r.stdout.trim())}`);
  }
}

function checkTs() {
  const files = tsCards.map((c, i) => {
    const file = path.join(tmp, `card${i}.ts`);
    fs.writeFileSync(file, `${c.source}\nexport {};\n`);
    return file;
  });
  const r = spawnSync(
    tsc,
    ['--noEmit', '--strict', '--target', 'es2022', '--lib', 'es2022', '--module', 'esnext', '--pretty', 'false', ...files],
    { encoding: 'utf8', cwd: tmp },
  );
  if (r.error) throw new Error(`Could not run tsc. Run "npm install --prefix tool" first. (${r.error.message})`);
  const errors = tsCards.map(() => []);
  let matched = 0;
  for (const m of r.stdout.matchAll(/card(\d+)\.ts\((\d+),\d+\): error (.*)/g)) {
    errors[m[1]].push({ line: Number(m[2]), text: m[3] });
    matched++;
  }
  // tsc failing for any other reason must not look like a pass.
  if (r.status !== 0 && !matched) throw new Error(`tsc failed: ${r.stdout}${r.stderr}`);
  tsCards.forEach((c, i) => {
    const lines = [...new Set(errors[i].map((e) => e.line))];
    if (lines.join() !== c.lines.join()) {
      c.fail(`expected errors on lines [${c.lines}], got ${JSON.stringify(errors[i])}`);
    }
  });
}
