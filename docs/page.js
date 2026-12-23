// Everything on this page runs from this one file. It sends nothing anywhere.
const calm = matchMedia("(prefers-reduced-motion: reduce)");
document.documentElement.classList.add("js");

// The film: upright on phones, sideways everywhere else.
const film = document.getElementById("film"), play = document.getElementById("play"), narrow = matchMedia("(max-width: 760px)");
film.controls = false;
function load() { const n = narrow.matches ? "film-upright" : "film"; film.poster = `media/${n}.webp`; film.src = `media/${n}.mp4`; if (!calm.matches) film.play().catch(() => {}); }
const label = () => { play.textContent = film.paused ? "Play" : "Pause"; play.setAttribute("aria-label", film.paused ? "Play the film" : "Pause the film"); };
play.onclick = () => film.paused ? film.play() : film.pause();
film.onplay = film.onpause = label; narrow.onchange = load; load(); label();

// The running line.
const names = ["Opus", "Fable", "Sonnet", "Automatic"];
const pushes = ["Opus moon-base", "Sonnet noodle-club", "Fable cat-radar", "Opus tiny-synth", "Opus sourdough-os", "Fable sock-finder", "Sonnet puddle-maps", "Opus nap-scheduler", "Fable lamp-choir", "Opus fridge-oracle"];
const arrow = '<svg viewBox="0 0 16 16"><path d="M1 8h13M8.500 2.500 14 8l-5.500 5.500" fill="none" stroke="#fff" stroke-width="2.600"/></svg>';
document.getElementById("tape").innerHTML = [...pushes, ...pushes].map(p => { const [a, b] = p.split(" "); return `<span>${a}${arrow}${b}</span>`; }).join("");

// One block, drawn the way the screensaver draws it: a square, pulled out up and to the right.
function block(g, x, y, s, d, mark, w) {
  g.lineWidth = w; g.lineJoin = "round"; g.strokeStyle = "#fff";
  g.beginPath(); g.moveTo(x, y); g.lineTo(x + d, y - d); g.lineTo(x + d + s, y - d); g.lineTo(x + d + s, y - d + s); g.lineTo(x + s, y + s); g.lineTo(x, y + s); g.closePath(); g.fillStyle = "#000"; g.fill(); g.stroke();
  g.beginPath(); g.moveTo(x, y + s); g.lineTo(x + d, y - d + s); g.stroke();
  const X = x + d, Y = y - d; g.fillStyle = "#fff";
  g.beginPath();
  if (mark === 0) g.rect(X, Y, s, s); else if (mark === 1) { g.moveTo(X + s, Y); g.lineTo(X + s, Y + s); g.lineTo(X, Y + s); } else if (mark === 2) g.rect(X + s * .3, Y + s * .3, s * .4, s * .4);
  g.fill(); g.strokeRect(X, Y, s, s);
}
function fit(c) { const r = Math.min(3, devicePixelRatio || 1), w = c.clientWidth, h = c.clientHeight; if (c.width !== Math.round(w * r) || c.height !== Math.round(h * r)) { c.width = Math.round(w * r); c.height = Math.round(h * r); } const g = c.getContext("2d"); g.setTransform(r, 0, 0, r, 0, 0); g.clearRect(0, 0, w, h); return [g, w, h]; }

// Push a commit: the live part.
const wall = document.getElementById("wall"), count = document.getElementById("count"), said = document.getElementById("said"), topLine = document.getElementById("top-line");
let blocks = [], seed = 7, moving = false, cool; const roll = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const depth = lines => .06 + .44 * Math.pow(Math.min(1, Math.log10(lines + 1) / 4), 2) * 2;
for (let i = 0; i < 64; i++) { const lead = [0, 0, 1, 0, 2, 0, 1, 3][Math.floor(i / 8)]; blocks.push({ m: roll() < .8 ? lead : Math.floor(roll() * 4), l: Math.round(10 ** (.5 + roll() * 2.8)), t: -1e9 }); }
function draw(now) {
  const [g, w, h] = fit(wall), pad = 16; let cols = 6; while ((w - pad * 2) / cols * Math.ceil(blocks.length / cols + .8) > h - pad * 2) cols++;
  const cell = (w - pad * 2) / cols, s = cell * .6; let busy = false;
  for (let row = 0; row * cols < blocks.length; row++) for (let c = cols - 1; c >= 0; c--) {
    const b = blocks[row * cols + c]; if (!b) continue;
    const age = (now - b.t) / 1100, pop = age < 1 && !calm.matches ? (1 - age) ** 2 : 0; if (pop) busy = true;
    block(g, pad + c * cell, pad + (row + .42) * cell, s, cell * (depth(b.l) * .62 + 3 * pop), pop > .15 ? 0 : b.m, Math.max(1, cell / 34));
  }
  count.textContent = blocks.length.toLocaleString("en-US");
  if (busy) requestAnimationFrame(draw); else moving = false;
}
const redraw = () => { if (!moving) { moving = true; requestAnimationFrame(draw); } };
document.querySelectorAll("#marks button").forEach(b => {
  const m = +b.dataset.m, c = document.createElement("canvas"); b.querySelector("i").append(c); const [g] = fit(c); block(g, 6, 15, 23, 9, m, 1.5);
  b.onclick = () => {
    const l = Math.round(10 ** (.6 + Math.random() * 2.7)); if (blocks.length >= 400) blocks = blocks.slice(-64);
    blocks.push({ m, l, t: performance.now() }); said.textContent = `Just pushed: ${names[m]}, ${l.toLocaleString("en-US")} ${l === 1 ? "line" : "lines"}`;
    topLine.classList.add("hot"); clearTimeout(cool); cool = setTimeout(() => topLine.classList.remove("hot"), 1400); redraw();
  };
});
new ResizeObserver(redraw).observe(wall);

// Copy buttons.
document.querySelectorAll(".copy").forEach(b => b.onclick = async () => {
  const pre = b.parentElement.querySelector("pre");
  try { await navigator.clipboard.writeText(pre.innerText.trim()); b.textContent = "Copied"; } catch { getSelection().selectAllChildren(pre); b.textContent = "Selected"; }
  setTimeout(() => b.textContent = "Copy", 1600);
});

// Rise into view, once.
const parts = document.querySelectorAll("h2, h3, h4, main p, .marks button, figure, .wall, pre, table, .install li, .end span, .lead");
const seen = new IntersectionObserver(es => es.forEach(e => { if (e.isIntersecting) { e.target.classList.add("in"); seen.unobserve(e.target); } }), { rootMargin: "0px 0px -6% 0px" });
parts.forEach(p => { if (p.closest(".hero") || p.parentElement.closest(".rise")) return; p.style.setProperty("--d", `${[...p.parentElement.children].indexOf(p) % 4 * 70}ms`); p.classList.add("rise"); seen.observe(p); });
