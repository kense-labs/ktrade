// KTrade Web Live Chart Terminal — 60fps Retina Canvas Interactive Preview
// Mirrors KTrade's native GPU visual precision: 1x1 / 2x2 grid, 6 price styles,
// Bollinger Bands, EMA 9/21, VPVR + POC, Liquidity Heatmap, Elder Ray, Bar Replay & Trendline tool.

(function () {
  "use strict";

  const SYMBOLS = {
    BTCUSDT:    { ticker: "BTCUSDT",    ex: "BINANCE",     base: 64200, vol: 0.018, dec: 2, color: "#F7931A", seed: 101 },
    ETHUSDT:    { ticker: "ETHUSDT",    ex: "BINANCE",     base: 2420,  vol: 0.022, dec: 2, color: "#627EEA", seed: 202 },
    SOLUSDT:    { ticker: "SOLUSDT",    ex: "BINANCE",     base: 162,   vol: 0.028, dec: 2, color: "#14F195", seed: 303 },
    BNBUSDT:    { ticker: "BNBUSDT",    ex: "BINANCE",     base: 615,   vol: 0.016, dec: 2, color: "#F3BA2F", seed: 404 },
    "HYPEUSDT.P": { ticker: "HYPEUSDT.P", ex: "HYPERLIQUID", base: 24.5, vol: 0.032, dec: 3, color: "#4D60FD", seed: 505 },
    NVDA:       { ticker: "NVDA",       ex: "NASDAQ",      base: 134,   vol: 0.020, dec: 2, color: "#76B900", seed: 606 },
  };

  function mulberry32(seed) {
    let a = seed >>> 0;
    return function () {
      a |= 0; a = (a + 0x6D2B79F5) | 0;
      let t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  function genBars(symKey, count = 260) {
    const meta = SYMBOLS[symKey] || SYMBOLS.BTCUSDT;
    const rng = mulberry32(meta.seed);
    const bars = [];
    let p = meta.base;
    const now = Math.floor(Date.now() / 86400000) * 86400000;
    const stepMs = 86400000;
    for (let i = 0; i < count; i++) {
      const wave = Math.sin(i * 0.065) * 0.0045 + Math.cos(i * 0.023) * 0.0028 + 0.0011;
      const shock = (rng() - 0.485) * meta.vol * 2.1;
      const open = p;
      const close = Math.max(meta.base * 0.25, open * (1 + wave + shock));
      const spread = Math.abs(close - open);
      const hi = Math.max(open, close) + rng() * (spread * 0.8 + open * meta.vol * 0.45);
      const lo = Math.min(open, close) - rng() * (spread * 0.8 + open * meta.vol * 0.45);
      const volume = (450 + rng() * 1950) * (1 + (spread / open) * 35);
      bars.push({ time: now - (count - 1 - i) * stepMs, open, high: hi, low: lo, close, volume });
      p = close;
    }
    return bars;
  }

  function toHeikinAshi(bars) {
    const out = [];
    for (let i = 0; i < bars.length; i++) {
      const b = bars[i];
      const haC = (b.open + b.high + b.low + b.close) / 4;
      const haO = i === 0 ? (b.open + b.close) / 2 : (out[i - 1].open + out[i - 1].close) / 2;
      out.push({
        time: b.time,
        open: haO,
        close: haC,
        high: Math.max(b.high, haO, haC),
        low: Math.min(b.low, haO, haC),
        volume: b.volume,
      });
    }
    return out;
  }

  function calcSMA(bars, len) {
    const out = new Array(bars.length).fill(null);
    let sum = 0;
    for (let i = 0; i < bars.length; i++) {
      sum += bars[i].close;
      if (i >= len) sum -= bars[i - len].close;
      if (i >= len - 1) out[i] = sum / len;
    }
    return out;
  }

  function calcEMA(bars, len) {
    const out = new Array(bars.length).fill(null);
    const k = 2 / (len + 1);
    let prev = null;
    for (let i = 0; i < bars.length; i++) {
      prev = prev === null ? bars[i].close : bars[i].close * k + prev * (1 - k);
      if (i >= len - 1) out[i] = prev;
    }
    return out;
  }

  function calcBB(bars, len = 20, mult = 2) {
    const mid = calcSMA(bars, len);
    const upper = new Array(bars.length).fill(null);
    const lower = new Array(bars.length).fill(null);
    for (let i = len - 1; i < bars.length; i++) {
      let s = 0;
      for (let j = i - len + 1; j <= i; j++) {
        const d = bars[j].close - mid[i];
        s += d * d;
      }
      const sd = Math.sqrt(s / len);
      upper[i] = mid[i] + mult * sd;
      lower[i] = mid[i] - mult * sd;
    }
    return { mid, upper, lower };
  }

  function calcElderRay(bars, len = 13) {
    const ema = calcEMA(bars, len);
    const bull = new Array(bars.length).fill(0);
    const bear = new Array(bars.length).fill(0);
    for (let i = 0; i < bars.length; i++) {
      if (ema[i] !== null) {
        bull[i] = bars[i].high - ema[i];
        bear[i] = bars[i].low - ema[i];
      }
    }
    return { bull, bear };
  }

  function fmtPrice(v, dec) {
    return Number(v).toLocaleString("en-US", { minimumFractionDigits: dec, maximumFractionDigits: dec });
  }
  function fmtVol(v) {
    if (v >= 1e6) return (v / 1e6).toFixed(2) + "M";
    if (v >= 1e3) return (v / 1e3).toFixed(2) + "K";
    return v.toFixed(0);
  }
  function fmtDate(ms) {
    const d = new Date(ms);
    const m = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.getUTCMonth()];
    return `${m} ${String(d.getUTCDate()).padStart(2, "0")}`;
  }

  function drawKenseLogo(ctx, x, y, size, dark) {
    const sc = size / 100;
    const fg = dark ? "#FCFCFC" : "#0B0B0F";
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(sc, sc);
    ctx.fillStyle = fg;
    ctx.fill(new Path2D("M33.8 14.6V46.7L47.0 35.8L52.2 41.3L38.0 54.0H57.4L85.8 86.4H57.3L34.0 61.2V72.5L17.6 86.8H14.2V34.0Z"));
    const b1 = new Path2D("M42.2 12.8H48.4L62.2 31.1L56.7 36.3L38.1 16.9L41.4 13.4Z");
    const b2 = new Path2D("M55.3 12.8H65.1L72.9 22.8L66.5 27.9L55.3 13.5Z");
    const b3 = new Path2D("M71.8 12.8H84.1L76.5 18.9L71.8 12.8Z");
    ctx.fill(b1); ctx.fill(b2); ctx.fill(b3);
    ctx.save();
    const clip = new Path2D();
    clip.addPath(b1); clip.addPath(b2); clip.addPath(b3);
    ctx.clip(clip);
    ctx.fillStyle = "#4D60FD";
    ctx.fill(new Path2D("M36 11H86V14.2C83.2 14.2 81.8 14.8 79.8 14.5C77.5 14.1 76.2 13.0 74.0 15.2C71.8 17.4 69.2 17.0 66.8 15.7C64.2 14.4 62.2 16.2 60.0 20.1C57.6 24.0 54.4 16.4 50.8 17.2C47.5 17.9 45.2 21.2 41.8 21.1C39.2 21.0 37.2 18.2 36 16.5Z"));
    ctx.restore();
    ctx.restore();
  }

  class KTradeWebTerminal {
    constructor(rootEl) {
      this.root = rootEl;
      this.canvas = rootEl.querySelector("[data-kt-canvas]");
      this.ctx = this.canvas.getContext("2d");
      this.replayBar = rootEl.querySelector("[data-kt-replay-bar]");
      this.replayProgress = rootEl.querySelector("[data-kt-replay-progress]");
      this.replayPlayBtn = rootEl.querySelector("[data-kt-replay-play]");

      this.state = {
        symbol: "BTCUSDT",
        style: "candles",
        layout: "1x1",
        theme: "dark",
        locale: "zh-Hans",
        showBB: true,
        showEMA: false,
        showVPVR: false,
        showHeatmap: false,
        showSub: true,
        barSpacing: 9.2,
        rightOffset: 8,
        replayActive: false,
        replayPlaying: false,
        replayCut: 185,
        drawArmed: false,
        drawDraft: null,
        drawings: [],
        hover: { active: false, x: 0, y: 0 },
        dragging: false,
        dragStartX: 0,
        dragStartOffset: 0,
      };

      this.datasets = {};
      Object.keys(SYMBOLS).forEach((k) => { this.datasets[k] = genBars(k, 260); });
      this.gridSymbols = ["BTCUSDT", "ETHUSDT", "SOLUSDT", "HYPEUSDT.P"];
      this.countdownSec = 6 * 3600 + 43 * 60 + 54;

      this.bindControls();
      this.bindCanvasEvents();
      this.applyLocaleLabels();
      this.resize();
      window.addEventListener("resize", () => this.resize());

      this._lastTick = performance.now();
      this._replayAccum = 0;
      this._liveAccum = 0;
      const loop = (now) => {
        const dt = Math.min(0.05, (now - this._lastTick) / 1000);
        this._lastTick = now;
        this.step(dt);
        this.render();
        requestAnimationFrame(loop);
      };
      requestAnimationFrame(loop);
    }

    setLocale(loc) {
      if (window.KTRADE_DATA.locales[loc]) {
        this.state.locale = loc;
        this.syncDropdown("locale", loc);
        this.applyLocaleLabels();
      }
    }

    syncDropdown(kind, value) {
      const dd = this.root.querySelector(`[data-kt-dd='${kind}']`);
      if (!dd) return;
      let activeBtn = null;
      dd.querySelectorAll("[data-kt-opt]").forEach((btn) => {
        const match = btn.dataset.ktOpt === value;
        btn.setAttribute("aria-selected", match ? "true" : "false");
        if (match) activeBtn = btn;
      });
      if (!activeBtn) return;
      const valEl = dd.querySelector("[data-kt-dd-val]");
      if (kind === "symbol") {
        if (valEl) valEl.textContent = value;
        const exEl = dd.querySelector("[data-kt-sym-ex]");
        if (exEl) exEl.textContent = activeBtn.dataset.ex || "";
        const avEl = dd.querySelector("[data-kt-sym-av]");
        if (avEl) {
          avEl.textContent = activeBtn.dataset.av || value[0];
          avEl.style.background = activeBtn.dataset.col || "#4D60FD";
          avEl.style.color = value === "BNBUSDT" ? "#111111" : "#ffffff";
        }
      } else if (kind === "style") {
        const lbl = activeBtn.querySelector(".kt-dd-lbl");
        if (valEl && lbl) valEl.textContent = lbl.textContent;
        const icSlot = dd.querySelector("[data-kt-style-icon]");
        const badgeSvg = activeBtn.querySelector(".kt-dd-badge svg");
        if (icSlot && badgeSvg) icSlot.innerHTML = badgeSvg.outerHTML;
      } else if (kind === "locale") {
        const lbl = activeBtn.querySelector(".kt-dd-lbl");
        if (valEl && lbl) valEl.textContent = lbl.textContent;
      }
    }

    applyLocaleLabels() {
      const d = window.KTRADE_DATA.locales[this.state.locale] || window.KTRADE_DATA.locales.en;
      const setTxt = (sel, txt) => {
        const el = this.root.querySelector(sel);
        if (el) el.textContent = txt;
      };
      setTxt("[data-kt-lbl='vpvr']", d.vpvr);
      setTxt("[data-kt-lbl='heatmap']", d.heatmap);
      setTxt("[data-kt-lbl='replay']", d.replay);
      setTxt("[data-kt-lbl='draw']", d.draw);
      setTxt("[data-kt-lbl='clear']", d.clear);
      const styleDd = this.root.querySelector("[data-kt-dd='style']");
      if (styleDd) {
        styleDd.querySelectorAll("[data-kt-opt]").forEach((btn) => {
          const v = btn.dataset.ktOpt;
          const lbl = btn.querySelector(".kt-dd-lbl");
          if (lbl && d.styles[v]) lbl.textContent = d.styles[v];
        });
        this.syncDropdown("style", this.state.style);
      }
    }

    bindControls() {
      const on = (sel, ev, fn) => {
        const el = this.root.querySelector(sel);
        if (el) el.addEventListener(ev, fn);
      };

      const closeAllDd = (except = null) => {
        this.root.querySelectorAll("[data-kt-dd]").forEach((dd) => {
          if (dd === except) return;
          const m = dd.querySelector("[data-kt-dd-menu]");
          const t = dd.querySelector("[data-kt-dd-trigger]");
          if (m) m.hidden = true;
          if (t) t.setAttribute("aria-expanded", "false");
        });
      };

      document.addEventListener("kt:close-popovers", (e) => {
        closeAllDd(e.detail && e.detail.except ? e.detail.except : null);
      });
      document.addEventListener("click", () => closeAllDd());
      document.addEventListener("keydown", (e) => { if (e.key === "Escape") closeAllDd(); });

      this.root.querySelectorAll("[data-kt-dd]").forEach((dd) => {
        const kind = dd.dataset.ktDd;
        const trigger = dd.querySelector("[data-kt-dd-trigger]");
        const menu = dd.querySelector("[data-kt-dd-menu]");
        const opts = () => Array.from(dd.querySelectorAll("[data-kt-opt]"));
        if (!trigger || !menu) return;

        const openMenu = () => {
          document.dispatchEvent(new CustomEvent("kt:close-popovers", { detail: { except: dd } }));
          closeAllDd(dd);
          menu.hidden = false;
          trigger.setAttribute("aria-expanded", "true");
        };
        const closeMenu = () => {
          menu.hidden = true;
          trigger.setAttribute("aria-expanded", "false");
        };
        const selectOpt = (val) => {
          if (kind === "symbol") {
            this.state.symbol = val;
            this.gridSymbols[0] = val;
            this.state.drawings = [];
            this.state.drawDraft = null;
            this.syncDropdown("symbol", val);
          } else if (kind === "style") {
            this.state.style = val;
            this.syncDropdown("style", val);
          } else if (kind === "locale") {
            this.setLocale(val);
          }
          closeMenu();
        };

        trigger.addEventListener("click", (e) => {
          e.stopPropagation();
          if (menu.hidden) openMenu(); else closeMenu();
        });
        trigger.addEventListener("keydown", (e) => {
          if (e.key === "ArrowDown" || e.key === "Enter" || e.key === " ") {
            e.preventDefault();
            openMenu();
            const active = menu.querySelector("[aria-selected='true']") || opts()[0];
            if (active) active.focus();
          }
        });
        menu.addEventListener("click", (e) => e.stopPropagation());
        menu.addEventListener("keydown", (e) => {
          const list = opts();
          const idx = list.indexOf(document.activeElement);
          if (e.key === "ArrowDown") {
            e.preventDefault();
            list[(idx + 1) % list.length].focus();
          } else if (e.key === "ArrowUp") {
            e.preventDefault();
            list[(idx - 1 + list.length) % list.length].focus();
          } else if (e.key === "Home") {
            e.preventDefault();
            list[0].focus();
          } else if (e.key === "End") {
            e.preventDefault();
            list[list.length - 1].focus();
          } else if (e.key === "Escape") {
            e.preventDefault();
            closeMenu();
            trigger.focus();
          }
        });
        opts().forEach((btn) => {
          btn.addEventListener("click", () => selectOpt(btn.dataset.ktOpt));
        });
      });

      const toggleBtn = (sel, key) => {
        on(sel, "click", (e) => {
          this.state[key] = !this.state[key];
          e.currentTarget.classList.toggle("is-on", this.state[key]);
        });
      };
      toggleBtn("[data-kt-toggle='bb']", "showBB");
      toggleBtn("[data-kt-toggle='ema']", "showEMA");
      toggleBtn("[data-kt-toggle='vpvr']", "showVPVR");
      toggleBtn("[data-kt-toggle='heatmap']", "showHeatmap");

      on("[data-kt-toggle='layout']", "click", (e) => {
        this.state.layout = this.state.layout === "1x1" ? "2x2" : "1x1";
        e.currentTarget.classList.toggle("is-on", this.state.layout === "2x2");
        const lbl = e.currentTarget.querySelector("[data-kt-layout-lbl]");
        if (lbl) lbl.textContent = this.state.layout === "2x2" ? "2×2" : "1×1";
      });

      on("[data-kt-toggle='theme']", "click", () => {
        this.state.theme = this.state.theme === "dark" ? "light" : "dark";
        this.root.dataset.chartTheme = this.state.theme;
      });

      on("[data-kt-toggle='draw']", "click", (e) => {
        this.state.drawArmed = !this.state.drawArmed;
        this.state.drawDraft = null;
        e.currentTarget.classList.toggle("is-on", this.state.drawArmed);
      });
      on("[data-kt-action='clear']", "click", () => {
        this.state.drawings = [];
        this.state.drawDraft = null;
      });

      const setPlayIcon = (playing) => {
        if (!this.replayPlayBtn) return;
        this.replayPlayBtn.innerHTML = playing
          ? '<svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/></svg>'
          : '<svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor"><polygon points="6 4 20 12 6 20 6 4"/></svg>';
      };
      this._setPlayIcon = setPlayIcon;

      on("[data-kt-toggle='replay']", "click", (e) => {
        this.state.replayActive = !this.state.replayActive;
        this.state.replayPlaying = false;
        this.state.replayCut = 175;
        setPlayIcon(false);
        e.currentTarget.classList.toggle("is-on", this.state.replayActive);
        if (this.replayBar) this.replayBar.hidden = !this.state.replayActive;
      });

      on("[data-kt-replay-play]", "click", () => {
        this.state.replayPlaying = !this.state.replayPlaying;
        setPlayIcon(this.state.replayPlaying);
      });
      on("[data-kt-replay-step]", "click", () => {
        const maxN = this.datasets[this.state.symbol].length;
        this.state.replayCut = Math.min(maxN, this.state.replayCut + 1);
      });
      on("[data-kt-replay-back]", "click", () => {
        this.state.replayCut = Math.max(40, this.state.replayCut - 1);
      });
      on("[data-kt-replay-exit]", "click", () => {
        this.state.replayActive = false;
        this.state.replayPlaying = false;
        const btn = this.root.querySelector("[data-kt-toggle='replay']");
        if (btn) btn.classList.remove("is-on");
        if (this.replayBar) this.replayBar.hidden = true;
      });
    }

    bindCanvasEvents() {
      const c = this.canvas;
      c.addEventListener("mousemove", (e) => {
        const r = c.getBoundingClientRect();
        const x = e.clientX - r.left;
        const y = e.clientY - r.top;
        this.state.hover = { active: true, x, y };
        if (this.state.dragging) {
          const dx = x - this.state.dragStartX;
          this.state.rightOffset = this.state.dragStartOffset + dx / this.state.barSpacing;
        }
      });
      c.addEventListener("mouseleave", () => {
        this.state.hover.active = false;
        this.state.dragging = false;
      });
      c.addEventListener("mousedown", (e) => {
        const r = c.getBoundingClientRect();
        const x = e.clientX - r.left;
        const y = e.clientY - r.top;
        if (this.state.drawArmed && this.state.layout === "1x1" && this._lastGeom) {
          const g = this._lastGeom;
          const bi = Math.round(g.xToIdx(x));
          const pr = g.yToPrice(y);
          if (!this.state.drawDraft) {
            this.state.drawDraft = { idx0: bi, price0: pr };
          } else {
            this.state.drawings.push({
              idx0: this.state.drawDraft.idx0,
              price0: this.state.drawDraft.price0,
              idx1: bi,
              price1: pr,
            });
            this.state.drawDraft = null;
          }
          return;
        }
        this.state.dragging = true;
        this.state.dragStartX = x;
        this.state.dragStartOffset = this.state.rightOffset;
      });
      window.addEventListener("mouseup", () => { this.state.dragging = false; });
      c.addEventListener("wheel", (e) => {
        e.preventDefault();
        const factor = e.deltaY < 0 ? 1.1 : 0.91;
        this.state.barSpacing = Math.max(2.2, Math.min(28, this.state.barSpacing * factor));
      }, { passive: false });
    }

    resize() {
      const rect = this.canvas.parentElement.getBoundingClientRect();
      const dpr = Math.max(1, Math.min(2, window.devicePixelRatio || 1));
      this.w = Math.max(320, rect.width);
      this.h = Math.max(360, rect.height);
      this.canvas.width = Math.round(this.w * dpr);
      this.canvas.height = Math.round(this.h * dpr);
      this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    }

    step(dt) {
      this._liveAccum += dt;
      if (this._liveAccum >= 1.0) {
        this._liveAccum = 0;
        this.countdownSec = (this.countdownSec - 1 + 86400) % 86400;
        // Subtle live micro-tick on last candle
        const arr = this.datasets[this.state.symbol];
        if (!this.state.replayActive && arr.length) {
          const last = arr[arr.length - 1];
          const delta = (Math.random() - 0.495) * last.close * 0.0014;
          last.close = Math.max(last.low * 0.995, last.close + delta);
          last.high = Math.max(last.high, last.close);
          last.low = Math.min(last.low, last.close);
        }
      }
      if (this.state.replayActive && this.state.replayPlaying) {
        this._replayAccum += dt;
        if (this._replayAccum >= 0.28) {
          this._replayAccum = 0;
          const maxN = this.datasets[this.state.symbol].length;
          if (this.state.replayCut < maxN) {
            this.state.replayCut += 1;
          } else {
            this.state.replayPlaying = false;
            if (this._setPlayIcon) this._setPlayIcon(false);
          }
        }
      }
      if (this.replayProgress && this.state.replayActive) {
        const maxN = this.datasets[this.state.symbol].length;
        this.replayProgress.textContent = `${this.state.replayCut} / ${maxN}`;
      }
    }

    render() {
      const ctx = this.ctx;
      const dark = this.state.theme === "dark";
      const bg = dark ? "#151619" : "#ffffff";
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, this.w, this.h);

      if (this.state.layout === "2x2") {
        const hw = Math.floor(this.w / 2);
        const hh = Math.floor(this.h / 2);
        const rects = [
          { x: 0, y: 0, w: hw - 1, h: hh - 1, sym: this.gridSymbols[0], logo: false },
          { x: hw + 1, y: 0, w: this.w - hw - 1, h: hh - 1, sym: this.gridSymbols[1], logo: false },
          { x: 0, y: hh + 1, w: hw - 1, h: this.h - hh - 1, sym: this.gridSymbols[2], logo: true },
          { x: hw + 1, y: hh + 1, w: this.w - hw - 1, h: this.h - hh - 1, sym: this.gridSymbols[3], logo: false },
        ];
        rects.forEach((rc, i) => this.renderCell(rc, i === 0));
        ctx.fillStyle = dark ? "#2a2e39" : "#e0e3eb";
        ctx.fillRect(hw - 1, 0, 2, this.h);
        ctx.fillRect(0, hh - 1, this.w, 2);
      } else {
        this.renderCell({ x: 0, y: 0, w: this.w, h: this.h, sym: this.state.symbol, logo: true }, true);
      }
    }

    renderCell(rc, isPrimary) {
      const ctx = this.ctx;
      const dark = this.state.theme === "dark";
      const dLoc = window.KTRADE_DATA.locales[this.state.locale] || window.KTRADE_DATA.locales.en;
      const meta = SYMBOLS[rc.sym] || SYMBOLS.BTCUSDT;
      const rawFull = this.datasets[rc.sym] || this.datasets.BTCUSDT;
      const raw = (isPrimary && this.state.replayActive) ? rawFull.slice(0, this.state.replayCut) : rawFull;
      const bars = this.state.style === "ha" ? toHeikinAshi(raw) : raw;
      const n = bars.length;
      if (n < 2) return;

      const axisW = 68;
      const timeH = 26;
      const showSub = this.state.layout === "1x1" && this.state.showSub;
      const subH = showSub ? Math.round((rc.h - timeH) * 0.24) : 0;
      const mainH = rc.h - timeH - subH;
      const dataW = Math.max(80, rc.w - axisW);
      const spacing = this.state.layout === "2x2" ? Math.max(4.2, this.state.barSpacing * 0.72) : this.state.barSpacing;
      const rightOff = this.state.rightOffset;

      const idxToX = (i) => rc.x + dataW - (n - 1 - i + rightOff) * spacing;
      const xToIdx = (x) => n - 1 + rightOff - (rc.x + dataW - x) / spacing;
      const i0 = Math.max(0, Math.floor(xToIdx(rc.x)) - 2);
      const i1 = Math.min(n - 1, Math.ceil(xToIdx(rc.x + dataW)) + 2);

      let minP = Infinity, maxP = -Infinity, maxVol = 1;
      for (let i = i0; i <= i1; i++) {
        if (bars[i].low < minP) minP = bars[i].low;
        if (bars[i].high > maxP) maxP = bars[i].high;
        if (bars[i].volume > maxVol) maxVol = bars[i].volume;
      }
      const pad = (maxP - minP) * 0.12 || 1;
      minP -= pad; maxP += pad;
      const priceToY = (p) => rc.y + (1 - (p - minP) / (maxP - minP)) * mainH;
      const yToPrice = (y) => maxP - ((y - rc.y) / mainH) * (maxP - minP);

      if (isPrimary && this.state.layout === "1x1") {
        this._lastGeom = { idxToX, xToIdx, priceToY, yToPrice };
      }

      const bg = dark ? "#151619" : "#ffffff";
      const gridCol = dark ? "rgba(255,255,255,0.045)" : "rgba(0,0,0,0.055)";
      const borderCol = dark ? "#252932" : "#e4e7ee";
      const fg = dark ? "#d1d4dc" : "#1e222d";
      const muted = dark ? "#787b86" : "#6c7385";
      const up = "#089981";
      const down = "#f23645";

      ctx.save();
      ctx.beginPath();
      ctx.rect(rc.x, rc.y, rc.w, rc.h);
      ctx.clip();

      // Grid lines
      ctx.strokeStyle = gridCol;
      ctx.lineWidth = 1;
      const pSteps = 6;
      for (let s = 1; s < pSteps; s++) {
        const y = Math.round(rc.y + (mainH / pSteps) * s) + 0.5;
        ctx.beginPath(); ctx.moveTo(rc.x, y); ctx.lineTo(rc.x + dataW, y); ctx.stroke();
      }
      const barStep = Math.max(8, Math.round(100 / spacing));
      for (let i = Math.floor(i0 / barStep) * barStep; i <= i1; i += barStep) {
        if (i < 0 || i >= n) continue;
        const x = Math.round(idxToX(i)) + 0.5;
        ctx.beginPath(); ctx.moveTo(x, rc.y); ctx.lineTo(x, rc.y + rc.h - timeH); ctx.stroke();
      }

      // Watermark
      ctx.fillStyle = dark ? "rgba(255,255,255,0.045)" : "rgba(0,0,0,0.045)";
      ctx.font = `700 ${this.state.layout === "2x2" ? 24 : 38}px Inter, sans-serif`;
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(`${meta.ticker} · 1D`, rc.x + dataW * 0.5, rc.y + mainH * 0.46);

      // Clip data region
      ctx.save();
      ctx.beginPath();
      ctx.rect(rc.x, rc.y, dataW, mainH);
      ctx.clip();

      // Optional Liquidity Heatmap
      if (this.state.showHeatmap) {
        const rows = 26;
        const rowH = mainH / rows;
        const bins = new Float32Array(rows);
        for (let i = i0; i <= i1; i++) {
          const b = bars[i];
          const rIdx = Math.max(0, Math.min(rows - 1, Math.floor((1 - (b.close - minP) / (maxP - minP)) * rows)));
          bins[rIdx] += b.volume;
          if (rIdx > 0) bins[rIdx - 1] += b.volume * 0.45;
          if (rIdx + 1 < rows) bins[rIdx + 1] += b.volume * 0.45;
        }
        let maxB = 1;
        for (let r = 0; r < rows; r++) if (bins[r] > maxB) maxB = bins[r];
        for (let r = 0; r < rows; r++) {
          const t = bins[r] / maxB;
          if (t < 0.08) continue;
          const col = t > 0.72
            ? `rgba(255, 206, 68, ${0.14 + t * 0.28})`
            : t > 0.42
              ? `rgba(0, 196, 214, ${0.1 + t * 0.22})`
              : `rgba(77, 96, 253, ${0.07 + t * 0.18})`;
          ctx.fillStyle = col;
          ctx.fillRect(rc.x, rc.y + r * rowH, dataW, rowH + 1);
        }
      }

      // Volume Histogram (bottom 18% of main pane)
      const volH = mainH * 0.18;
      const bw = Math.max(1.2, spacing * 0.68);
      for (let i = i0; i <= i1; i++) {
        const b = bars[i];
        const x = idxToX(i);
        const h = (b.volume / maxVol) * volH;
        ctx.fillStyle = b.close >= b.open ? "rgba(8, 153, 129, 0.24)" : "rgba(242, 54, 69, 0.24)";
        ctx.fillRect(x - bw * 0.5, rc.y + mainH - h, bw, h);
      }

      // Optional VPVR Volume Profile (right-aligned 22% width)
      if (this.state.showVPVR) {
        const bins = 24;
        const vUp = new Float32Array(bins);
        const vDn = new Float32Array(bins);
        for (let i = i0; i <= i1; i++) {
          const b = bars[i];
          const bi = Math.max(0, Math.min(bins - 1, Math.floor(((b.close - minP) / (maxP - minP)) * bins)));
          if (b.close >= b.open) vUp[bi] += b.volume; else vDn[bi] += b.volume;
        }
        let maxTot = 1, pocIdx = 0;
        for (let k = 0; k < bins; k++) {
          if (vUp[k] + vDn[k] > maxTot) { maxTot = vUp[k] + vDn[k]; pocIdx = k; }
        }
        const profW = dataW * 0.22;
        const binH = mainH / bins;
        for (let k = 0; k < bins; k++) {
          const tot = vUp[k] + vDn[k];
          if (tot <= 0) continue;
          const y = rc.y + mainH - (k + 1) * binH;
          const wTot = (tot / maxTot) * profW;
          const wUp = (vUp[k] / tot) * wTot;
          ctx.fillStyle = "rgba(41, 98, 255, 0.34)";
          ctx.fillRect(rc.x + dataW - wTot, y + 1, wTot - wUp, Math.max(1, binH - 2));
          ctx.fillStyle = "rgba(255, 193, 7, 0.36)";
          ctx.fillRect(rc.x + dataW - wUp, y + 1, wUp, Math.max(1, binH - 2));
        }
        const pocY = rc.y + mainH - (pocIdx + 0.5) * binH;
        ctx.strokeStyle = "#F23645";
        ctx.lineWidth = 1.25;
        ctx.beginPath(); ctx.moveTo(rc.x, pocY); ctx.lineTo(rc.x + dataW, pocY); ctx.stroke();
      }

      // Optional Bollinger Bands
      let bbVals = null;
      if (this.state.showBB) {
        bbVals = calcBB(bars, 20, 2);
        // Band fill
        ctx.beginPath();
        let started = false;
        for (let i = i0; i <= i1; i++) {
          if (bbVals.upper[i] === null) continue;
          const x = idxToX(i), y = priceToY(bbVals.upper[i]);
          if (!started) { ctx.moveTo(x, y); started = true; } else ctx.lineTo(x, y);
        }
        for (let i = i1; i >= i0; i--) {
          if (bbVals.lower[i] === null) continue;
          ctx.lineTo(idxToX(i), priceToY(bbVals.lower[i]));
        }
        ctx.closePath();
        ctx.fillStyle = "rgba(41, 98, 255, 0.07)";
        ctx.fill();

        const strokeSeries = (arr, col, lw = 1.25) => {
          ctx.strokeStyle = col; ctx.lineWidth = lw; ctx.beginPath();
          let st = false;
          for (let i = i0; i <= i1; i++) {
            if (arr[i] === null) continue;
            const x = idxToX(i), y = priceToY(arr[i]);
            if (!st) { ctx.moveTo(x, y); st = true; } else ctx.lineTo(x, y);
          }
          ctx.stroke();
        };
        strokeSeries(bbVals.upper, "#2962FF", 1.2);
        strokeSeries(bbVals.lower, "#2962FF", 1.2);
        strokeSeries(bbVals.mid, "#FF9800", 1.35);
      }

      // Optional EMA 9 / 21
      if (this.state.showEMA) {
        const e9 = calcEMA(bars, 9);
        const e21 = calcEMA(bars, 21);
        const drawLine = (arr, col) => {
          ctx.strokeStyle = col; ctx.lineWidth = 1.5; ctx.beginPath();
          let st = false;
          for (let i = i0; i <= i1; i++) {
            if (arr[i] === null) continue;
            const x = idxToX(i), y = priceToY(arr[i]);
            if (!st) { ctx.moveTo(x, y); st = true; } else ctx.lineTo(x, y);
          }
          ctx.stroke();
        };
        drawLine(e9, "#089981");
        drawLine(e21, "#F23645");
      }

      // Price Series (6 styles)
      const st = this.state.style;
      if (st === "line" || st === "area" || st === "baseline") {
        const baseVal = bars[Math.max(0, i0)].close;
        const baseY = priceToY(baseVal);
        if (st === "area") {
          const grad = ctx.createLinearGradient(0, rc.y, 0, rc.y + mainH);
          grad.addColorStop(0, "rgba(77, 96, 253, 0.28)");
          grad.addColorStop(1, "rgba(77, 96, 253, 0.0)");
          ctx.beginPath();
          ctx.moveTo(idxToX(i0), rc.y + mainH);
          for (let i = i0; i <= i1; i++) ctx.lineTo(idxToX(i), priceToY(bars[i].close));
          ctx.lineTo(idxToX(i1), rc.y + mainH);
          ctx.closePath();
          ctx.fillStyle = grad;
          ctx.fill();
        } else if (st === "baseline") {
          ctx.strokeStyle = muted;
          ctx.setLineDash([4, 4]);
          ctx.beginPath(); ctx.moveTo(rc.x, baseY); ctx.lineTo(rc.x + dataW, baseY); ctx.stroke();
          ctx.setLineDash([]);
        }
        ctx.strokeStyle = st === "baseline" ? up : "#4D60FD";
        ctx.lineWidth = 1.85;
        ctx.beginPath();
        for (let i = i0; i <= i1; i++) {
          const x = idxToX(i), y = priceToY(bars[i].close);
          if (i === i0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
        }
        ctx.stroke();
      } else {
        const cw = Math.max(1.5, Math.floor(spacing * 0.68));
        for (let i = i0; i <= i1; i++) {
          const b = bars[i];
          const x = Math.round(idxToX(i));
          const isUp = b.close >= b.open;
          const col = isUp ? up : down;
          const yH = priceToY(b.high);
          const yL = priceToY(b.low);
          const yO = priceToY(b.open);
          const yC = priceToY(b.close);
          const top = Math.min(yO, yC);
          const h = Math.max(1.2, Math.abs(yC - yO));

          ctx.fillStyle = col;
          ctx.fillRect(x - 0.5, yH, 1, Math.max(1, yL - yH));
          if (st === "hollow" && isUp) {
            ctx.fillStyle = bg;
            ctx.fillRect(x - cw * 0.5, top, cw, h);
            ctx.strokeStyle = col;
            ctx.lineWidth = 1.1;
            ctx.strokeRect(x - cw * 0.5 + 0.5, top + 0.5, Math.max(1, cw - 1), Math.max(1, h - 1));
          } else {
            ctx.fillStyle = col;
            ctx.fillRect(x - cw * 0.5, top, cw, h);
          }
        }
      }

      // User Trendline Drawings
      if (isPrimary && this.state.layout === "1x1") {
        const drawSeg = (x0, y0, x1, y1, dashed) => {
          ctx.save();
          ctx.strokeStyle = "#4D60FD";
          ctx.lineWidth = 1.8;
          if (dashed) ctx.setLineDash([5, 4]);
          ctx.beginPath(); ctx.moveTo(x0, y0); ctx.lineTo(x1, y1); ctx.stroke();
          ctx.fillStyle = "#ffffff";
          [[x0, y0], [x1, y1]].forEach(([px, py]) => {
            ctx.beginPath(); ctx.arc(px, py, 3.5, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
          });
          ctx.restore();
        };
        this.state.drawings.forEach((d) => drawSeg(idxToX(d.idx0), priceToY(d.price0), idxToX(d.idx1), priceToY(d.price1), false));
        if (this.state.drawDraft && this.state.hover.active) {
          drawSeg(idxToX(this.state.drawDraft.idx0), priceToY(this.state.drawDraft.price0), this.state.hover.x, this.state.hover.y, true);
        }
      }

      // Last price dotted line
      const lastBar = bars[n - 1];
      const lastY = priceToY(lastBar.close);
      const lastCol = lastBar.close >= lastBar.open ? up : down;
      ctx.strokeStyle = lastCol;
      ctx.globalAlpha = 0.7;
      ctx.setLineDash([3, 3]);
      ctx.beginPath(); ctx.moveTo(rc.x, lastY); ctx.lineTo(rc.x + dataW, lastY); ctx.stroke();
      ctx.setLineDash([]);
      ctx.globalAlpha = 1;

      ctx.restore(); // end main pane data clip

      // Sub-pane: Elder Ray
      if (showSub) {
        const subY = rc.y + mainH;
        ctx.fillStyle = borderCol;
        ctx.fillRect(rc.x, subY, rc.w, 1);
        const er = calcElderRay(bars, 13);
        let maxAbs = 1e-6;
        for (let i = i0; i <= i1; i++) {
          maxAbs = Math.max(maxAbs, Math.abs(er.bull[i]), Math.abs(er.bear[i]));
        }
        const midY = subY + subH * 0.56;
        ctx.strokeStyle = gridCol;
        ctx.beginPath(); ctx.moveTo(rc.x, midY); ctx.lineTo(rc.x + dataW, midY); ctx.stroke();
        const cw = Math.max(1.5, spacing * 0.6);
        for (let i = i0; i <= i1; i++) {
          const x = idxToX(i);
          if (er.bull[i] > 0) {
            const bh = (er.bull[i] / maxAbs) * (subH * 0.42);
            ctx.fillStyle = up;
            ctx.fillRect(x - cw * 0.5, midY - bh, cw, bh);
          }
          if (er.bear[i] < 0) {
            const bh = (Math.abs(er.bear[i]) / maxAbs) * (subH * 0.34);
            ctx.fillStyle = down;
            ctx.fillRect(x - cw * 0.5, midY, cw, bh);
          }
        }
        ctx.font = "500 11px Inter, sans-serif";
        ctx.textAlign = "left";
        ctx.textBaseline = "top";
        ctx.fillStyle = muted;
        ctx.fillText("Elder Ray (13)", rc.x + 12, subY + 7);
      }

      // Bottom-left Official Kense OS Brand Logo (with subtle backing pill for readability over tall Elder Ray bars)
      if (rc.logo) {
        const lx = rc.x + 10;
        const ly = rc.y + rc.h - timeH - 29;
        ctx.fillStyle = dark ? "rgba(21, 22, 25, 0.78)" : "rgba(255, 255, 255, 0.82)";
        ctx.beginPath();
        ctx.roundRect(lx - 3, ly - 3, 28, 28, 6);
        ctx.fill();
        drawKenseLogo(ctx, lx, ly, 22, dark);
      }

      // Right Price Axis
      const axX = rc.x + dataW;
      ctx.fillStyle = borderCol;
      ctx.fillRect(axX, rc.y, 1, rc.h - timeH);
      ctx.font = "500 10.5px 'Fira Code', monospace";
      ctx.textAlign = "left";
      ctx.textBaseline = "middle";
      ctx.fillStyle = muted;
      for (let s = 1; s < pSteps; s++) {
        const y = rc.y + (mainH / pSteps) * s;
        const p = maxP - ((maxP - minP) / pSteps) * s;
        ctx.fillText(fmtPrice(p, meta.dec), axX + 7, y);
      }
      // Live Price + Countdown Badge
      const hh = String(Math.floor(this.countdownSec / 3600)).padStart(2, "0");
      const mm = String(Math.floor((this.countdownSec % 3600) / 60)).padStart(2, "0");
      const ss = String(this.countdownSec % 60).padStart(2, "0");
      const pillY = Math.max(rc.y + 4, Math.min(rc.y + mainH - 32, lastY - 15));
      ctx.fillStyle = lastCol;
      ctx.beginPath();
      ctx.roundRect(axX + 2, pillY, axisW - 5, 30, 4);
      ctx.fill();
      ctx.fillStyle = "#ffffff";
      ctx.font = "600 10.5px 'Fira Code', monospace";
      ctx.fillText(fmtPrice(lastBar.close, meta.dec), axX + 7, pillY + 10);
      ctx.font = "400 9.5px 'Fira Code', monospace";
      ctx.fillStyle = "rgba(255,255,255,0.85)";
      ctx.fillText(`${hh}:${mm}:${ss}`, axX + 7, pillY + 22);

      // Bottom Time Axis
      const tY = rc.y + rc.h - timeH;
      ctx.fillStyle = borderCol;
      ctx.fillRect(rc.x, tY, rc.w, 1);
      ctx.fillStyle = muted;
      ctx.font = "500 10.5px Inter, sans-serif";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      for (let i = Math.floor(i0 / barStep) * barStep; i <= i1; i += barStep) {
        if (i < 0 || i >= n) continue;
        const x = idxToX(i);
        if (x > rc.x + 28 && x < axX - 28) ctx.fillText(fmtDate(bars[i].time), x, tY + timeH * 0.5);
      }

      // Crosshair & Active Bar Index
      let activeIdx = n - 1;
      const inCell = this.state.hover.active
        && this.state.hover.x >= rc.x && this.state.hover.x <= axX
        && this.state.hover.y >= rc.y && this.state.hover.y <= tY;
      if (inCell) {
        activeIdx = Math.max(0, Math.min(n - 1, Math.round(xToIdx(this.state.hover.x))));
        const cx = Math.round(idxToX(activeIdx)) + 0.5;
        const cy = Math.round(this.state.hover.y) + 0.5;
        ctx.strokeStyle = dark ? "rgba(255,255,255,0.28)" : "rgba(0,0,0,0.28)";
        ctx.setLineDash([4, 4]);
        ctx.beginPath(); ctx.moveTo(cx, rc.y); ctx.lineTo(cx, tY); ctx.stroke();
        ctx.beginPath(); ctx.moveTo(rc.x, cy); ctx.lineTo(axX, cy); ctx.stroke();
        ctx.setLineDash([]);

        if (cy < rc.y + mainH) {
          const hp = yToPrice(cy);
          ctx.fillStyle = dark ? "#363a45" : "#1e222d";
          ctx.beginPath(); ctx.roundRect(axX + 2, cy - 10, axisW - 5, 20, 3); ctx.fill();
          ctx.fillStyle = "#ffffff";
          ctx.textAlign = "left";
          ctx.font = "600 10.5px 'Fira Code', monospace";
          ctx.fillText(fmtPrice(hp, meta.dec), axX + 7, cy);
        }
        ctx.fillStyle = dark ? "#363a45" : "#1e222d";
        ctx.beginPath(); ctx.roundRect(cx - 32, tY + 3, 64, 20, 3); ctx.fill();
        ctx.fillStyle = "#ffffff";
        ctx.textAlign = "center";
        ctx.font = "600 10px Inter, sans-serif";
        ctx.fillText(fmtDate(bars[activeIdx].time), cx, tY + 13);
      }

      // Statusline OHLC + Legend
      const ab = bars[activeIdx];
      const chg = ab.close - ab.open;
      const pct = ab.open ? (chg / ab.open) * 100 : 0;
      const vCol = chg >= 0 ? up : down;
      let sx = rc.x + 12;
      const sy = rc.y + 14;
      ctx.fillStyle = meta.color;
      ctx.beginPath(); ctx.arc(sx + 7, sy, 7, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = "#ffffff";
      ctx.font = "700 9px Inter, sans-serif";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(meta.ticker[0], sx + 7, sy + 0.5);
      sx += 20;
      ctx.textAlign = "left";
      ctx.fillStyle = fg;
      ctx.font = "700 12.5px Inter, sans-serif";
      ctx.fillText(meta.ticker, sx, sy);
      sx += ctx.measureText(meta.ticker).width + 8;
      ctx.fillStyle = muted;
      ctx.font = "500 11px Inter, sans-serif";
      const subTag = `· ${meta.ex} · 1D`;
      ctx.fillText(subTag, sx, sy);
      sx += ctx.measureText(subTag).width + 12;

      if (rc.w > 480) {
        ctx.font = "500 11px 'Fira Code', monospace";
        const parts = [
          ["O ", fmtPrice(ab.open, meta.dec)],
          ["H ", fmtPrice(ab.high, meta.dec)],
          ["L ", fmtPrice(ab.low, meta.dec)],
          ["C ", fmtPrice(ab.close, meta.dec)],
        ];
        parts.forEach(([k, val]) => {
          ctx.fillStyle = muted; ctx.fillText(k, sx, sy); sx += ctx.measureText(k).width;
          ctx.fillStyle = vCol; ctx.fillText(val, sx, sy); sx += ctx.measureText(val).width + 8;
        });
        const sign = pct >= 0 ? "+" : "";
        ctx.fillText(`${sign}${pct.toFixed(2)}%`, sx, sy);
      }

      // Legend Row 2 (Volume & BB)
      ctx.font = "500 11px Inter, sans-serif";
      ctx.fillStyle = muted;
      const volLbl = `${dLoc.volume} `;
      ctx.fillText(volLbl, rc.x + 12, sy + 18);
      ctx.fillStyle = vCol;
      ctx.fillText(fmtVol(ab.volume), rc.x + 12 + ctx.measureText(volLbl).width, sy + 18);

      if (bbVals && bbVals.mid[activeIdx] !== null) {
        const bx = rc.x + 12;
        ctx.fillStyle = muted;
        ctx.fillText("BB (20, 2) ", bx, sy + 34);
        let ox = bx + ctx.measureText("BB (20, 2) ").width;
        ctx.fillStyle = "#FF9800";
        const sm = fmtPrice(bbVals.mid[activeIdx], meta.dec);
        ctx.fillText(sm, ox, sy + 34); ox += ctx.measureText(sm).width + 8;
        ctx.fillStyle = "#2962FF";
        ctx.fillText(`${fmtPrice(bbVals.upper[activeIdx], meta.dec)}  ${fmtPrice(bbVals.lower[activeIdx], meta.dec)}`, ox, sy + 34);
      }

      ctx.restore();
    }
  }

  window.KTradeWebTerminal = KTradeWebTerminal;
})();
