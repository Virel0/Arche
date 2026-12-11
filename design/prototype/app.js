/* Arche design prototype: shell, library, series, shared pieces.
   Data comes from ../media/, written by tools/prepare.py in the shapes Melete's
   docs/BOOKS.md proposes (Divina and WebPub manifests). Nothing here talks to a server. */

const MEDIA = "../"; // item paths in library.json start with media/

const Icons = {
  back: '<path d="M15 18l-6-6 6-6"/>',
  close: '<path d="M6 6l12 12M18 6L6 18"/>',
  list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
  text: '<path d="M4 20l5-14 5 14M6 15h6M15 20l3-8 3 8M16 17h4"/>',
  play: '<path class="icon-fill" d="M7 4.5v15l12-7.5z"/>',
  pause: '<path d="M8 5v14M16 5v14"/>',
  headphones: '<path d="M3 18v-6a9 9 0 0118 0v6"/><path d="M21 19a2 2 0 01-2 2h-1v-6h3zM3 19a2 2 0 002 2h1v-6H3z"/>',
  sound: '<path d="M11 5L6 9H2v6h4l5 4zM15.5 8.5a5 5 0 010 7M19 5a10 10 0 010 14"/>',
  download: '<path d="M12 3v12M7 10l5 5 5-5M5 21h14"/>',
};
const icon = (name, label) =>
  `<svg class="icon" viewBox="0 0 24 24" ${label ? `role="img" aria-label="${label}"` : 'aria-hidden="true"'}>${Icons[name]}</svg>`;

const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

/* ---------- stores: settings and progress (progress is a Readium-style Locator) ---------- */
const Store = {
  defaults: {
    theme: "night", size: 19, leading: 1.6, font: "Charter",
    atmosphere: true, sound: false, volume: 0.4, transition: "fade",
    mangaMode: "page", panelFit: "contain", autoPlay: false, pace: 1,
    progressLine: false, pageNumbers: false, device: "iphone",
  },
  get settings() { return { ...this.defaults, ...JSON.parse(localStorage.getItem("thx.settings") || "{}") }; },
  set(key, value) {
    const s = this.settings; s[key] = value;
    localStorage.setItem("thx.settings", JSON.stringify(s));
  },
  progress(id) { return JSON.parse(localStorage.getItem("thx.progress") || "{}")[id]; },
  saveProgress(id, locator) {
    const all = JSON.parse(localStorage.getItem("thx.progress") || "{}");
    all[id] = { ...locator, modified: new Date().toISOString(), device: "This iPhone" };
    localStorage.setItem("thx.progress", JSON.stringify(all));
  },
  lastRead() {
    const all = JSON.parse(localStorage.getItem("thx.progress") || "{}");
    return Object.entries(all).sort((a, b) => b[1].modified.localeCompare(a[1].modified))[0];
  },
};

/* ---------- the accent comes from the cover, as Aoide takes it from album art ---------- */
const accentCache = new Map();
async function accentFrom(src) {
  if (accentCache.has(src)) return accentCache.get(src);
  const img = new Image();
  img.src = src;
  try { await img.decode(); } catch { return null; }
  const c = document.createElement("canvas"); c.width = 24; c.height = 36;
  const g = c.getContext("2d"); g.drawImage(img, 0, 0, 24, 36);
  const d = g.getImageData(0, 0, 24, 36).data;
  let best = null, bestScore = -1;
  // Bucket by hue and keep the most common saturated colour
  const buckets = new Map();
  for (let i = 0; i < d.length; i += 4) {
    const [h, s, l] = rgbToHsl(d[i], d[i + 1], d[i + 2]);
    if (s < 0.25 || l < 0.15 || l > 0.9) continue;
    const k = Math.round(h * 18);
    const b = buckets.get(k) || { n: 0, h: 0, s: 0 };
    b.n++; b.h += h; b.s += s; buckets.set(k, b);
  }
  for (const b of buckets.values()) if (b.n > bestScore) { bestScore = b.n; best = b; }
  // Lightness fixed high enough to keep 4.5:1 on the dark background
  const accent = best ? `hsl(${Math.round((best.h / best.n) * 360)} ${Math.round(Math.min(0.75, best.s / best.n) * 100)}% 68%)` : null;
  accentCache.set(src, accent);
  return accent;
}
function rgbToHsl(r, g, b) {
  r /= 255; g /= 255; b /= 255;
  const max = Math.max(r, g, b), min = Math.min(r, g, b), l = (max + min) / 2;
  if (max === min) return [0, 0, l];
  const d = max - min, s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  const h = max === r ? (g - b) / d + (g < b ? 6 : 0) : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [h / 6, s, l];
}

/* ---------- toast (one live region) ---------- */
let toastTimer;
function toast(message) {
  const t = document.getElementById("toast");
  t.textContent = message; t.classList.add("show");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.remove("show"), 3200);
}

/* ---------- sheets: focus moves in, stays, Escape closes, focus returns ---------- */
function openSheet(title, build, { onClose } = {}) {
  const device = document.querySelector(".device");
  const opener = document.activeElement;
  const backdrop = document.createElement("div"); backdrop.className = "sheet-backdrop";
  const sheet = document.createElement("div");
  sheet.className = "sheet"; sheet.setAttribute("role", "dialog"); sheet.setAttribute("aria-modal", "true");
  sheet.setAttribute("aria-label", title);
  sheet.innerHTML = `<div class="grabber" aria-hidden="true"></div>
    <div class="sheet-head"><h2>${esc(title)}</h2><button class="icon-btn" data-close>${icon("close", "Close")}</button></div>`;
  const body = document.createElement("div"); sheet.append(body);
  build(body);
  const close = () => {
    backdrop.remove(); sheet.remove(); document.removeEventListener("keydown", onKey, true);
    onClose?.(); opener?.focus?.();
  };
  const onKey = (e) => {
    if (e.key === "Escape") { e.stopPropagation(); close(); }
    if (e.key === "Tab") {
      const f = [...sheet.querySelectorAll("button, input, select, [tabindex]")].filter((x) => !x.disabled);
      if (!f.length) return;
      if (e.shiftKey && document.activeElement === f[0]) { e.preventDefault(); f.at(-1).focus(); }
      else if (!e.shiftKey && document.activeElement === f.at(-1)) { e.preventDefault(); f[0].focus(); }
    }
    e.stopPropagation();
  };
  backdrop.addEventListener("click", close);
  sheet.querySelector("[data-close]").addEventListener("click", close);
  document.addEventListener("keydown", onKey, true);
  device.append(backdrop, sheet);
  (sheet.querySelector("input, select, [data-first]") || sheet.querySelector("[data-close]")).focus();
  return close;
}

/* A settings row: a switch or a range, wired to the store */
function settingSwitch(key, label, hint, onChange) {
  const id = `s-${key}`;
  const row = document.createElement("div"); row.className = "field";
  row.innerHTML = `<label for="${id}">${esc(label)}${hint ? `<small>${esc(hint)}</small>` : ""}</label>
    <input class="switch" type="checkbox" role="switch" id="${id}" ${Store.settings[key] ? "checked" : ""}>`;
  row.querySelector("input").addEventListener("change", (e) => { Store.set(key, e.target.checked); onChange?.(e.target.checked); });
  return row;
}
function settingRange(key, label, min, max, step, onChange, format = (v) => v) {
  const id = `s-${key}`;
  const row = document.createElement("div"); row.className = "field";
  row.innerHTML = `<label for="${id}">${esc(label)} <small aria-hidden="true">${format(Store.settings[key])}</small></label>
    <input type="range" id="${id}" min="${min}" max="${max}" step="${step}" value="${Store.settings[key]}">`;
  const small = row.querySelector("small");
  row.querySelector("input").addEventListener("input", (e) => {
    const v = Number(e.target.value); Store.set(key, v); small.textContent = format(v); onChange?.(v);
  });
  return row;
}
function settingChoice(key, label, options, onChange) {
  const row = document.createElement("div"); row.className = "field";
  row.innerHTML = `<span class="label" id="l-${key}">${esc(label)}</span><div class="segmented" role="group" aria-labelledby="l-${key}">
    ${options.map(([v, l]) => `<button data-v="${v}" aria-pressed="${Store.settings[key] === v}">${esc(l)}</button>`).join("")}</div>`;
  row.querySelectorAll("button").forEach((b) => b.addEventListener("click", () => {
    Store.set(key, b.dataset.v);
    row.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", x === b));
    onChange?.(b.dataset.v);
  }));
  return row;
}

/* ---------- library ---------- */
const Library = {
  items: [],
  async load() {
    const res = await fetch(MEDIA + "media/library.json");
    if (!res.ok) throw new Error("library");
    this.items = await res.json();
  },
  get(id) { return this.items.find((i) => i.id === id); },
  cover(item) { return MEDIA + item.path + "cover.jpg"; },
  series() {
    const map = new Map();
    for (const i of this.items) {
      const key = i.series || i.title;
      if (!map.has(key)) map.set(key, { name: key, kind: i.kind, items: [] });
      map.get(key).items.push(i);
    }
    for (const s of map.values()) s.items.sort((a, b) => (a.volume ?? a.position) - (b.volume ?? b.position));
    return [...map.values()];
  },
  label(item) { return item.kind === "manga" ? `Vol. ${item.volume}` : item.title; },
  open(item) { location.hash = `#/read/${item.kind}/${item.id}`; },
};

/* Time left, from words and a reading speed (Melete would learn each person's) */
const WPM = 250, SECONDS_PER_PAGE = 20;
function minutesText(min) {
  if (min < 1) return "Less than a minute";
  if (min < 60) return `${Math.round(min)} min`;
  const h = Math.floor(min / 60), m = Math.round(min % 60);
  return m ? `${h} h ${m} min` : `${h} h`;
}
function timeLeft(item, p) {
  if (item.kind === "manga") return minutesText(((item.pages - (p?.position ?? 0)) * SECONDS_PER_PAGE) / 60) + " left";
  return minutesText((item.words * (1 - (p?.totalProgression ?? 0))) / WPM) + " left";
}

/* ---------- Home ---------- */
async function renderHome(main) {
  const last = Store.lastRead();
  const heroItem = last ? Library.get(last[0]) : Library.items.find((i) => i.kind === "manga" && i.prepared);
  const p = last?.[1];
  main.innerHTML = `<div class="screen home">
    <section class="hero" aria-labelledby="hero-title">
      <img class="hero-art" src="${heroItem.kind === "book" ? MEDIA + heroItem.path + "cover-large.jpg" : MEDIA + heroItem.path + "p000.jpg"}" alt="">
      <div class="hero-body">
        <p class="hero-kicker">${last ? "Continue" : "New in your library"}</p>
        <h1 class="hero-title" id="hero-title">${esc(heroItem.kind === "manga" ? `${heroItem.series}, Vol. ${heroItem.volume}` : heroItem.title)}</h1>
        <p class="hero-meta">${last ? `${esc(p.title || "")}${p.title ? ". " : ""}${timeLeft(heroItem, p)}` : esc(heroItem.author || `${heroItem.pages} pages`)}</p>
        <button class="btn" data-open="${heroItem.id}">${icon("play")} ${last ? "Continue reading" : "Start reading"}</button>
      </div>
    </section>
    ${Library.series().map((s) => `
      <section class="shelf" aria-labelledby="sh-${slug(s.name)}">
        <div class="shelf-head"><h2 id="sh-${slug(s.name)}">${esc(s.name)}</h2>
          <button class="link" data-series="${esc(s.name)}">See all</button></div>
        <div class="row">${s.items.map(tile).join("")}</div>
      </section>`).join("")}
  </div>`;
  wireTiles(main);
  main.querySelector("[data-open]").addEventListener("click", () => Library.open(heroItem));
  main.querySelectorAll("[data-series]").forEach((b) => b.addEventListener("click", () => { location.hash = `#/series/${slug(b.dataset.series)}`; }));
  setAccent(await accentFrom(Library.cover(heroItem)));
}
const slug = (s) => s.toLowerCase().replace(/[^a-z0-9]+/g, "-");
function tile(item) {
  const p = Store.progress(item.id);
  const frac = p ? (item.kind === "manga" ? p.position / item.pages : p.totalProgression) : 0;
  const sub = item.kind === "manga" ? `${item.year}` : item.author;
  return `<button class="tile" data-id="${item.id}">
    <img class="tile-cover" src="${Library.cover(item)}" alt="" loading="lazy">
    <p class="tile-title">${esc(Library.label(item))}</p>
    <p class="tile-sub">${esc(p ? timeLeft(item, p) : sub)}</p>
    ${p ? `<div class="tile-progress" aria-hidden="true"><span style="width:${Math.round(frac * 100)}%"></span></div>` : ""}
  </button>`;
}
function wireTiles(root) {
  root.querySelectorAll(".tile[data-id]").forEach((t) => t.addEventListener("click", () => Library.open(Library.get(t.dataset.id))));
}

/* ---------- Series ---------- */
async function renderSeries(main, key) {
  const s = Library.series().find((x) => slug(x.name) === key);
  if (!s) { location.hash = "#/"; return; }
  const first = s.items[0];
  const isManga = s.kind === "manga";
  // Volumes missing between the first and last owned (series length would come from MangaUpdates)
  const owned = new Set(s.items.map((i) => i.volume));
  const max = isManga ? Math.max(...owned) : 0;
  const slots = isManga ? Array.from({ length: max }, (_, i) => i + 1) : [];
  const requested = JSON.parse(localStorage.getItem("thx.requested") || "[]");
  main.innerHTML = `<div class="screen">
    <div class="topbar"><button class="icon-btn" data-back>${icon("back", "Library")}</button><h1>${esc(s.name)}</h1></div>
    <div class="series-head">
      <img src="${Library.cover(first)}" alt="">
      <div><h2>${esc(s.name)}</h2>
        <p>${isManga ? `${s.items.length} of ${max}+ volumes. Read right to left` : `${esc(first.author)}. ${s.items.length} books`}</p>
        <p>${isManga ? "" : "No audiobooks linked yet"}</p>
      </div>
    </div>
    ${isManga ? `<p class="notice">Volumes you don't have are shown so the gaps are clear. Requesting one asks Melete to find it, as for films and music.</p>` : ""}
    <div class="grid">
      ${isManga ? slots.map((v) => owned.has(v) ? tile(s.items.find((i) => i.volume === v)) : ghost(v, requested.includes(`${s.name}#${v}`))).join("") : s.items.map(tile).join("")}
    </div>
  </div>`;
  main.querySelector("[data-back]").addEventListener("click", () => { location.hash = "#/"; });
  wireTiles(main);
  main.querySelectorAll("[data-request]").forEach((b) => b.addEventListener("click", () => {
    const k = `${s.name}#${b.dataset.request}`;
    if (!requested.includes(k)) requested.push(k);
    localStorage.setItem("thx.requested", JSON.stringify(requested));
    b.textContent = "Requested"; b.setAttribute("aria-pressed", "true"); b.disabled = true;
    toast(`Requested ${s.name}, Vol. ${b.dataset.request}. (Prototype: nothing was sent.)`);
  }));
  setAccent(await accentFrom(Library.cover(first)));
}
function ghost(v, requested) {
  return `<div class="tile"><div class="ghost" aria-hidden="true">Vol. ${v}</div>
    <p class="tile-title">Vol. ${v}</p><p class="tile-sub">Not in your library</p>
    <div class="ghost-actions"><button class="chip" data-request="${v}" ${requested ? 'aria-pressed="true" disabled' : ""}
      aria-label="Request volume ${v}">${requested ? "Requested" : "Request"}</button></div></div>`;
}

function setAccent(color) {
  const d = document.querySelector(".device");
  if (color) d.style.setProperty("--accent", color); else d.style.removeProperty("--accent");
}

/* ---------- shell ---------- */
const App = {
  async start() {
    const main = document.getElementById("main");
    const stage = document.createElement("div"); stage.className = "stage";
    stage.innerHTML = `<div class="device-switch" role="group" aria-label="Device size">
      <button data-size="iphone">iPhone</button><button data-size="ipad">iPad</button></div>
      <div class="device"></div>`;
    document.body.insertBefore(stage, main);
    const device = stage.querySelector(".device");
    device.append(main);
    const applySize = () => {
      device.dataset.size = Store.settings.device;
      // Keep the device at its real size in CSS pixels, so layout matches the phone; zoom to fit
      const h = Store.settings.device === "ipad" ? 1180 : 852, w = Store.settings.device === "ipad" ? 820 : 393;
      device.style.zoom = Math.min(1, (innerHeight - 100) / h, (innerWidth - 48) / w);
      stage.querySelectorAll("[data-size]").forEach((b) => b.setAttribute("aria-pressed", b.dataset.size === Store.settings.device));
    };
    stage.querySelectorAll("[data-size]").forEach((b) => b.addEventListener("click", () => { Store.set("device", b.dataset.size); applySize(); window.dispatchEvent(new Event("resize")); }));
    applySize();
    window.addEventListener("resize", applySize);
    try { await Library.load(); }
    catch {
      main.innerHTML = `<div class="empty"><h2>Your library didn't load</h2>
        <p>Run tools/prepare.py, then serve the design folder (see DESIGN.md).</p></div>`;
      return;
    }
    window.addEventListener("hashchange", () => this.route());
    this.route();
  },
  current: null,
  route() {
    this.current?.destroy?.();
    this.current = null;
    const main = document.getElementById("main");
    const [, view, a, b] = location.hash.split("/");
    main.innerHTML = "";
    if (view === "series") renderSeries(main, a);
    else if (view === "read" && a === "manga") this.current = MangaReader.open(main, Library.get(b));
    else if (view === "read" && a === "book") this.current = BookReader.open(main, Library.get(b));
    else renderHome(main);
    main.focus({ preventScroll: true });
  },
};
