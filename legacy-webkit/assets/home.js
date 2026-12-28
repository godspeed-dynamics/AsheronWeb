// The signal field: a receiver's waterfall. Each row is one moment, each column a frequency.
// Typing plays a pair of tones, the pointer tunes in a signal of its own.
"use strict";
const canvas = document.getElementById("field"), ctx = canvas.getContext("2d", { alpha: false });
const CELL = 10, still = matchMedia("(prefers-reduced-motion: reduce)").matches;
let cols, rows, row, pointer = null, tones = [], stations = [], tick = 0;

function size() {
  cols = canvas.width = Math.ceil(innerWidth / CELL);
  rows = canvas.height = Math.ceil(innerHeight / CELL);
  row = ctx.createImageData(cols, 1);
  ctx.fillStyle = "#0d0c0c";
  ctx.fillRect(0, 0, cols, rows);
  for (let i = 0; i < rows; i++) step();
}

function station() {
  return { at: Math.random(), width: 1 + Math.floor(Math.random() * 4), baud: 3 + Math.floor(Math.random() * 9),
    level: .12 + Math.random() * .3, left: 60 + Math.random() * 260, bits: Math.random() * 1e9 | 0 };
}

function step() {
  tick++;
  const power = new Float32Array(cols);
  const add = (x, p) => { x = Math.round(x); if (x >= 0 && x < cols) power[x] += p; };
  while (stations.length < 7) stations.push(station());
  for (const s of stations) {
    const bit = s.bits >> (Math.floor(tick / s.baud) % 30) & 1;
    for (let i = 0; i < s.width; i++) add(s.at * cols + (bit ? i : -i - 2), s.level);
    s.left--;
  }
  stations = stations.filter(s => s.left > 0);
  for (const t of tones) { for (let i = -1; i <= 1; i++) add(t.at * cols + i, t.level * (i ? .45 : 1)); t.level *= .86; }
  tones = tones.filter(t => t.level > .04);
  if (pointer !== null) { add(pointer * cols, .5); add(pointer * cols + (tick % 6 < 3 ? 2 : -2), .28); }
  for (let x = 0; x < cols; x++) {
    const p = Math.min(1, power[x]), hot = Math.max(0, p - .62) / .38;
    row.data.set([8 + p * 205 + hot * 30, 6 + p * 14 + hot * 205, 7 + p * 26 + hot * 190, 255], x * 4);
  }
  ctx.drawImage(canvas, 0, 1);
  ctx.putImageData(row, 0, 0);
}

// Called by the address bar for every key.
window.tone = n => {
  tones.push({ at: .08 + (n * 7 % 40) / 48, level: 1.1 }, { at: .12 + (n * 13 % 40) / 48, level: .8 });
};

function clock() {
  const now = new Date(), h = now.getHours();
  const half = document.createElement("small");
  half.textContent = h < 12 ? "AM" : "PM";
  document.getElementById("clock").replaceChildren(`${h % 12 || 12}:${String(now.getMinutes()).padStart(2, "0")}`, half);
  document.getElementById("date").textContent = now.toLocaleDateString("en-US", { weekday: "long", month: "long", day: "numeric" });
}

addEventListener("resize", size);
size();
clock();
setInterval(clock, 1000);
if (!still) {
  addEventListener("pointermove", e => pointer = e.clientX / innerWidth);
  document.addEventListener("pointerleave", () => pointer = null);
  setInterval(() => { if (!document.hidden) step(); }, 50);
}
