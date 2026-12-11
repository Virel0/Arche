/* Book reader: quiet literary typography, continuous flow, time instead of page numbers,
   chapter-break art from the book's own illustrations, atmosphere by mood, ambient sound,
   and a read-along preview. */

/* Moods are Melete's job (set by hand or read by its local model). These are placeholders,
   cycled by chapter, only to show what the app does with them. */
const MOODS = ["calm", "tense", "warm", "dark"];
const moodOf = (i) => MOODS[i % MOODS.length];

/* ---------- ambient sound, made in the browser so the prototype ships no recordings ---------- */
const Ambience = {
  ctx: null, beds: {},
  start() {
    if (this.ctx) return;
    this.ctx = new AudioContext();
    this.master = this.ctx.createGain(); this.master.gain.value = 0; this.master.connect(this.ctx.destination);
    this.beds.rain = this.bed("rain"); this.beds.wind = this.bed("wind");
  },
  noise(brown) {
    const len = this.ctx.sampleRate * 4, buf = this.ctx.createBuffer(1, len, this.ctx.sampleRate), d = buf.getChannelData(0);
    let last = 0;
    for (let i = 0; i < len; i++) { const w = Math.random() * 2 - 1; d[i] = brown ? (last = (last + 0.02 * w) / 1.02) * 3.5 : w; }
    const src = this.ctx.createBufferSource(); src.buffer = buf; src.loop = true; src.start();
    return src;
  },
  bed(kind) {
    const src = this.noise(kind === "wind");
    const f = this.ctx.createBiquadFilter();
    f.type = kind === "rain" ? "bandpass" : "lowpass";
    f.frequency.value = kind === "rain" ? 1400 : 260; f.Q.value = kind === "rain" ? 0.6 : 0.8;
    const g = this.ctx.createGain(); g.gain.value = 0;
    src.connect(f).connect(g).connect(this.master);
    if (kind === "wind") { // slow swell
      const lfo = this.ctx.createOscillator(), lg = this.ctx.createGain();
      lfo.frequency.value = 0.07; lg.gain.value = 120; lfo.connect(lg).connect(f.frequency); lfo.start();
    }
    return g;
  },
  // Each mood gets a mix; changes fade over a few seconds so nothing cuts
  set(mood, on, volume) {
    if (!on) { if (this.ctx) this.master.gain.setTargetAtTime(0, this.ctx.currentTime, 0.8); return; }
    this.start(); this.ctx.resume();
    const mix = { calm: [0.5, 0.1], warm: [0.25, 0.05], tense: [0.1, 0.6], dark: [0.05, 0.9] }[mood];
    const t = this.ctx.currentTime;
    this.beds.rain.gain.setTargetAtTime(mix[0], t, 1.2);
    this.beds.wind.gain.setTargetAtTime(mix[1], t, 1.2);
    this.master.gain.setTargetAtTime(volume * 0.5, t, 0.8);
  },
};

const BookReader = {
  open(main, item) { const r = Object.create(BookProto); r.init(main, item); return r; },
};

const BookProto = {
  async init(main, item) {
    this.main = main; this.item = item; this.listeners = [];
    main.innerHTML = `<div class="reader book" data-chrome="hidden">
      <div class="atmosphere" aria-hidden="true"></div>
      <div class="page" tabindex="-1"><article class="prose"></article></div>
      <div class="chapter-break" hidden aria-hidden="true"><img alt=""><p></p></div>
      <div class="soft-line" hidden><span></span></div>
      <div class="chrome chrome-top">
        <button class="icon-btn" data-act="back">${icon("back", "Library")}</button>
        <div class="titles"><p class="t-title"></p><p class="t-sub"></p></div>
        <button class="icon-btn" data-act="toc">${icon("list", "Contents")}</button>
      </div>
      <div class="chrome chrome-bottom">
        <div class="scrub"><span class="s-left"></span><span class="s-right"></span></div>
        <div class="bottom-row">
          <button class="btn btn-quiet" data-act="listen">${icon("headphones")} Listen</button>
          <span>
            <button class="icon-btn" data-act="sound" aria-pressed="false">${icon("sound", "Ambient sound")}</button>
            <button class="icon-btn" data-act="settings">${icon("text", "Text and atmosphere")}</button>
          </span>
        </div>
      </div>
    </div>`;
    this.el = main.querySelector(".reader");
    this.pageEl = this.el.querySelector(".page");
    this.prose = this.el.querySelector(".prose");
    const res = await fetch(MEDIA + item.path + "manifest.json");
    this.m = await res.json();
    this.applyStyle();
    this.wire();
    setAccent(await accentFrom(Library.cover(item)));
    const saved = Store.progress(item.id);
    const start = saved ? this.m.toc.findIndex((c) => c.href === saved.href) : this.firstStoryChapter();
    await this.loadChapter(Math.max(0, start), { progression: saved?.progression ?? 0, ceremony: !saved });
  },
  destroy() {
    speechSynthesis.cancel();
    Ambience.set(null, false);
    this.listeners.forEach(([t, e, f]) => t.removeEventListener(e, f, true));
  },
  on(t, e, f) { t.addEventListener(e, f, true); this.listeners.push([t, e, f]); },
  firstStoryChapter() {
    const i = this.m.toc.findIndex((c) => /prologue|^1$|chapter 1\b/i.test(c.title));
    return i >= 0 ? i : 0;
  },

  /* ---------- text ---------- */
  async loadChapter(i, { progression = 0, ceremony = true } = {}) {
    this.ci = i;
    const ch = this.m.toc[i];
    const data = await (await fetch(MEDIA + this.item.path + ch.href)).json();
    this.blocks = data.blocks;
    const art = data.blocks.find((b) => b.t === "img");
    if (ceremony && Store.settings.transition !== "none") await this.chapterBreak(ch, art);
    let words = 0;
    const html = data.blocks.map((b) => {
      if (b.t === "img") return `<figure><img src="${MEDIA + this.item.path + b.src}" alt="" style="aspect-ratio:${b.w}/${b.h}" loading="lazy"></figure>`;
      if (b.t === "break") return `<hr>`;
      const text = esc(b.x).replace(/\u0001/g, "<i>").replace(/\u0002/g, "</i>");
      const w = b.x.split(/\s+/).length; words += w;
      return b.t === "h" ? `<h2 data-w="${w}">${text}</h2>` : `<p data-w="${w}">${text}</p>`;
    }).join("");
    const next = this.m.toc[i + 1];
    this.prose.innerHTML = `${/^\d+$/.test(ch.title) ? `<p class="chapter-no" aria-hidden="true">${esc(ch.title)}</p>` : ""}${html}
      <nav class="chapter-end" aria-label="Chapter end">${next
        ? `<button class="btn btn-quiet" data-next>Continue to ${esc(this.chapterName(next))}</button>`
        : `<p>The end. ${esc(this.item.title)}.</p>`}</nav>`;
    this.prose.querySelector("[data-next]")?.addEventListener("click", () => this.loadChapter(i + 1));
    this.chapterWords = words;
    this.pageEl.scrollTop = progression * (this.pageEl.scrollHeight - this.pageEl.clientHeight);
    this.setMood();
    this.update();
  },
  chapterName(ch) { return /^\d+$/.test(ch.title) ? `Chapter ${ch.title}` : ch.title; },
  // Brief full-screen art at a chapter break: the chapter's own illustration, else the cover
  chapterBreak(ch, art) {
    const brk = this.el.querySelector(".chapter-break");
    const img = brk.querySelector("img");
    img.src = art ? MEDIA + this.item.path + art.src : MEDIA + this.item.path + "cover-large.jpg";
    img.classList.toggle("is-cover", !art);
    brk.querySelector("p").textContent = this.chapterName(ch);
    brk.hidden = false; void brk.offsetWidth; brk.classList.add("on");
    return new Promise((done) => {
      const finish = () => {
        clearTimeout(t); brk.removeEventListener("click", finish);
        brk.classList.remove("on");
        setTimeout(() => { brk.hidden = true; }, 700);
        done();
      };
      const t = setTimeout(finish, matchMedia("(prefers-reduced-motion: reduce)").matches ? 900 : 2600);
      brk.addEventListener("click", finish);
    });
  },

  /* ---------- look ---------- */
  applyStyle() {
    const s = Store.settings;
    this.el.dataset.theme = s.theme;
    this.el.style.setProperty("--read-size", `${s.size}px`);
    this.el.style.setProperty("--read-leading", s.leading);
    this.el.style.setProperty("--read-font", { Charter: '"Charter", Georgia, serif', Iowan: '"Iowan Old Style", Georgia, serif', Georgia: "Georgia, serif" }[s.font]);
    this.setMood();
  },
  setMood() {
    const s = Store.settings, mood = moodOf(this.ci ?? 0);
    this.el.dataset.mood = s.atmosphere ? mood : "none";
    Ambience.set(mood, s.sound, s.volume);
    this.el.querySelector('[data-act="sound"]').setAttribute("aria-pressed", s.sound);
  },

  /* ---------- progress: time left, not pages ---------- */
  update() {
    const ch = this.m.toc[this.ci];
    const top = this.pageEl.scrollTop + this.pageEl.clientHeight;
    let below = 0;
    this.prose.querySelectorAll("[data-w]").forEach((p) => { if (p.offsetTop > top) below += Number(p.dataset.w); });
    const prior = this.m.toc.slice(0, this.ci).reduce((a, c) => a + c.words, 0);
    const done = prior + (ch.words - below);
    const total = this.m.metadata.words;
    const max = this.pageEl.scrollHeight - this.pageEl.clientHeight;
    const progression = max > 0 ? this.pageEl.scrollTop / max : 0;
    this.el.querySelector(".t-title").textContent = this.item.title;
    this.el.querySelector(".t-sub").textContent = this.chapterName(ch);
    this.el.querySelector(".s-left").textContent = below > 0 ? `${minutesText(below / WPM)} left in chapter` : "End of chapter";
    this.el.querySelector(".s-right").textContent = Store.settings.pageNumbers ? `${Math.round((done / total) * 100)}% of book` : "";
    const line = this.el.querySelector(".soft-line");
    line.hidden = !Store.settings.progressLine;
    line.firstElementChild.style.width = `${(done / total) * 100}%`;
    clearTimeout(this.saveTimer);
    this.saveTimer = setTimeout(() => {
      const firstVisible = [...this.prose.querySelectorAll("p[data-w]")].find((p) => p.offsetTop >= this.pageEl.scrollTop);
      // A Readium-style Locator: survives a change of font size, which a page number doesn't
      Store.saveProgress(this.item.id, { href: ch.href, progression, totalProgression: done / total,
        title: this.chapterName(ch), text: { highlight: firstVisible?.textContent.slice(0, 60) } });
    }, 400);
  },

  /* ---------- input ---------- */
  wire() {
    const el = this.el;
    let lastY = 0;
    this.pageEl.addEventListener("scroll", () => {
      if (Math.abs(this.pageEl.scrollTop - lastY) > 24 && el.dataset.chrome === "shown") this.toggleChrome(false);
      lastY = this.pageEl.scrollTop;
      this.update();
    }, { passive: true });
    let down;
    this.pageEl.addEventListener("pointerdown", (e) => { down = { x: e.clientX, y: e.clientY }; });
    this.pageEl.addEventListener("pointerup", (e) => {
      if (!down || Math.hypot(e.clientX - down.x, e.clientY - down.y) > 8 || String(getSelection())) return;
      if (e.target.closest("button, a")) return;
      this.toggleChrome();
    });
    this.on(document, "keydown", (e) => {
      if (document.querySelector(".sheet") || e.target.matches?.("input")) return;
      if (e.key === "Escape") { e.preventDefault(); this.toggleChrome(); }
      if (e.key === " " || e.key === "PageDown") { e.preventDefault(); this.pageEl.scrollBy({ top: this.pageEl.clientHeight * 0.9, behavior: "smooth" }); }
    });
    el.querySelector('[data-act="back"]').addEventListener("click", () => { location.hash = "#/"; });
    el.querySelector('[data-act="toc"]').addEventListener("click", () => this.openToc());
    el.querySelector('[data-act="settings"]').addEventListener("click", () => this.openSettings());
    el.querySelector('[data-act="listen"]').addEventListener("click", () => this.listen());
    el.querySelector('[data-act="sound"]').addEventListener("click", () => {
      const on = !Store.settings.sound; Store.set("sound", on); this.setMood();
      toast(on ? "Ambient sound on. It follows the chapter's mood" : "Ambient sound off");
    });
  },
  toggleChrome(force) {
    const show = force ?? this.el.dataset.chrome === "hidden";
    this.el.dataset.chrome = show ? "shown" : "hidden";
  },

  /* ---------- listening ---------- */
  listen() {
    if (this.speaking) return this.stopSpeaking();
    openSheet("Listen", (body) => {
      body.innerHTML = `<p>There's no audiobook for this book in your library. When there is, Melete lines it up with the text sentence by sentence, so you can switch between reading and listening at the same place.</p>
        <p>Until then you can hear a preview of read-along with this device's voice.</p>
        <button class="btn" data-first data-go>${icon("play")} Preview read-along</button>`;
      body.querySelector("[data-go]").addEventListener("click", () => { document.querySelector(".sheet [data-close]").click(); this.speak(); });
    });
  },
  speak() {
    if (!("speechSynthesis" in window)) return toast("This browser has no voice to preview with");
    this.speaking = true; this.toggleChrome(false);
    const b = this.el.querySelector('[data-act="listen"]'); b.innerHTML = `${icon("pause")} Stop`;
    const paras = [...this.prose.querySelectorAll("p[data-w]")];
    let pi = paras.findIndex((p) => p.offsetTop >= this.pageEl.scrollTop);
    const sayPara = () => {
      if (!this.speaking || pi < 0 || pi >= paras.length) return this.stopSpeaking();
      const p = paras[pi];
      const sentences = p.textContent.match(/[^.!?…]+[.!?…]+["'”’)]*\s*|[^.!?…]+$/g) || [p.textContent];
      p.innerHTML = sentences.map((s) => `<span class="sentence">${esc(s)}</span>`).join("");
      const spans = [...p.children];
      let si = 0;
      const saySentence = () => {
        if (!this.speaking) return;
        if (si >= spans.length) { pi++; return sayPara(); }
        spans.forEach((x, k) => x.classList.toggle("reading", k === si));
        const r = spans[si].getBoundingClientRect(), box = this.pageEl.getBoundingClientRect();
        if (r.bottom > box.bottom - 120 || r.top < box.top) this.pageEl.scrollBy({ top: r.top - box.top - box.height * 0.3, behavior: "smooth" });
        const u = new SpeechSynthesisUtterance(spans[si].textContent);
        u.rate = 1; u.onend = () => { si++; saySentence(); };
        speechSynthesis.speak(u);
      };
      saySentence();
    };
    sayPara();
  },
  stopSpeaking() {
    this.speaking = false; speechSynthesis.cancel();
    this.prose.querySelectorAll(".reading").forEach((x) => x.classList.remove("reading"));
    const b = this.el.querySelector('[data-act="listen"]'); b.innerHTML = `${icon("headphones")} Listen`;
  },

  /* ---------- sheets ---------- */
  openToc() {
    openSheet("Contents", (body) => {
      body.innerHTML = `<ul class="toc">${this.m.toc.map((c, i) => `<li><button data-i="${i}" ${i === this.ci ? 'aria-current="true" data-first' : ""}>
        <span>${esc(this.chapterName(c))}</span><small>${minutesText(c.words / WPM)}</small></button></li>`).join("")}</ul>`;
      body.querySelectorAll("[data-i]").forEach((b) => b.addEventListener("click", () => {
        document.querySelector(".sheet [data-close]").click();
        this.loadChapter(Number(b.dataset.i));
      }));
      body.querySelector("[aria-current]")?.scrollIntoView({ block: "center" });
    });
  },
  openSettings() {
    openSheet("Text and atmosphere", (body) => {
      const themes = document.createElement("div"); themes.className = "field";
      themes.innerHTML = `<span class="label" id="l-theme">Page</span><div class="swatches" role="group" aria-labelledby="l-theme">
        ${[["paper", "Paper"], ["day", "Day"], ["dusk", "Dusk"], ["night", "Night"]].map(([v, l]) =>
          `<button class="swatch" data-theme-swatch="${v}" aria-pressed="${Store.settings.theme === v}" aria-label="${l}" title="${l}" style="background:var(--${v}-bg);color:var(--${v}-text)">Aa</button>`).join("")}</div>`;
      themes.querySelectorAll("[data-theme-swatch]").forEach((b) => b.addEventListener("click", () => {
        Store.set("theme", b.dataset.themeSwatch); this.applyStyle();
        themes.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", x === b));
      }));
      const keepPlace = (fn) => (v) => { const max = this.pageEl.scrollHeight - this.pageEl.clientHeight; const p = max ? this.pageEl.scrollTop / max : 0; fn(v); this.pageEl.scrollTop = p * (this.pageEl.scrollHeight - this.pageEl.clientHeight); };
      const h = document.createElement("h3"); h.textContent = "Atmosphere";
      const note = document.createElement("p");
      note.textContent = `This chapter's mood: ${moodOf(this.ci)}. In this prototype moods are placeholders; Melete supplies them per chapter and scene, set by hand or by its local model.`;
      body.append(
        themes,
        settingRange("size", "Text size", 15, 26, 1, keepPlace(() => this.applyStyle()), (v) => `${v} pt`),
        settingRange("leading", "Line spacing", 1.3, 2, 0.1, keepPlace(() => this.applyStyle()), (v) => v.toFixed(1)),
        settingChoice("font", "Typeface", [["Charter", "Charter"], ["Iowan", "Iowan"], ["Georgia", "Georgia"]], keepPlace(() => this.applyStyle())),
        settingChoice("transition", "Chapter breaks", [["fade", "Show art"], ["none", "Straight on"]]),
        settingSwitch("pageNumbers", "Show percentage", "Time left is shown either way", () => this.update()),
        settingSwitch("progressLine", "Thin progress line while reading", null, () => this.update()),
        h,
        settingSwitch("atmosphere", "Light follows the story", "Night and Dusk pages darken for tense scenes and warm for calm ones", () => this.setMood()),
        settingSwitch("sound", "Ambient sound", "Rain and wind mixed to the mood, fading between scenes", () => this.setMood()),
        settingRange("volume", "Sound level", 0, 1, 0.05, () => this.setMood(), (v) => `${Math.round(v * 100)}%`),
        note,
      );
    });
  },
};
