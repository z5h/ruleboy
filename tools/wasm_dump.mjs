// The web build's canonical dump, for tools/difftest.pl.
//
//   node tools/wasm_dump.mjs GAME.wasm [script.txt] [--seed N] [--frames N]
//
// Runs the .wasm that `ruleboy web` embeds in the page, with the page's
// own trace imports (runtime/rb_trace.js), and prints the dump on stdout.
// Script and options behave as in platform_headless.c, so the output must
// match the interpreter byte for byte.
//
//   --dark N   run power-on and frames 0 to N-1 with the dump switched
//              off (rb_web_trace(0), as the page does in full view), then
//              switch it on. The output must equal the interpreter's
//              blocks from frame N on, apart from the step numbers, which
//              count only the steps dumped.
//   --inverted 1  print, instead of the dump, the number of each frame
//              that the page would show inverted (rb_web_inverted), one
//              per line.

import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const here = dirname(fileURLToPath(import.meta.url));
const traceSource = readFileSync(join(here, "../runtime/rb_trace.js"), "utf8");
const rbTrace = new Function(traceSource + "\nreturn rbTrace;")();

function die(what) {
  process.stderr.write("wasm_dump: " + what + "\n");
  process.exit(2);
}

let wasmPath = null, scriptPath = null, optSeed = -1, optFrames = -1, dark = 0, inverted = 0;
const argv = process.argv.slice(2);
for (let i = 0; i < argv.length; i++) {
  if (argv[i] === "--seed" && i + 1 < argv.length) optSeed = Number(argv[++i]);
  else if (argv[i] === "--dark" && i + 1 < argv.length) dark = Number(argv[++i]);
  else if (argv[i] === "--inverted" && i + 1 < argv.length) inverted = Number(argv[++i]);
  else if (argv[i] === "--frames" && i + 1 < argv.length) optFrames = Number(argv[++i]);
  else if (!wasmPath) wasmPath = argv[i];
  else if (!scriptPath) scriptPath = argv[i];
  else die("unexpected argument: " + argv[i]);
}
if (!wasmPath) die("usage: wasm_dump.mjs GAME.wasm [script.txt] [--seed N] [--frames N]");

// ---- The input script (interp/inputs.pl, platform_headless.c) ----

let seed = -1, frames = -1;
const lines = [];
if (scriptPath) {
  let header = true;
  for (const raw of readFileSync(scriptPath, "utf8").split("\n")) {
    const s = raw.trim();
    if (s === "" || s.startsWith("#")) continue;
    const words = s.split(" ");
    if (header && words.length === 2 && /^[+-]?\d+$/.test(words[1])) {
      if (words[0] === "seed") seed = Number(words[1]);
      else if (words[0] === "frames") frames = Number(words[1]);
      else die("bad header line in the script: " + words[0]);
      continue;
    }
    header = false;
    let m = 0;
    if (s !== "-") {
      for (const c of s) {
        const b = "LRUDAB".indexOf(c);
        if (b < 0) die("not a button letter in the script: " + c);
        m |= 1 << b;
      }
    }
    lines.push(m);
  }
}
if (optSeed >= 0) seed = optSeed;
if (seed < 0) seed = 1;
if (optFrames >= 0) frames = optFrames;
if (frames < 0) frames = lines.length;

// ---- Run ----

const out = [];
let memory = null;
const env = rbTrace(() => memory, { block(b) { out.push(b.text); } });
const { instance } = await WebAssembly.instantiate(readFileSync(wasmPath), { env });
const exports = instance.exports;
memory = exports.memory;

const shown = [];
if (dark > 0) exports.rb_web_trace(0);
exports.rb_web_start(seed);
for (let i = 0; i < frames; i++) {
  if (i === dark) exports.rb_web_trace(1);
  exports.rb_run_frame(i < lines.length ? lines[i] : 0);
  if (exports.rb_web_inverted()) shown.push(i + "\n");
}
process.stdout.write((inverted ? shown : out).join(""));
