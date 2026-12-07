// The keyboard's resampler (the PROC worklet of Keyboard/Web/engine.html, run as is), outside WebKit:
//   node resample.mjs ENGINE_HTML in.wav out.wav     any-rate float/16-bit WAV in, 16 kHz float WAV out
//   node resample.mjs ENGINE_HTML --tones            how much of a tone at each frequency comes out, at 48/44.1/24 kHz
// in.wav's own rate stands in for the AudioContext's (sampleRate), fed in 128-frame quanta as WebKit does.
import { readFileSync, writeFileSync } from "node:fs";

const [html, a, b] = process.argv.slice(2);
const proc = readFileSync(html, "utf8").match(/const PROC = `([\s\S]*?)`;/)[1];

function run(x, rate) {
  let made = null, out = [];
  const g = {
    sampleRate: rate,
    AudioWorkletProcessor: class { constructor() { this.port = { postMessage: o => out.push(o) }; } },
    registerProcessor: (_, c) => { made = c; },
  };
  new Function(...Object.keys(g), proc)(...Object.values(g));
  const p = new made();
  for (let i = 0; i + 128 <= x.length; i += 128) p.process([[x.subarray(i, i + 128)]]);
  const n = out.reduce((s, o) => s + o.length, 0), y = new Float32Array(n);
  let o = 0; for (const c of out) { y.set(c, o); o += c.length; }
  return y;
}

function readWav(path) {
  const d = readFileSync(path), v = new DataView(d.buffer, d.byteOffset, d.byteLength);
  let rate = 0, bits = 0, fmt = 0;
  for (let off = 12; off + 8 <= d.length;) {
    const id = d.toString("ascii", off, off + 4), size = v.getUint32(off + 4, true);
    if (id === "fmt ") { fmt = v.getUint16(off + 8, true); rate = v.getUint32(off + 12, true); bits = v.getUint16(off + 22, true); }
    if (id === "data") {
      const n = size / (bits / 8), x = new Float32Array(n);
      for (let i = 0; i < n; i++) x[i] = bits === 32 ? v.getFloat32(off + 8 + 4 * i, true) : v.getInt16(off + 8 + 2 * i, true) / 32768;
      return { x, rate };
    }
    off += 8 + size + (size & 1);
  }
  throw new Error(path + ": no data");
}

function writeWav(path, y) {
  const h = Buffer.alloc(44), v = new DataView(h.buffer);
  h.write("RIFF", 0); v.setUint32(4, 36 + y.length * 4, true); h.write("WAVEfmt ", 8);
  v.setUint32(16, 16, true); v.setUint16(20, 3, true); v.setUint16(22, 1, true); v.setUint32(24, 16000, true);
  v.setUint32(28, 64000, true); v.setUint16(32, 4, true); v.setUint16(34, 32, true); h.write("data", 36);
  v.setUint32(40, y.length * 4, true);
  writeFileSync(path, Buffer.concat([h, Buffer.from(y.buffer, y.byteOffset, y.byteLength)]));
}

if (a === "--tones") {
  // a tone in, the level of what comes out (dB): below 8 kHz it should pass (0 dB), above it be gone (aliasing)
  const freqs = [300, 1000, 3000, 6000, 7000, 7500, 8500, 9500, 11000, 13000, 15000];
  console.log("rate  " + freqs.map(f => String(f).padStart(7)).join(""));
  for (const rate of [48000, 44100, 24000]) {
    const cells = freqs.map(f => {
      if (f >= rate / 2) return "      -";
      const x = new Float32Array(rate), w = 2 * Math.PI * f / rate;
      for (let i = 0; i < x.length; i++) x[i] = Math.sin(w * i) * 0.5;
      const y = run(x, rate).subarray(2000);
      let s = 0; for (const v of y) s += v * v;
      return (10 * Math.log10(s / y.length / 0.125 + 1e-12)).toFixed(1).padStart(7);
    });
    console.log(String(rate).padEnd(6) + cells.join(""));
  }
} else {
  const { x, rate } = readWav(a);
  writeWav(b, run(x, rate));
}
