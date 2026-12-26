// Reads the disc behind the # of the link and hands it to Medium. Everything happens in this browser; nothing is sent or kept.
"use strict";
(async () => {
  const $ = id => document.getElementById(id), root = document.documentElement, german = (navigator.language || "").toLowerCase().startsWith("de"), l = (de, en) => german ? de : en;
  root.lang = german ? "de" : "en";
  // The reflection on the floor.
  const floor = $("mail").cloneNode(true); floor.removeAttribute("id"); floor.classList.add("floor"); $("stage").append(floor);
  if (location.hash === "#card") { root.classList.add("card"); wrap("5B45D6"); return; }
  $("open").textContent = l("In Medium öffnen", "Open in Medium"); $("get").textContent = l("Medium holen", "Get Medium");
  const say = (title, line) => { $("title").textContent = document.title = title; $("line").textContent = line; };
  const hint = text => { $("hint").textContent = text; $("hint").classList.toggle("on", !!text); };
  const broken = () => say(l("Dieser Link ist nicht vollständig", "This link is not complete"), l("Bitte deinen Freund, ihn noch mal zu schicken.", "Ask your friend to send it again."));
  // It turns a little towards the pointer, like something you hold.
  if (matchMedia("(hover: hover) and (prefers-reduced-motion: no-preference)").matches) addEventListener("pointermove", e => {
    $("stage").style.setProperty("--turn", `${(e.clientX / innerWidth - .5) * 16}deg`); $("stage").style.setProperty("--up", `${(.5 - e.clientY / innerHeight) * 9}deg`);
  });

  /** The paper's colour, and two relatives for the background: one step to each side on the colour wheel. */
  function wrap(hex) {
    const [r, g, b] = [0, 2, 4].map(i => parseInt(hex.slice(i, i + 2), 16) / 255), high = Math.max(r, g, b), low = Math.min(r, g, b), d = high - low;
    const h = d === 0 ? 220 : 60 * (high === r ? (g - b) / d + 6 : high === g ? (b - r) / d + 2 : (r - g) / d + 4), s = Math.round(100 * d / (1 - Math.abs(high + low - 1) || 1)), v = Math.round(50 * (high + low));
    root.style.setProperty("--paper", "#" + hex);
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
    // The paper's colour follows from the case or the name, as in Medium itself.
    const own = /^M1-[a-z]+-([0-9A-F]{6})-/.exec(typeof p.design === "string" ? p.design : "");
    const some = ["5B45D6", "2F6BDE", "1FA3A3", "3FA35B", "E8772E", "C9343A", "9A45C9", "DB5A9B"];
    wrap(own ? own[1] : some[new TextEncoder().encode(plain(p.title, 40) || first).reduce((a, b) => a + b, 0) % some.length]);
    root.classList.toggle("gift", gift);
    // What it is stays a surprise until Medium opens it.
    say(gift ? l("Ein Geschenk für dich", "A gift for you") : l("Eine Disc für dich", "A disc for you"),
      from ? l(`${from} hat dir etwas eingepackt.`, `${from} packed something for you.`) : l("Ein Freund hat dir etwas eingepackt.", "A friend packed something for you."));
    ready();
  }
  addEventListener("hashchange", () => location.reload());
  await show();
})();
