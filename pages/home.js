// The Asheron A in the background: its slices slide past each other, each at its own pace, so that it never quite repeats.
// [how far, in units of the drawing; seconds there and back; where it starts]. 20 times a second is smooth at this speed and light.
const PACE = [[2, 26, 1], [5, 18, 4], [2.5, 34, 2], [6, 22, 5], [2, 30, 3], [1.5, 38, 0]], slices = document.querySelectorAll("#mark path");
function drift() { const t = performance.now() / 1000; slices.forEach((s, i) => { const [far, time, start] = PACE[i]; s.style.transform = `translateX(${(far * Math.sin(t / time * 2 * Math.PI + start)).toFixed(3)}px)`; }); }
drift();
if (!matchMedia("(prefers-reduced-motion: reduce)").matches && getComputedStyle(document.documentElement).getPropertyValue("--calm").trim() !== "1")
  setInterval(() => { if (!document.hidden) drift(); }, 50);

function clock() {
  const now = new Date(), h = now.getHours();
  $("clock").replaceChildren(`${h % 12 || 12}:${String(now.getMinutes()).padStart(2, "0")}`, make("small", { textContent: h < 12 ? "AM" : "PM" }));
  $("date").textContent = now.toLocaleDateString("en-US", { weekday: "long", month: "long", day: "numeric" });
}
clock();
setInterval(clock, 1000);

const query = document.querySelector("#search input");
get("home").then(home => {
  query.placeholder = `Search with ${home.engine} or type an address`;
  for (const [title, links] of [["Bookmarks", home.bookmarks.slice(0, 12)], ["Most visited", home.top]]) {
    const plates = links.filter(l => isWeb(l.url)).map(l => make("a", { href: l.url }, make("b", { textContent: l.title || l.url }), make("span", { textContent: site(l.url) })));
    if (plates.length) $("links").append(make("h2", { textContent: title }), make("nav", {}, ...plates));
  }
});
