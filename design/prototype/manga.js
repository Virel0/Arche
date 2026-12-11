/* Manga reader: page, panel-by-panel and vertical strip, right to left.
   The panel cutter here is the rule-based one Melete's docs/BOOKS.md plans (step 5): find
   straight empty gutters, cut recursively, order rows top to bottom and panels right to left.
   Melete would run it once on the server and serve the panels in the manifest. */

const PanelCutter = {
  cache: new Map(),
  cut(img) {
    if (this.cache.has(img.src)) return this.cache.get(img.src);
    const W = 220, H = Math.round((img.naturalHeight / img.naturalWidth) * W);
    const c = document.createElement("canvas"); c.width = W; c.height = H;
    const g = c.getContext("2d", { willReadFrequently: true }); g.drawImage(img, 0, 0, W, H);
    const d = g.getImageData(0, 0, W, H).data;
    const lum = new Uint8Array(W * H);
    for (let i = 0; i < W * H; i++) lum[i] = (d[i * 4] * 299 + d[i * 4 + 1] * 587 + d[i * 4 + 2] * 114) / 1000;
    // Gutters are straight lines of plain white or plain black (JJK uses both, even on one page)
    const isW = new Uint8Array(W * H), isB = new Uint8Array(W * H);
    for (let i = 0; i < W * H; i++) { isW[i] = lum[i] > 222 ? 1 : 0; isB[i] = lum[i] < 40 ? 1 : 0; }
    const lineIsGutter = (axis, k, a0, a1) => {
      let w = 0, b = 0;
      for (let t = a0; t < a1; t++) { const i = axis === "row" ? k * W + t : t * W + k; w += isW[i]; b += isB[i]; }
      return Math.max(w, b) / (a1 - a0) > 0.985;
    };
    const trim = (r) => {
      let { x, y, w, h } = r;
      while (h > 2 && lineIsGutter("row", y, x, x + w)) { y++; h--; }
      while (h > 2 && lineIsGutter("row", y + h - 1, x, x + w)) h--;
      while (w > 2 && lineIsGutter("col", x, y, y + h)) { x++; w--; }
      while (w > 2 && lineIsGutter("col", x + w - 1, y, y + h)) w--;
      return { x, y, w, h };
    };
    const split = (r, axis) => {
      const pieces = []; let start = null;
      const len = axis === "row" ? r.h : r.w;
      for (let k = 0; k <= len; k++) {
        const g = k === len || (axis === "row" ? lineIsGutter("row", r.y + k, r.x, r.x + r.w) : lineIsGutter("col", r.x + k, r.y, r.y + r.h));
        if (!g && start === null) start = k;
        if (g && start !== null) {
          if (k - start >= 6) pieces.push(axis === "row" ? { x: r.x, y: r.y + start, w: r.w, h: k - start } : { x: r.x + start, y: r.y, w: k - start, h: r.h });
          start = null;
        }
      }
      return pieces;
    };
    const rec = (r, depth) => {
      r = trim(r);
      if (depth > 6) return [r];
      const rows = split(r, "row");
      if (rows.length > 1) return rows.flatMap((p) => rec(p, depth + 1));
      const cols = split(r, "col");
      if (cols.length > 1) return cols.reverse().flatMap((p) => rec(p, depth + 1)); // right to left
      return [r];
    };
    const page = trim({ x: 0, y: 0, w: W, h: H });
    let panels = rec(page, 0).filter((p) => p.w * p.h > W * H * 0.02);
    if (panels.length <= 1) panels = [page];
    const out = panels.map((p) => ({ x: p.x / W, y: p.y / H, w: p.w / W, h: p.h / H }));
    this.cache.set(img.src, out);
    return out;
  },
};

const MangaReader = {
  open(main, item) {
    const r = Object.create(ReaderProto);
    r.init(main, item);
    return r;
  },
};

const ReaderProto = {
  async init(main, item) {
    this.main = main; this.item = item;
    this.s = Store.settings;
    this.timers = []; this.listeners = [];
    main.innerHTML = `<div class="reader manga" data-chrome="hidden" style="background:var(--night-bg)">
      <div class="view" aria-live="off"></div>
      <div class="soft-line" hidden><span></span></div>
      ${this.chromeHtml()}
    </div>`;
    this.el = main.querySelector(".reader");
    this.view = this.el.querySelector(".view");
    if (!item?.prepared) return this.notPrepared();
    const res = await fetch(MEDIA + item.path + "manifest.json");
    this.m = await res.json();
    this.pages = this.m.readingOrder;
    const saved = Store.progress(item.id);
    this.index = saved?.position ?? 0;
    this.panel = 0;
    this.wire();
    setAccent(await accentFrom(Library.cover(item)));
    this.setMode(this.s.mangaMode, { initial: true });
  },
  destroy() {
    this.stopPlay();
    this.timers.forEach(clearTimeout);
    this.listeners.forEach(([t, e, f]) => t.removeEventListener(e, f, true));
  },
  on(target, ev, fn) { target.addEventListener(ev, fn, true); this.listeners.push([target, ev, fn]); },

  chromeHtml() {
    return `<div class="chrome chrome-top">
        <button class="icon-btn" data-act="back">${icon("back", "Library")}</button>
        <div class="titles"><p class="t-title"></p><p class="t-sub"></p></div>
        <button class="icon-btn" data-act="toc">${icon("list", "Chapters")}</button>
      </div>
      <div class="chrome chrome-bottom">
        <div class="scrub"><span class="s-left"></span>
          <input type="range" class="scrub-dir" min="0" value="0" aria-label="Position in volume">
          <span class="s-right"></span></div>
        <div class="bottom-row">
          <div class="segmented" role="group" aria-label="Reading mode">
            <button data-mode="page">Pages</button><button data-mode="panel">Panels</button><button data-mode="strip">Strip</button>
          </div>
          <span>
            <button class="icon-btn" data-act="play" aria-label="Play">${icon("play")}</button>
            <button class="icon-btn" data-act="settings">${icon("text", "Reading settings")}</button>
          </span>
        </div>
      </div>`;
  },
  notPrepared() {
    this.el.querySelector(".chrome-top .t-title").textContent = this.item ? `${this.item.series}, Vol. ${this.item.volume}` : "";
    this.el.dataset.chrome = "shown";
    this.el.querySelector(".chrome-bottom").hidden = true;
    this.view.innerHTML = `<div class="empty"><h2>Pages not prepared</h2>
      <p>This prototype prepares volumes 4 and 5 in full. Add this volume to FULL_VOLUMES in tools/prepare.py and run it again.</p>
      <button class="btn btn-quiet" data-go="v4">Read Vol. 4 instead</button></div>`;
    this.view.querySelector("[data-go]").addEventListener("click", () => { location.hash = `#/read/manga/${this.item.series.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "")}-v04`; });
    this.el.querySelector('[data-act="back"]').addEventListener("click", () => { location.hash = "#/"; });
  },

  /* ---------- input: tap zones, swipes, keys ---------- */
  wire() {
    const el = this.el;
    let down = null;
    this.on(this.view, "pointerdown", (e) => { down = { x: e.clientX, y: e.clientY, t: Date.now() }; });
    this.on(this.view, "pointerup", (e) => {
      if (!down) return;
      const dx = e.clientX - down.x, dy = e.clientY - down.y; down = null;
      if (this.mode === "strip") { if (Math.abs(dx) < 10 && Math.abs(dy) < 10) this.toggleChrome(); return; }
      if (Math.abs(dx) > 40 && Math.abs(dx) > Math.abs(dy)) return dx > 0 ? this.next() : this.prev(); // RTL: swipe right goes on
      const box = this.view.getBoundingClientRect();
      const fx = (e.clientX - box.left) / box.width;
      if (fx < 0.3) this.next(); else if (fx > 0.7) this.prev(); else this.toggleChrome();
    });
    this.on(document, "keydown", (e) => {
      if (document.querySelector(".sheet")) return;
      if (e.target.matches?.("input")) return;
      const k = e.key;
      if (k === "ArrowLeft" || k === " " || (this.mode === "strip" && k === "ArrowDown")) { e.preventDefault(); this.mode === "strip" ? this.stripBy(1) : this.next(); }
      else if (k === "ArrowRight" || (this.mode === "strip" && k === "ArrowUp")) { e.preventDefault(); this.mode === "strip" ? this.stripBy(-1) : this.prev(); }
      else if (k === "Enter" && e.target === document.body || k === "Escape") { e.preventDefault(); this.toggleChrome(); }
    });
    el.querySelectorAll("[data-mode]").forEach((b) => b.addEventListener("click", () => this.setMode(b.dataset.mode)));
    el.querySelector('[data-act="back"]').addEventListener("click", () => { location.hash = "#/"; });
    el.querySelector('[data-act="toc"]').addEventListener("click", () => this.openToc());
    el.querySelector('[data-act="settings"]').addEventListener("click", () => this.openSettings());
    el.querySelector('[data-act="play"]').addEventListener("click", () => (this.playing ? this.stopPlay() : this.play()));
    const scrub = el.querySelector(".scrub input");
    scrub.max = this.pages.length - 1;
    scrub.addEventListener("input", () => { this.index = Number(scrub.value); this.panel = 0; this.show({ jump: true }); });
    // Anything in the chrome keeps it up; it hides itself after a quiet moment
    el.querySelectorAll(".chrome").forEach((c) => c.addEventListener("pointermove", () => this.holdChrome()));
    this.on(window, "resize", () => this.mode !== "strip" && this.frame(this.current, false));
  },
  toggleChrome(force) {
    const show = force ?? this.el.dataset.chrome === "hidden";
    this.el.dataset.chrome = show ? "shown" : "hidden";
    if (show) this.holdChrome();
  },
  holdChrome() {
    clearTimeout(this.chromeTimer);
    this.chromeTimer = setTimeout(() => { if (!this.el.contains(document.activeElement) || document.activeElement === document.body) this.toggleChrome(false); }, 4000);
  },

  /* ---------- modes ---------- */
  setMode(mode, { initial } = {}) {
    this.stopPlay();
    this.mode = mode; Store.set("mangaMode", mode);
    this.el.querySelectorAll("[data-mode]").forEach((b) => b.setAttribute("aria-pressed", b.dataset.mode === mode));
    this.el.querySelector('[data-act="play"]').hidden = mode === "page";
    this.view.innerHTML = "";
    this.view.style.cssText = "position:absolute;inset:0;overflow:hidden;touch-action:none";
    if (mode === "strip") return this.buildStrip();
    this.layers = [this.layer(), this.layer()];
    this.current = null;
    this.show({ jump: true });
    if (!initial) toast({ page: "Pages", panel: "Panels: one panel at a time, right to left", strip: "Strip: one continuous scroll" }[mode]);
  },
  layer() {
    const l = document.createElement("div");
    l.style.cssText = "position:absolute;inset:0;opacity:0;transition:opacity var(--t-story) var(--ease-story), transform var(--t-story) var(--ease-story)";
    l.innerHTML = `<img alt="" draggable="false" style="position:absolute;left:0;top:0;transform-origin:0 0;will-change:transform,clip-path;transition:transform var(--t-story) var(--ease-story), clip-path var(--t-story) var(--ease-story)">`;
    this.view.append(l);
    return l;
  },

  /* ---------- page and panel modes share one camera ---------- */
  async show({ jump = false, back = false } = {}) {
    const page = this.pages[this.index];
    const src = MEDIA + this.item.path + page.href;
    let img;
    try { img = await this.load(src); }
    catch { return this.failed(); }
    if (this.pages[this.index] !== page) return; // moved on while loading
    const panels = this.mode === "panel" ? PanelCutter.cut(img) : null;
    if (back && panels) this.panel = panels.length - 1;
    const samePage = this.current && this.current.src === src && !jump;
    let layer = this.current?.layer;
    if (!samePage) {
      layer = this.layers.find((l) => l !== this.current?.layer);
      const el = layer.querySelector("img");
      el.style.transition = "none";
      el.src = src; el.alt = `Page ${this.index + 1}`;
      el.style.width = "1000px"; el.style.height = `${(1000 * page.height) / page.width}px`;
    }
    this.current = { src, layer, page, panels };
    this.frame(this.current, !samePage ? false : true);
    if (!samePage) this.crossfade(layer, back);
    this.updateChrome();
    this.prefetch();
    Store.saveProgress(this.item.id, { position: this.index, totalProgression: this.index / (this.pages.length - 1), title: this.chapter().title, href: page.href });
    if (this.playing) this.schedule();
  },
  frame(cur, animate) {
    if (!cur) return;
    const img = cur.layer.querySelector("img");
    const vw = this.view.clientWidth, vh = this.view.clientHeight;
    const bw = 1000, bh = (1000 * cur.page.height) / cur.page.width;
    const rect = cur.panels ? cur.panels[Math.min(this.panel, cur.panels.length - 1)] : { x: 0, y: 0, w: 1, h: 1 };
    const px = rect.x * bw, py = rect.y * bh, pw = rect.w * bw, ph = rect.h * bh;
    const fit = cur.panels && Store.settings.panelFit === "fill" ? Math.max : Math.min;
    let s = fit(vw / pw, vh / ph);
    if (cur.panels) s = Math.min(s, (vw / bw) * 4);
    const tx = vw / 2 - (px + pw / 2) * s, ty = vh / 2 - (py + ph / 2) * s;
    img.style.transition = animate ? "" : "none";
    img.style.transform = `translate(${tx}px, ${ty}px) scale(${s})`;
    // Hide everything outside the panel: full bleed, no gutters, no neighbours
    img.style.clipPath = cur.panels ? `inset(${py}px ${bw - px - pw}px ${bh - py - ph}px ${px}px)` : "none";
    if (!animate) void img.offsetWidth, (img.style.transition = "");
    this.drift(img, tx, ty, s, cur);
  },
  // A slow push-in while a panel holds, the "living frame" without animating the art
  drift(img, tx, ty, s, cur) {
    clearTimeout(this.driftTimer);
    if (!cur.panels || matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    this.driftTimer = setTimeout(() => {
      const vw = this.view.clientWidth, vh = this.view.clientHeight, k = 1.035;
      img.style.transition = "transform 6s linear";
      img.style.transform = `translate(${vw / 2 - (vw / 2 - tx) * k}px, ${vh / 2 - (vh / 2 - ty) * k}px) scale(${s * k})`;
    }, 750);
  },
  crossfade(layer, back) {
    const other = this.layers.find((l) => l !== layer);
    const mode = Store.settings.transition;
    layer.style.zIndex = 2; other.style.zIndex = 1;
    if (mode === "none") { layer.style.transition = "none"; layer.style.opacity = 1; other.style.opacity = 0; return; }
    layer.style.transition = "none";
    layer.style.opacity = 0;
    layer.style.transform = mode === "slide" ? `translateX(${back ? 30 : -30}%)` : "scale(1.015)";
    void layer.offsetWidth;
    layer.style.transition = "";
    layer.style.opacity = 1; layer.style.transform = "none";
    other.style.opacity = 0;
  },
  load(src) {
    return new Promise((res, rej) => { const i = new Image(); i.onload = () => res(i); i.onerror = rej; i.src = src; });
  },
  prefetch() { for (let k = 1; k <= 3; k++) { const p = this.pages[this.index + k]; if (p) new Image().src = MEDIA + this.item.path + p.href; } },
  failed() {
    const box = document.createElement("div"); box.className = "empty";
    box.innerHTML = `<h2>This page didn't load</h2><p>Check the connection to Melete, then try again.</p><button class="btn btn-quiet">Try again</button>`;
    box.querySelector("button").addEventListener("click", () => { box.remove(); this.show({ jump: true }); });
    this.view.append(box);
  },
  next() {
    const panels = this.current?.panels;
    if (panels && this.panel < panels.length - 1) { this.panel++; return this.show(); }
    if (this.index >= this.pages.length - 1) { this.stopPlay(); return this.endOfVolume(); }
    this.index++; this.panel = 0; this.show({ jump: true });
  },
  prev() {
    if (this.current?.panels && this.panel > 0) { this.panel--; return this.show(); }
    if (this.index === 0) return;
    this.index--; this.panel = 0; this.show({ jump: true, back: true });
  },
  endOfVolume() {
    const next = Library.items.find((i) => i.series === this.item.series && i.volume > this.item.volume);
    openSheet("End of volume", (body) => {
      body.innerHTML = next
        ? `<p>Next in your library: ${esc(next.series)}, Vol. ${next.volume}.</p><button class="btn" data-first>${icon("play")} Read Vol. ${next.volume}</button>`
        : `<p>That's the last volume in your library.</p>`;
      body.querySelector("[data-first]")?.addEventListener("click", () => { location.hash = `#/read/manga/${next.id}`; });
    });
  },
  chapter(index = this.index) { return [...this.m.toc].reverse().find((c) => c.start <= index) || this.m.toc[0]; },
  updateChrome() {
    const ch = this.chapter();
    const chEnd = (this.m.toc[this.m.toc.indexOf(ch) + 1]?.start ?? this.pages.length) - 1;
    const left = chEnd - this.index;
    this.el.querySelector(".t-title").textContent = `${this.item.series}, Vol. ${this.item.volume}`;
    this.el.querySelector(".t-sub").textContent = ch.title;
    this.el.querySelector(".scrub input").value = this.index;
    this.el.querySelector(".scrub input").setAttribute("aria-valuetext", Store.settings.pageNumbers ? `Page ${this.index + 1} of ${this.pages.length}` : `${ch.title}`);
    // Time, not page numbers, unless asked
    this.el.querySelector(".s-left").textContent = left > 0 ? `${minutesText((left * SECONDS_PER_PAGE) / 60)} left in chapter` : "Last page of chapter";
    this.el.querySelector(".s-right").textContent = Store.settings.pageNumbers ? `${this.index + 1} / ${this.pages.length}` : "";
    const line = this.el.querySelector(".soft-line");
    line.hidden = !Store.settings.progressLine;
    line.firstElementChild.style.width = `${(this.index / (this.pages.length - 1)) * 100}%`;
    line.style.direction = "rtl";
  },

  /* ---------- autoplay: controlled timing so the eyes don't have to decide ---------- */
  play() {
    this.playing = true;
    const b = this.el.querySelector('[data-act="play"]');
    b.innerHTML = icon("pause"); b.setAttribute("aria-label", "Pause");
    this.toggleChrome(false);
    if (this.mode === "strip") return this.stripPlay();
    this.schedule();
  },
  stopPlay() {
    this.playing = false;
    clearTimeout(this.playTimer); cancelAnimationFrame(this.raf);
    const b = this.el?.querySelector('[data-act="play"]');
    if (b) { b.innerHTML = icon("play"); b.setAttribute("aria-label", "Play"); }
  },
  schedule() {
    clearTimeout(this.playTimer);
    // Stand-in for Melete's time per panel (from how much text it holds): bigger panels hold longer
    const r = this.current?.panels?.[this.panel];
    const base = r ? 1800 + 4200 * Math.sqrt(r.w * r.h) : 6000;
    this.playTimer = setTimeout(() => this.next(), base / Store.settings.pace);
  },

  /* ---------- strip: one continuous vertical flow ---------- */
  buildStrip() {
    this.view.style.cssText = "position:absolute;inset:0;overflow-y:auto;scrollbar-width:none;touch-action:pan-y";
    const col = document.createElement("div");
    col.style.cssText = "max-width:820px;margin:0 auto";
    col.innerHTML = this.pages.map((p, i) => `<div data-i="${i}" style="aspect-ratio:${p.width}/${p.height};background:var(--page-placeholder)">
      <img alt="Page ${i + 1}" loading="lazy" src="${MEDIA + this.item.path + p.href}" style="width:100%;height:100%;object-fit:contain"></div>`).join("");
    this.view.append(col);
    const target = col.children[this.index];
    this.view.scrollTop = target.offsetTop;
    const io = new IntersectionObserver((entries) => {
      for (const e of entries) if (e.isIntersecting) {
        this.index = Number(e.target.dataset.i);
        this.updateChrome();
        Store.saveProgress(this.item.id, { position: this.index, totalProgression: this.index / (this.pages.length - 1), title: this.chapter().title });
      }
    }, { root: this.view, threshold: 0.5 });
    [...col.children].forEach((c) => io.observe(c));
    this.listeners.push([{ removeEventListener: () => io.disconnect() }, "", null]);
    this.updateChrome();
  },
  stripBy(dir) { this.view.scrollBy({ top: dir * this.view.clientHeight * 0.85, behavior: "smooth" }); },
  stripPlay() {
    let last = performance.now();
    const step = (t) => {
      if (!this.playing) return;
      this.view.scrollTop += ((t - last) / 1000) * 60 * Store.settings.pace; // px per second
      last = t;
      this.raf = requestAnimationFrame(step);
    };
    this.raf = requestAnimationFrame(step);
  },

  /* ---------- sheets ---------- */
  openToc() {
    openSheet("Chapters", (body) => {
      const cur = this.chapter();
      body.innerHTML = `<ul class="toc">${this.m.toc.map((c) => `<li><button data-start="${c.start}" ${c === cur ? 'aria-current="true"' : ""}>
        <span>${esc(c.title)}</span></button></li>`).join("")}</ul>`;
      body.querySelectorAll("[data-start]").forEach((b, i) => { if (i === this.m.toc.indexOf(cur)) b.dataset.first = ""; b.addEventListener("click", () => {
        this.index = Number(b.dataset.start); this.panel = 0;
        document.querySelector(".sheet [data-close]").click();
        this.mode === "strip" ? this.setMode("strip") : this.show({ jump: true });
      }); });
    });
  },
  openSettings() {
    openSheet("Reading", (body) => {
      body.append(
        settingChoice("transition", "Page turn", [["fade", "Fade"], ["slide", "Slide"], ["none", "Cut"]]),
        settingChoice("panelFit", "Panels", [["contain", "Whole panel"], ["fill", "Fill screen"]], () => this.frame(this.current, true)),
        settingRange("pace", "Play speed", 0.5, 2, 0.25, null, (v) => `${v}×`),
        settingSwitch("pageNumbers", "Show page numbers", "Time left is shown either way", () => this.updateChrome()),
        settingSwitch("progressLine", "Thin progress line while reading", null, () => this.updateChrome()),
      );
      const h = document.createElement("h3"); h.textContent = "Coming with Melete's models";
      const p = document.createElement("p");
      p.textContent = "Sound for sound effects, speech bubbles that appear in turn, and depth for a slight parallax need Melete to find bubbles, lettering and depth on each page (steps 7 and 8 of its plan).";
      body.append(h, p);
    });
  },
};
