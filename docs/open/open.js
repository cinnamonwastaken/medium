// Reads the disc behind the # of the link and hands it to Medium. Everything happens in this browser; nothing is sent or kept.
"use strict";
(async () => {
  const $ = id => document.getElementById(id), root = document.documentElement, german = (navigator.language || "").toLowerCase().startsWith("de"), l = (de, en) => german ? de : en;
  root.lang = german ? "de" : "en";
  // The reflection on the floor.
  const floor = $("mail").cloneNode(true); floor.removeAttribute("id"); floor.classList.add("floor"); $("stage").append(floor);
  // The patterns and words of Medium's own packages (Model/Wrapping.swift, Core/Wrapping.cs): the same three times.
  const tiles = new Map(Object.entries({
    plain: [1000, 1000, ""], play: [125, 200, "M11.1,36.6L48.8,44.3L22.9,72.7ZM73.6,136.6L111.3,144.3L85.4,172.7Z"],
    dots: [100, 100, "M37,25A12,12 0 1 1 13,25A12,12 0 1 1 37,25ZM87,75A12,12 0 1 1 63,75A12,12 0 1 1 87,75Z"], stripes: [100, 100, "M0,50L50,0L100,0L0,100ZM100,50L100,100L50,100Z"],
    hearts: [125, 200, "M31,70C-3,45 11,22 31,38C51,22 65,45 31,70ZM94,170C60,145 74,122 94,138C114,122 128,145 94,170Z"],
    sparkles: [125, 200, "M31,24Q35,46 57,50Q35,54 31,76Q27,54 5,50Q27,46 31,24ZM94,136Q96,148 108,150Q96,152 94,164Q92,152 80,150Q92,148 94,136Z"], checks: [100, 100, "M0,0L50,0L50,50L0,50ZM50,50L100,50L100,100L50,100Z"]
  }));
  if (location.hash === "#card") { root.classList.add("card"); wrap("5B45D6", "play", false); await stick("pad:155,835,230,-12;star:850,820,200,10"); return; }
  $("open").textContent = l("In Medium öffnen", "Open in Medium"); $("get").textContent = l("Medium holen", "Get Medium");
  const say = (title, line) => { $("title").textContent = document.title = title; $("line").textContent = line; };
  const hint = text => { $("hint").textContent = text; $("hint").classList.toggle("on", !!text); };
  const broken = () => say(l("Dieser Link ist nicht vollständig", "This link is not complete"), l("Bitte deinen Freund, ihn noch mal zu schicken.", "Ask your friend to send it again."));
  // It turns a little towards the pointer, like something you hold.
  if (matchMedia("(hover: hover) and (prefers-reduced-motion: no-preference)").matches) addEventListener("pointermove", e => {
    $("stage").style.setProperty("--turn", `${(e.clientX / innerWidth - .5) * 16}deg`); $("stage").style.setProperty("--up", `${(.5 - e.clientY / innerHeight) * 9}deg`);
  });

  /** What sticks on it: "kind:x,y,size,turn;…" in thousandths of the sleeve. Only kinds that Medium itself brings along. */
  async function stick(text) {
    const all = text.slice(0, 4000).split(";").slice(0, 20).map(one => /^([a-z]{1,20}):(-?\d{1,5}),(-?\d{1,5}),(-?\d{1,5}),(-?\d{1,5})$/.exec(one)).filter(Boolean);
    if (!all.length) return;
    let book; try { book = new Map((await (await fetch("stickers.json")).json()).map(k => [k.id, k.parts])); } catch { return; }
    const make = (name, at) => { const n = document.createElementNS("http://www.w3.org/2000/svg", name); for (const k in at) n.setAttribute(k, at[k]); return n; }, within = (v, a, b) => Math.min(Math.max(+v, a), b);
    for (const layer of document.querySelectorAll(".on")) for (const [, kind, x, y, size, turn] of all) {
      const parts = book.get(kind); if (!parts) continue;
      const k = within(size, 100, 1000) * .28 * .86 / 256, g = make("g"), inner = make("g", { transform: `translate(${within(x, 0, 1000) * .28} ${within(y, 0, 1000) * .28}) rotate(${+turn}) scale(${k}) translate(-128 -128)` });
      // The white rim first.
      inner.append(make("path", { d: parts.map(q => q.d).join(""), fill: "#fff", stroke: "#fff", "stroke-width": 30, "stroke-linejoin": "round" }), ...parts.map(q => make("path", { d: q.d, fill: "#" + q.c.replace("#", ""), "fill-rule": "evenodd" })));
      g.append(inner); layer.append(g);
    }
  }

  /** The paper's colour, and two relatives for the background: one step to each side on the colour wheel. */
  function wrap(hex, pattern, bow) {
    const [r, g, b] = [0, 2, 4].map(i => parseInt(hex.slice(i, i + 2), 16) / 255), high = Math.max(r, g, b), low = Math.min(r, g, b), d = high - low;
    const h = d === 0 ? 220 : 60 * (high === r ? (g - b) / d + 6 : high === g ? (b - r) / d + 2 : (r - g) / d + 4), s = Math.round(100 * d / (1 - Math.abs(high + low - 1) || 1)), v = Math.round(50 * (high + low));
    root.style.setProperty("--paper", "#" + hex);
    const [wide, tall, path] = tiles.get(pattern) || tiles.get("plain"), light = r * .3 + g * .59 + b * .11 > 200 / 255;
    $("d").setAttribute("width", wide * .28); $("d").setAttribute("height", tall * .28); $("tile").setAttribute("d", path); $("tile").setAttribute("fill", light ? "#000" : "#fff");
    root.style.setProperty("--ink", (pattern === "stripes" || pattern === "checks" ? .09 : .18) * (light ? .6 : 1)); root.classList.toggle("bowed", bow);
    root.style.setProperty("--near", `hsl(${h - 34} ${s}% ${v}%)`); root.style.setProperty("--far", `hsl(${h + 48} ${s}% ${v}%)`);
    if (["E9BD3C", "F2F2F0", "E8772E"].includes(hex)) root.style.setProperty("--gold", "#C9343A");
  }

  /** Hands the disc to Medium. A browser first asks whether it may; without Medium nothing happens, and then the page says so. */
  function open(address, asked) {
    $("stage").classList.add("opened"); hint(asked ? l("Medium wird geöffnet …", "Opening Medium…") : "");
    let away = false; const gone = () => away = true;
    addEventListener("blur", gone, { once: true }); document.addEventListener("visibilitychange", gone, { once: true });
    // Firefox leaves the page when it does not know an address, except in a frame.
    if (!asked && /firefox/i.test(navigator.userAgent)) { const f = document.createElement("iframe"); f.hidden = true; f.src = address; document.body.append(f); } else location.href = address;
    setTimeout(() => {
      hint(away ? "" : l("Es passiert nichts? Hol dir Medium für Mac oder Windows, starte es einmal und klick dann auf die Disc.", "Nothing happens? Get Medium for Mac or Windows, start it once, then click the disc."));
    }, 3000);
  }
  // What came is a stranger's: limits on everything, and only ever shown as text.
  const plain = (s, most) => typeof s === "string" ? Array.from(s.replace(/[\u0000-\u001f\u007f-\u009f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, " ").trim()).slice(0, most).join("") : "";

  async function unpack(code) {
    const bytes = Uint8Array.from(atob(code.replace(/-/g, "+").replace(/_/g, "/")), c => c.charCodeAt(0));
    const out = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("deflate-raw")).getReader(), parts = [];
    for (let size = 0; ;) {
      const { done, value } = await out.read(); if (done) break;
      size += value.length; if (size > 200000) { out.cancel(); throw new Error("too big"); }
      parts.push(value);
    }
    return JSON.parse(await new Blob(parts).text());
  }

  async function show() {
    const code = /^#(MEDIUM1-)([A-Za-z0-9_+/=-]{8,40000})$/.exec(location.hash);
    if (!code) return broken();
    const address = "medium://open/" + code[1] + code[2].replace(/\+/g, "-").replace(/\//g, "_").replace(/=/g, ""), phone = /android|iphone|ipad|mobile/i.test(navigator.userAgent) || navigator.maxTouchPoints > 1 && /mac/i.test(navigator.platform);
    const ready = () => {
      if (phone) { hint(l("Öffne diesen Link an deinem Mac oder PC: Dort packt Medium ihn aus.", "Open this link on your Mac or PC: Medium unwraps it there.")); return; }
      for (const a of [$("open"), $("stage")]) { a.href = address; a.addEventListener("click", e => { e.preventDefault(); open(address, true); }); }
      $("open").hidden = $("get").hidden = false;
      setTimeout(() => open(address, false), matchMedia("(prefers-reduced-motion: reduce)").matches ? 200 : 1100);   // seen once, then unwrapped
    };
    let p;
    try { p = await unpack(code[2]); } catch (e) { if (typeof DecompressionStream === "undefined") { ready(); return; } return broken(); }
    if (!p || typeof p !== "object" || !["game", "list", "look", "gift"].includes(p.kind)) return broken();
    const from = plain(p.from, 40), first = Array.isArray(p.games) && p.games[0] ? plain(p.games[0].name, 100) : "", gift = p.kind === "gift";
    // The paper as the friend chose it; from an older Medium its colour follows from the case or the name.
    const paper = /^W1-([0-9A-Fa-f]{6})-([a-z]{1,12})-(no)?bow$/.exec(typeof p.wrap === "string" ? p.wrap : "");
    const own = /^M1-[a-z]+-([0-9A-F]{6})-/.exec(typeof p.design === "string" ? p.design : "");
    const some = ["5B45D6", "2F6BDE", "1FA3A3", "3FA35B", "E8772E", "C9343A", "9A45C9", "DB5A9B"];
    if (paper && tiles.has(paper[2])) { wrap(paper[1].toUpperCase(), paper[2], !paper[3]); if (typeof p.on === "string") await stick(p.on); }
    else wrap(own ? own[1] : some[new TextEncoder().encode(plain(p.title, 40) || first).reduce((a, b) => a + b, 0) % some.length], gift ? "play" : "plain", gift);
    // What it is stays a surprise until Medium opens it.
    say(gift ? l("Ein Geschenk für dich", "A gift for you") : l("Eine Disc für dich", "A disc for you"),
      from ? l(`${from} hat dir etwas eingepackt.`, `${from} packed something for you.`) : l("Ein Freund hat dir etwas eingepackt.", "A friend packed something for you."));
    ready();
  }
  addEventListener("hashchange", () => location.reload());
  await show();
})();
