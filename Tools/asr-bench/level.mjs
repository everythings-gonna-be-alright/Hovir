// The keyboard's Leveller (class Leveller in Keyboard/Web/engine.html's worker, run as is) against the app's:
//   node level.mjs ENGINE_HTML in.wav app-levelled.wav [in.wav app-levelled.wav …]
// Each 16 kHz float WAV through the keyboard's copy in 640-sample pieces (as its resampler posts them), compared
// sample by sample with what Shared/Leveller.swift made of it (level.swift). Exits 1 if any sample differs by more
// than 1e-4 (the two maths libraries may differ in the last bits, not more).
import { readFileSync } from "node:fs";

const [html, ...files] = process.argv.slice(2);
const src = readFileSync(html, "utf8").match(/(class Leveller \{[\s\S]*?\n\})\n\/\/ end Leveller/)[1];
const Leveller = new Function(src + "\nreturn Leveller;")();

function readWav(path) {
  const d = readFileSync(path), v = new DataView(d.buffer, d.byteOffset, d.byteLength);
  for (let off = 12; off + 8 <= d.length;) {
    const id = d.toString("ascii", off, off + 4), size = v.getUint32(off + 4, true);
    if (id === "data") return new Float32Array(d.buffer.slice(d.byteOffset + off + 8, d.byteOffset + off + 8 + size));
    off += 8 + size + (size & 1);
  }
  throw new Error(path + ": no data");
}

let worst = 0, bad = 0;
for (let i = 0; i + 1 < files.length; i += 2) {
  const x = readWav(files[i]), want = readWav(files[i + 1]), l = new Leveller();
  let d = 0;
  for (let j = 0; j < x.length; j += 640) {
    const y = l.process(x.subarray(j, j + 640));
    for (let k = 0; k < y.length; k++) d = Math.max(d, Math.abs(y[k] - want[j + k]));
  }
  if (d > 1e-4) { bad++; console.log(`${files[i]}: differs by ${d}`); }
  worst = Math.max(worst, d);
}
console.log(`keyboard vs app: ${files.length / 2} clips, largest difference ${worst.toExponential(1)}${bad ? `, ${bad} over 1e-4` : ""}`);
process.exit(bad ? 1 : 0);
