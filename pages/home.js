// The signal field: a receiver's waterfall. Each row is one moment, each column a frequency.
// Typing plays a pair of tones, the pointer tunes in a signal of its own.

const canvas = document.getElementById("field"), ctx = canvas.getContext("2d", { alpha: false });
const CELL = 10, still = matchMedia("(prefers-reduced-motion: reduce)").matches || getComputedStyle(document.documentElement).getPropertyValue("--calm").trim() === "1";
const colour = name => getComputedStyle(document.documentElement).getPropertyValue(name).trim().match(/[0-9a-f]{2}/gi).map(h => parseInt(h, 16));
const dark = colour("--bg"), red = colour("--red");
let cols, rows, row, pointer = null, tones = [], stations = [], tick = 0;

function size() {
  cols = canvas.width = Math.ceil(innerWidth / CELL);
  rows = canvas.height = Math.ceil(innerHeight / CELL);
  row = ctx.createImageData(cols, 1);
  ctx.fillStyle = `rgb(${dark})`;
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
    for (let c = 0; c < 3; c++) row.data[x * 4 + c] = dark[c] * .6 + p * .84 * red[c] + hot * (225 - red[c] * .84);
    row.data[x * 4 + 3] = 255;
  }
  ctx.drawImage(canvas, 0, 1);
  ctx.putImageData(row, 0, 0);
}



addEventListener("resize", size);
size();
if (!still) {
  addEventListener("pointermove", e => pointer = e.clientX / innerWidth);
  document.addEventListener("pointerleave", () => pointer = null);
  setInterval(() => { if (!document.hidden) step(); }, 50);
}

function clock() {
  const now = new Date(), h = now.getHours();
  $("clock").replaceChildren(`${h % 12 || 12}:${String(now.getMinutes()).padStart(2, "0")}`, make("small", { textContent: h < 12 ? "AM" : "PM" }));
  $("date").textContent = now.toLocaleDateString("en-US", { weekday: "long", month: "long", day: "numeric" });
}
clock();
setInterval(clock, 1000);

const query = document.querySelector("#search input");
query.addEventListener("input", () => {
  const n = query.value.charCodeAt(query.value.length - 1) || 0;
  tones.push({ at: .08 + (n * 7 % 40) / 48, level: 1.1 }, { at: .12 + (n * 13 % 40) / 48, level: .8 });
});
get("home").then(home => {
  query.placeholder = `Search with ${home.engine} or type an address`;
  for (const [title, links] of [["Bookmarks", home.bookmarks.slice(0, 12)], ["Most visited", home.top]]) {
    const plates = links.filter(l => isWeb(l.url)).map(l => make("a", { href: l.url }, make("b", { textContent: l.title || l.url }), make("span", { textContent: site(l.url) })));
    if (plates.length) $("links").append(make("h2", { textContent: title }), make("nav", {}, ...plates));
  }
});
