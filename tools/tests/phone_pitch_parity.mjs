// Run via tools/test_phone_pitch_parity.py after configuring USCE.
import {execFileSync} from 'node:child_process';
import {readFileSync, statSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {isDeepStrictEqual} from 'node:util';

const [, , reference, detector, file] = process.argv;
const {analyzePitch} = await import(pathToFileURL(detector));
const {PitchStream} = await import(new URL('./pitch-stream.js', pathToFileURL(detector)));
const thresholds = [0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.4, 0.6];
const unknown = 0, below = 1, above = 2, recoverable = 3;
const sampleRate = 48000;
const frames = [];

function add(name, samples, gate = above, index = 1, boost = true) {
  frames.push({name, samples, gate, index, boost});
}

let seed = 123456;
function noise() {
  seed = (Math.imul(seed, 1664525) + 1013904223) | 0;
  return seed >> 16;
}

for (const length of [2048, 4096]) {
  const wave = fn => Int16Array.from({length}, (_, i) =>
    Math.min(32767, Math.max(-32768, Math.round(fn(i)))));
  const sine = (hz, amplitude) => wave(i => amplitude * Math.sin(2 * Math.PI * hz * i / sampleRate));
  const hiss = wave(noise);
  for (const gate of [unknown, below, above, recoverable]) {
    for (const boost of [false, true]) {
      add('silence', new Int16Array(length), gate, 1, boost);
      add('noise', hiss, gate, 1, boost);
      for (const peak of [1, 16383, 16384, 16385, 32767, 40000]) {
        add('level ' + peak, sine(375, peak), gate, 1, boost);
      }
    }
  }
  thresholds.forEach((value, index) => {
    const first = Math.ceil(Math.fround(value) * 32768);
    for (const peak of [first - 1, first, first + 1]) {
      add('threshold ' + peak, sine(375, peak), unknown, index);
    }
  });
  add('equal minima', wave(() => 8192));
  add('minimum S16', wave(i => i === 0 ? -32768 : 0));
  add('maximum S16', wave(i => i === length - 1 ? 32767 : 0));
  add('transition', wave(i => 9000 * Math.sin(2 * Math.PI * (i < length / 2 ? 110 : 330) * i / sampleRate)));
  for (let note = 0; note < 49; ++note) {
    const hz = 440 * 2 ** ((note - 33) / 12);
    add('note ' + note, sine(hz, 4096));
    for (const offset of [0.49, 0.51]) {
      add('detuned ' + (note + offset), sine(hz * 2 ** (offset / 12), 16000));
    }
    const mixture = wave(i => {
      const phase = 2 * Math.PI * hz * i / sampleRate + 0.17 * note;
      return 5400 * Math.sin(phase) + 7500 * Math.sin(2 * phase) +
        1800 * Math.sin(3 * phase) + noise() / 16;
    });
    add('mixture ' + note, mixture);
    add('mixture ' + note, mixture, recoverable);
  }
}

if (file) {
  const size = statSync(file).size;
  if (size % 2 || size < 4096 * 2 || size > 30 * sampleRate * 2) {
    throw new Error('Expected 4096 samples to 30 seconds of raw 48 kHz mono S16LE');
  }
  const raw = readFileSync(file);
  const input = Int16Array.from({length: size / 2}, (_, i) => raw.readInt16LE(2 * i));
  for (const length of [2048, 4096]) {
    for (let i = 0; i + length <= input.length; i += 960) {
      add('recording at sample ' + i, input.subarray(i, i + length));
    }
  }
}

// A frame count followed by a packed 5-byte header and the same S16 samples per frame.
const frameCount = Buffer.alloc(4);
frameCount.writeUInt32LE(frames.length);
const input = Buffer.concat([frameCount, ...frames.map(({samples, gate, index, boost}) => {
  const packet = Buffer.alloc(5 + samples.byteLength);
  packet.writeUInt16LE(samples.length, 0);
  packet[2] = gate;
  packet[3] = index;
  packet[4] = Number(boost);
  samples.forEach((value, i) => packet.writeInt16LE(value, 5 + i * 2));
  return packet;
})]);
const rows = execFileSync(reference, {input, encoding: 'utf8', timeout: 60000}).trim().split(/\r?\n/);
if (rows.length !== frames.length) throw new Error('Incomplete Pascal output');

// Exercise the actual phone packet path too. Place each reference window at
// the same centre as the last 4096-sample decision in nine 10 ms packets.
function phoneFrame(samples, gate, threshold, measureBoost) {
  const pcm = new Int16Array(9 * 480);
  pcm.set(samples, pcm.length - 2048 - samples.length / 2);
  let result;
  const stream = new PitchStream(reply => { result = reply; });
  for (let offset = 0; offset < pcm.length; offset += 480) {
    const packet = new ArrayBuffer(980);
    const header = new DataView(packet);
    [0x31504155, offset / 480, 48000, 480, offset].forEach((v, i) => header.setUint32(i*4, v, true));
    new Int16Array(packet, 20).set(pcm.subarray(offset, offset+480));
    stream.push({packet, gate, captureEndHostUs:Math.round((offset+480)*1000/48), captureEpoch:1});
  }
  const end = pcm.length - 2048 + samples.length / 2;
  stream.schedule({beat:1, requestId:-1, count:samples.length, targetEndUs:Math.round(end*1000/48),
    threshold, measureBoost});
  return result;
}

let mismatches = 0, packetChecks = 0;
for (const length of [2048, 4096]) {
  let count = 0, matches = 0, pascalUs = 0, jsUs = 0;
  const warmup = frames.find(f => f.samples.length === length && f.gate === above && f.name === 'noise');
  for (let i = 0; i < 32; ++i) analyzePitch(warmup.samples, above, 0.1);
  frames.forEach(({name, samples, gate, index, boost}, i) => {
    if (samples.length !== length) return;
    const [toneAbs, valid, recoverableTone, aboveHalf, peak, elapsed] = rows[i].split(' ').map(Number);
    if (!Number.isFinite(elapsed)) throw new Error('Invalid Pascal output: ' + rows[i]);
    const expected = {toneAbs, valid: !!valid, recoverableTone, aboveHalf: !!aboveHalf, peak};
    const start = performance.now();
    const actual = analyzePitch(samples, gate, thresholds[index], boost);
    jsUs += (performance.now() - start) * 1000;
    pascalUs += elapsed;
    ++count;
    if (isDeepStrictEqual(actual, expected)) ++matches;
    else if (++mismatches <= 10) console.error({name, length, gate, index, boost, expected, actual});
    // Unknown is a receiver-only state when the sender supplied no gate.
    if (gate !== unknown) {
      const decision = phoneFrame(samples, gate, thresholds[index], boost);
      ++packetChecks;
      if (Object.keys(expected).some(key => decision?.[key] !== expected[key]) && ++mismatches <= 10)
        console.error({name, length, gate, expected, decision});
    }
  });
  console.log(length + ' samples: ' + matches + '/' + count + ' exact, mean detector time (us)' +
    ' Pascal=' + (pascalUs / count).toFixed(1) + ' JS=' + (jsUs / count).toFixed(1));
}
if (mismatches) throw new Error(mismatches + ' detector mismatches');
console.log(packetChecks + ' packetized phone decisions matched the Pascal reference');
