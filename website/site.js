// KTrade Standalone Website Controller — Pure Kense Monochrome Studio Craft
// Appearance (Light/Dark + 6 Kense accents + custom WCAG HEX), Bilingual zh/en,
// 3D Spring Reel, Horizon Canvas, Split Slider, 78-Indicator & 79-Drawing Explorers, Pine Script & Copy Dock.

(function () {
  "use strict";

  const DATA = window.KTRADE_DATA;
  const root = document.documentElement;
  let terminal = null;
  let currentLang = root.lang === "en" ? "en" : "zh";
  let catalogMode = "indicators";
  let catalogCat = "All";
  let catalogQuery = "";
  let activePineKey = "ema_cross";

  // ── 1. KENSE APPEARANCE (Theme + 6 Accents + Custom HEX WCAG Solver) ──
  function applyCustomHex(hex) {
    if (!/^#[0-9a-f]{6}$/i.test(hex)) return false;
    root.style.setProperty("--custom-accent", hex);
    const [r, g, b] = [1, 3, 5].map((i) => {
      const c = parseInt(hex.slice(i, i + 2), 16) / 255;
      return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    });
    const lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    root.style.setProperty("--custom-ink", lum > 0.179129 ? "#000000" : "#ffffff");
    root.dataset.accent = hex;
    try { localStorage.setItem("kui-accent", hex); } catch {}
    syncAccentUI();
    return true;
  }

  function setTheme(theme) {
    root.dataset.theme = theme;
    root.style.colorScheme = theme;
    const tc = document.querySelector('meta[name="theme-color"]');
    if (tc) tc.content = theme === "dark" ? "#000000" : "#ffffff";
    try { localStorage.setItem("theme", theme); } catch {}
  }

  function setAccent(val) {
    root.dataset.accent = val;
    try { localStorage.setItem("kui-accent", val); } catch {}
    syncAccentUI();
  }

  function syncAccentUI() {
    const cur = (root.dataset.accent || "neutral").toLowerCase();
    document.querySelectorAll("[data-accent-opt]").forEach((btn) => {
      btn.setAttribute("aria-checked", btn.dataset.accentOpt === cur ? "true" : "false");
    });
    document.querySelectorAll("[data-custom-preset]").forEach((btn) => {
      btn.classList.toggle("is-active", btn.dataset.customPreset.toLowerCase() === cur);
    });
    if (/^#[0-9a-f]{6}$/i.test(cur)) {
      const hexIn = document.querySelector("[data-custom-hex]");
      const prev = document.querySelector("[data-hex-preview]");
      if (hexIn && document.activeElement !== hexIn) hexIn.value = cur.toUpperCase();
      if (prev) prev.style.background = cur;
    }
  }

  function hslToHex(h, s, l) {
    const c = (1 - Math.abs(2 * l - 1)) * s;
    const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
    const m = l - c / 2;
    let r = 0, g = 0, b = 0;
    if (h < 60) { r = c; g = x; }
    else if (h < 120) { r = x; g = c; }
    else if (h < 180) { g = c; b = x; }
    else if (h < 240) { g = x; b = c; }
    else if (h < 300) { r = x; b = c; }
    else { r = c; b = x; }
    const to2 = (v) => Math.round((v + m) * 255).toString(16).padStart(2, "0");
    return `#${to2(r)}${to2(g)}${to2(b)}`.toUpperCase();
  }

  // ── 2. BILINGUAL SITE I18N (zh / en) ──
  function setSiteLang(lang) {
    currentLang = lang === "en" ? "en" : "zh";
    root.lang = currentLang === "en" ? "en" : "zh-CN";
    const dict = DATA.i18n[currentLang];
    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const k = el.dataset.i18n;
      if (dict[k]) el.textContent = dict[k];
    });
    document.querySelectorAll("[data-i18n-ph]").forEach((el) => {
      const k = el.dataset.i18nPh;
      if (dict[k]) el.placeholder = dict[k];
    });
    document.querySelectorAll("[data-en][data-zh]").forEach((el) => {
      el.textContent = currentLang === "en" ? el.dataset.en : el.dataset.zh;
    });
    document.querySelectorAll("[data-en-href][data-zh-href]").forEach((el) => {
      el.setAttribute("href", currentLang === "en" ? el.dataset.enHref : el.dataset.zhHref);
    });
    document.querySelectorAll("[data-en-title][data-zh-title]").forEach((el) => {
      const t = currentLang === "en" ? el.dataset.enTitle : el.dataset.zhTitle;
      el.setAttribute("title", t);
      el.setAttribute("aria-label", t);
    });
    const langBtn = document.querySelector("[data-lang-label]");
    if (langBtn) langBtn.textContent = currentLang === "en" ? "EN" : "中文";
    document.querySelectorAll("[data-site-lang]").forEach((b) => {
      b.setAttribute("aria-checked", b.dataset.siteLang === currentLang ? "true" : "false");
    });
    // Sync Hero CLI dock command & Copy buttons with active language
    const dock = document.querySelector("[data-hero-dock]");
    if (dock) {
      const cmd = currentLang === "en" ? "k task dev" : "k task dev -- --lang zh";
      dock.dataset.copyText = cmd;
      const codeEl = dock.querySelector("code");
      if (codeEl) codeEl.textContent = cmd;
    }
    document.querySelectorAll(".qs-copy").forEach((btn) => {
      if (!btn.classList.contains("is-copied")) {
        btn.textContent = currentLang === "zh" ? "复制" : "Copy";
        btn.dataset.copyLabel = btn.textContent;
      }
    });
    try { localStorage.setItem("ktrade-site-lang", currentLang); } catch {}
    updateReelText();
    renderCatalog();
    renderPineCode();
    if (terminal) terminal.setLocale(currentLang === "en" ? "en" : "zh-Hans");
  }

  // ── 3. HERO 3D VERTICAL SPRING REEL (Kense KGame Signature) ──
  const REEL_ITEMS = {
    zh: [
      "0.14 ms 原生 GPU 渲染",
      "78 项内置指标与脚本引擎",
      "16 窗格多图协同工作区",
      "79 种专业画线与行情回放",
    ],
    en: [
      "0.14 ms Native GPU Rendering",
      "78 Indicators & Pine Scripting",
      "16-Cell Synchronized Workspaces",
      "79 Drawing Tools & Bar Replay",
    ],
  };
  let reelIdx = 0;

  function updateReelText() {
    const slots = document.querySelectorAll("[data-reel-slot]");
    const list = REEL_ITEMS[currentLang];
    const prevIdx = (reelIdx - 1 + slots.length) % slots.length;
    slots.forEach((s, i) => {
      s.textContent = list[i % list.length];
      s.classList.toggle("is-active", i === reelIdx);
      s.classList.toggle("is-exit", i === prevIdx && i !== reelIdx);
    });
  }

  function advanceReel() {
    const reel = document.querySelector("[data-kt-reel]");
    if (reel) reel.classList.add("is-ready");
    reelIdx = (reelIdx + 1) % 4;
    updateReelText();
  }

  // ── 4. HERO WHISPER-SOFT HORIZON WAVE CANVAS ──
  function initHeroCanvas() {
    const canvas = document.querySelector("[data-hero-canvas]");
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    let w = 0, h = 0;
    const resize = () => {
      const r = canvas.parentElement.getBoundingClientRect();
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      w = r.width; h = r.height;
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    };
    resize();
    window.addEventListener("resize", resize);

    let t = 0;
    let heroVisible = true;
    let rafId = 0;
    const schedule = () => {
      if (!rafId && heroVisible && !document.hidden) rafId = requestAnimationFrame(draw);
    };
    if ("IntersectionObserver" in window) {
      new IntersectionObserver((entries) => {
        heroVisible = entries.some((e) => e.isIntersecting);
        schedule();
      }, { rootMargin: "120px" }).observe(canvas);
    }
    document.addEventListener("visibilitychange", schedule);
    const draw = () => {
      rafId = 0;
      if (!heroVisible || document.hidden) return;
      t += 0.008;
      ctx.clearRect(0, 0, w, h);
      const dark = root.dataset.theme === "dark";
      // Subtle Kense drafting grid
      ctx.strokeStyle = dark ? "rgba(255,255,255,0.04)" : "rgba(0,0,0,0.045)";
      ctx.lineWidth = 1;
      for (let x = 0; x < w; x += 48) {
        ctx.beginPath(); ctx.moveTo(x + 0.5, 0); ctx.lineTo(x + 0.5, h); ctx.stroke();
      }
      for (let y = 0; y < h; y += 48) {
        ctx.beginPath(); ctx.moveTo(0, y + 0.5); ctx.lineTo(w, y + 0.5); ctx.stroke();
      }
      // Whisper-soft market horizon wave in Kense Blue
      for (let layer = 0; layer < 3; layer++) {
        ctx.beginPath();
        const base = h * (0.58 + layer * 0.11);
        for (let x = 0; x <= w; x += 12) {
          const y = base + Math.sin(x * 0.0042 + t + layer * 1.4) * (18 + layer * 7) + Math.cos(x * 0.009 - t * 0.7) * 8;
          if (x === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
        }
        ctx.strokeStyle = layer === 0
          ? "rgba(77, 96, 253, 0.34)"
          : dark ? `rgba(255,255,255,${0.12 - layer * 0.03})` : `rgba(0,0,0,${0.10 - layer * 0.025})`;
        ctx.lineWidth = layer === 0 ? 1.5 : 1;
        ctx.stroke();
      }
      schedule();
    };
    schedule();
  }

  // ── 5. SHOWCASE TABS & DARK/LIGHT SPLIT SLIDER ──
  function initShowcase() {
    const tabs = document.querySelectorAll("[data-shot-tab]");
    const panels = document.querySelectorAll("[data-shot-panel]");
    tabs.forEach((tab) => {
      tab.addEventListener("click", () => {
        const key = tab.dataset.shotTab;
        tabs.forEach((t) => {
          const on = t.dataset.shotTab === key;
          t.classList.toggle("is-active", on);
          t.setAttribute("aria-selected", on ? "true" : "false");
        });
        panels.forEach((p) => { p.hidden = p.dataset.shotPanel !== key; });
        if (key === "live" && terminal) {
          requestAnimationFrame(() => terminal.resize());
        }
      });
    });

    const splitWrap = document.querySelector("[data-split-compare]");
    if (splitWrap) {
      const top = splitWrap.querySelector("[data-split-top]");
      const handle = splitWrap.querySelector("[data-split-handle]");
      let active = false;
      const update = (clientX) => {
        const r = splitWrap.getBoundingClientRect();
        const pct = Math.max(4, Math.min(96, ((clientX - r.left) / r.width) * 100));
        top.style.clipPath = `inset(0 ${100 - pct}% 0 0)`;
        handle.style.left = `${pct}%`;
      };
      splitWrap.addEventListener("pointerdown", (e) => {
        active = true;
        splitWrap.setPointerCapture(e.pointerId);
        update(e.clientX);
      });
      splitWrap.addEventListener("pointermove", (e) => { if (active) update(e.clientX); });
      splitWrap.addEventListener("pointerup", () => { active = false; });
    }
  }

  // ── 6. INTERACTIVE 78-INDICATOR & 79-DRAWING EXPLORER ──
  const IND_CATS = ["All", "Built-ins", "Averages", "Bands", "Oscillators", "Trend", "Volatility", "Volume", "Overlays"];
  const DRAW_CATS = ["All", "Lines", "FibGann", "Patterns", "Shapes", "Annotations", "MeasurePos"];
  const DRAW_LABELS = {
    zh: { All: "全部 (79)", Lines: "线条与通道", FibGann: "斐波那契 / SMC", Patterns: "谐波与波浪", Shapes: "图形与画笔", Annotations: "文本与标注", MeasurePos: "仓位与测量" },
    en: { All: "All (79)", Lines: "Lines & Channels", FibGann: "Fib / SMC / Gann", Patterns: "Patterns & Waves", Shapes: "Shapes & Brush", Annotations: "Annotations", MeasurePos: "Forecast & Measure" },
  };
  const IND_LABELS = {
    zh: { All: "全部 (78)", "Built-ins": "内置", Averages: "均线", Bands: "通道", Oscillators: "震荡", Trend: "趋势", Volatility: "波动率", Volume: "成交量", Overlays: "叠加" },
    en: { All: "All (78)", "Built-ins": "Built-ins", Averages: "Averages", Bands: "Bands", Oscillators: "Oscillators", Trend: "Trend", Volatility: "Volatility", Volume: "Volume", Overlays: "Overlays" },
  };

  function renderCatalog() {
    const pillsEl = document.querySelector("[data-cat-pills]");
    const gridEl = document.querySelector("[data-cat-grid]");
    if (!pillsEl || !gridEl) return;

    const cats = catalogMode === "indicators" ? IND_CATS : DRAW_CATS;
    const lblMap = catalogMode === "indicators" ? IND_LABELS[currentLang] : DRAW_LABELS[currentLang];
    if (!cats.includes(catalogCat)) catalogCat = "All";

    pillsEl.innerHTML = cats.map((c) => (
      `<button type="button" class="cat-pill${c === catalogCat ? " is-active" : ""}" data-cat-pick="${c}">${lblMap[c] || c}</button>`
    )).join("");
    pillsEl.querySelectorAll("[data-cat-pick]").forEach((btn) => {
      btn.addEventListener("click", () => {
        catalogCat = btn.dataset.catPick;
        renderCatalog();
      });
    });

    const q = catalogQuery.trim().toLowerCase();
    if (catalogMode === "indicators") {
      const items = DATA.indicators.filter((it) => {
        if (catalogCat !== "All" && it.cat !== catalogCat) return false;
        if (q && !it.name.toLowerCase().includes(q) && !it.id.toLowerCase().includes(q) && !it.short.toLowerCase().includes(q)) return false;
        return true;
      });
      const countEl = document.querySelector("[data-cat-count]");
      if (countEl) countEl.textContent = String(items.length);
      gridEl.innerHTML = items.map((it) => {
        const badge = it.overlay
          ? (currentLang === "zh" ? "主图叠加" : "Overlay")
          : (currentLang === "zh" ? "独立副图" : "Sub-Pane");
        return `<div class="cat-item">
          <div class="cat-item-top">
            <span class="cat-item-name"><span class="cat-dot" style="background:${it.color}"></span>${it.name}</span>
          </div>
          <div class="cat-item-sub"><span>${it.short} · ${it.cat}</span><span class="cat-badge">${badge}</span></div>
        </div>`;
      }).join("");
    } else {
      const items = DATA.drawings.filter((it) => {
        if (catalogCat !== "All" && it.group !== catalogCat) return false;
        if (q && !it.name.toLowerCase().includes(q) && !it.id.toLowerCase().includes(q) && !it.sub.toLowerCase().includes(q)) return false;
        return true;
      });
      const countEl = document.querySelector("[data-cat-count]");
      if (countEl) countEl.textContent = String(items.length);
      gridEl.innerHTML = items.map((it) => {
        const sc = it.sc ? `<span class="cat-badge">${it.sc}</span>` : `<span class="cat-badge">${it.sub}</span>`;
        return `<div class="cat-item">
          <div class="cat-item-top">
            <span class="cat-item-name"><span class="cat-dot" style="background:${it.color}"></span>${it.name}</span>
          </div>
          <div class="cat-item-sub"><span>${it.id}</span>${sc}</div>
        </div>`;
      }).join("");
    }
  }

  // ── 7. PINE-SUBSET HIGHLIGHTER & 8-LOCALE LIVE PREVIEW ──
  function highlightPine(code) {
    const esc = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    return esc(code)
      .replace(/(".*?")/g, '<span class="st">$1</span>')
      .replace(/\b(indicator|plot|hline|true|false)\b/g, '<span class="kw">$1</span>')
      .replace(/\b(ta\.[a-z_]+)\b/g, '<span class="dt">$1</span>')
      .replace(/(#[0-9a-fA-F]{6}|\b\d+(?:\.\d+)?\b)/g, '<span class="dv">$1</span>');
  }

  function renderPineCode() {
    const pre = document.querySelector("[data-pine-code]");
    if (!pre) return;
    const preset = DATA.pinePresets[activePineKey] || DATA.pinePresets.ema_cross;
    pre.innerHTML = highlightPine(preset.code);
    document.querySelectorAll("[data-pine-tab]").forEach((t) => {
      const k = t.dataset.pineTab;
      t.classList.toggle("is-active", k === activePineKey);
      const p = DATA.pinePresets[k];
      if (p) t.textContent = currentLang === "zh" ? p.title_zh : p.title_en;
    });
  }

  function initLocaleShowcase() {
    const grid = document.querySelector("[data-locale-grid]");
    const preview = document.querySelector("[data-locale-preview]");
    if (!grid || !preview) return;
    let selected = "zh-Hans";
    const render = () => {
      const keys = Object.keys(DATA.locales);
      grid.innerHTML = keys.map((k) => {
        const l = DATA.locales[k];
        return `<button type="button" class="locale-chip${k === selected ? " is-active" : ""}" data-loc-card="${k}"><strong>${l.native}</strong><span>${l.code}</span></button>`;
      }).join("");
      grid.querySelectorAll("[data-loc-card]").forEach((b) => {
        b.addEventListener("click", () => {
          selected = b.dataset.locCard;
          render();
          if (terminal) terminal.setLocale(selected);
        });
      });
      const cur = DATA.locales[selected];
      const rows = [
        ["Indicators", cur.indicators],
        ["Replay", cur.replay],
        ["Volume", cur.volume],
        ["Settings", cur.sample.title],
        ["Theme Tab", cur.sample.tab],
        ["Bull / Bear", `${cur.sample.bull} / ${cur.sample.bear}`],
        ["Scale", `${cur.log} · ${cur.auto}`],
        ["Actions", `${cur.sample.reset} · ${cur.sample.done}`],
      ];
      preview.innerHTML = rows.map(([k, v]) => `<div class="lp-row"><span class="lp-k">${k}</span><span class="lp-v">${v}</span></div>`).join("");
    };
    render();
  }

  // ── 8. COPY BUTTONS, BACK-TO-TOP RING & SCROLL REVEAL ──
  function initCopyButtons() {
    document.querySelectorAll("[data-copy-text]").forEach((btn) => {
      btn.addEventListener("click", async () => {
        const txt = btn.dataset.copyText;
        try { await navigator.clipboard.writeText(txt); } catch {}
        btn.classList.add("is-copied");
        const prev = btn.dataset.copyLabel || btn.textContent;
        if (btn.classList.contains("qs-copy")) {
          btn.dataset.copyLabel = prev;
          btn.textContent = currentLang === "zh" ? "已复制 ✓" : "Copied ✓";
        }
        setTimeout(() => {
          btn.classList.remove("is-copied");
          if (btn.classList.contains("qs-copy")) btn.textContent = prev;
        }, 1600);
      });
    });
  }

  function initScrollUI() {
    const fab = document.querySelector("[data-btt]");
    const ring = document.querySelector(".btt-fill");
    const circ = 2 * Math.PI * 18.5;
    if (fab && ring) {
      const onScroll = () => {
        const st = window.scrollY;
        const max = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
        const pct = Math.min(1, Math.max(0, st / max));
        ring.style.strokeDashoffset = String(circ * (1 - pct));
        fab.classList.toggle("is-shown", st > 320);
      };
      window.addEventListener("scroll", onScroll, { passive: true });
      fab.addEventListener("click", () => window.scrollTo({ top: 0, behavior: "smooth" }));
      onScroll();
    }

    const reveals = Array.from(document.querySelectorAll(".reveal"));
    const revealVisible = () => {
      const vh = window.innerHeight || 900;
      reveals.forEach((el) => {
        if (el.classList.contains("is-visible")) return;
        const r = el.getBoundingClientRect();
        if (r.top < vh + 240) el.classList.add("is-visible");
      });
    };
    revealVisible();
    root.classList.add("js-reveal");
    window.addEventListener("scroll", revealVisible, { passive: true });

    const io = new IntersectionObserver((entries) => {
      entries.forEach((e) => {
        if (e.isIntersecting) {
          e.target.classList.add("is-visible");
          io.unobserve(e.target);
        }
      });
    }, { rootMargin: "240px 0px", threshold: 0.01 });
    reveals.forEach((el) => {
      if (!el.classList.contains("is-visible")) io.observe(el);
    });
  }

  // ── 9. BOOTSTRAP ──
  document.addEventListener("DOMContentLoaded", () => {
    // Theme toggle
    const themeBtn = document.querySelector("[data-theme-toggle]");
    if (themeBtn) {
      themeBtn.addEventListener("click", () => {
        setTheme(root.dataset.theme === "dark" ? "light" : "dark");
      });
    }

    // Popovers (Accent & Lang)
    const accentTrigger = document.querySelector("[data-accent-trigger]");
    const accentMenu = document.querySelector("[data-accent-menu]");
    const langTrigger = document.querySelector("[data-lang-trigger]");
    const langMenu = document.querySelector("[data-lang-menu]");

    const closeAllPop = () => {
      if (accentMenu) accentMenu.hidden = true;
      if (langMenu) langMenu.hidden = true;
      if (accentTrigger) accentTrigger.setAttribute("aria-expanded", "false");
      if (langTrigger) langTrigger.setAttribute("aria-expanded", "false");
    };
    document.addEventListener("kt:close-popovers", (e) => {
      if (!e.detail || (e.detail.except !== accentMenu && e.detail.except !== langMenu)) closeAllPop();
    });

    if (accentTrigger && accentMenu) {
      accentTrigger.addEventListener("click", (e) => {
        e.stopPropagation();
        const open = accentMenu.hidden;
        document.dispatchEvent(new CustomEvent("kt:close-popovers", { detail: { except: accentMenu } }));
        closeAllPop();
        accentMenu.hidden = !open;
        accentTrigger.setAttribute("aria-expanded", String(open));
      });
      accentMenu.addEventListener("click", (e) => e.stopPropagation());
      document.querySelectorAll("[data-accent-opt]").forEach((btn) => {
        btn.addEventListener("click", () => { setAccent(btn.dataset.accentOpt); closeAllPop(); });
      });
      const hexIn = document.querySelector("[data-custom-hex]");
      const preview = document.querySelector("[data-hex-preview]");
      const hueBar = document.querySelector("[data-hue-slider]");
      const hueThumb = document.querySelector("[data-hue-thumb]");
      const setCustomColor = (hex) => {
        if (!/^#[0-9a-f]{6}$/i.test(hex)) return;
        if (hexIn) hexIn.value = hex.toUpperCase();
        if (preview) preview.style.background = hex;
        applyCustomHex(hex);
      };
      document.querySelectorAll("[data-custom-preset]").forEach((btn) => {
        btn.addEventListener("click", () => setCustomColor(btn.dataset.customPreset));
      });
      if (hueBar && hueThumb) {
        const updateHue = (clientX) => {
          const r = hueBar.getBoundingClientRect();
          const frac = Math.min(1, Math.max(0, (clientX - r.left) / Math.max(1, r.width)));
          const deg = Math.round(frac * 360);
          hueThumb.style.left = `${(frac * 100).toFixed(1)}%`;
          hueBar.setAttribute("aria-valuenow", String(deg));
          setCustomColor(hslToHex(deg % 360, 0.84, 0.56));
        };
        let draggingHue = false;
        hueBar.addEventListener("pointerdown", (e) => {
          draggingHue = true;
          hueBar.setPointerCapture(e.pointerId);
          updateHue(e.clientX);
        });
        hueBar.addEventListener("pointermove", (e) => { if (draggingHue) updateHue(e.clientX); });
        hueBar.addEventListener("pointerup", () => { draggingHue = false; });
        hueBar.addEventListener("keydown", (e) => {
          const curDeg = Number(hueBar.getAttribute("aria-valuenow") || 234);
          let next = curDeg;
          if (e.key === "ArrowRight") next = (curDeg + 10) % 360;
          else if (e.key === "ArrowLeft") next = (curDeg - 10 + 360) % 360;
          else return;
          e.preventDefault();
          hueThumb.style.left = `${((next / 360) * 100).toFixed(1)}%`;
          hueBar.setAttribute("aria-valuenow", String(next));
          setCustomColor(hslToHex(next, 0.84, 0.56));
        });
      }
      if (hexIn) {
        hexIn.addEventListener("input", () => {
          const v = hexIn.value.trim();
          if (/^#[0-9a-f]{6}$/i.test(v)) setCustomColor(v);
        });
      }
    }

    if (langTrigger && langMenu) {
      langTrigger.addEventListener("click", (e) => {
        e.stopPropagation();
        const open = langMenu.hidden;
        document.dispatchEvent(new CustomEvent("kt:close-popovers", { detail: { except: langMenu } }));
        closeAllPop();
        langMenu.hidden = !open;
        langTrigger.setAttribute("aria-expanded", String(open));
      });
      langMenu.addEventListener("click", (e) => e.stopPropagation());
      document.querySelectorAll("[data-site-lang]").forEach((b) => {
        b.addEventListener("click", () => { setSiteLang(b.dataset.siteLang); closeAllPop(); });
      });
    }

    document.addEventListener("click", closeAllPop);
    document.addEventListener("keydown", (e) => { if (e.key === "Escape") closeAllPop(); });

    // Live Terminal
    const termRoot = document.querySelector("[data-kt-terminal]");
    if (termRoot && window.KTradeWebTerminal) {
      terminal = new window.KTradeWebTerminal(termRoot);
    }

    // Catalog explorer tabs & search
    document.querySelectorAll("[data-cat-mode]").forEach((btn) => {
      btn.addEventListener("click", () => {
        catalogMode = btn.dataset.catMode;
        catalogCat = "All";
        document.querySelectorAll("[data-cat-mode]").forEach((b) => b.classList.toggle("is-active", b.dataset.catMode === catalogMode));
        renderCatalog();
      });
    });
    const searchIn = document.querySelector("[data-cat-search]");
    const searchClear = document.querySelector("[data-cat-search-clear]");
    if (searchIn) {
      const syncSearch = () => {
        catalogQuery = searchIn.value;
        if (searchClear) searchClear.hidden = catalogQuery.length === 0;
        renderCatalog();
      };
      searchIn.addEventListener("input", syncSearch);
      if (searchClear) {
        searchClear.addEventListener("click", () => {
          searchIn.value = "";
          syncSearch();
          searchIn.focus();
        });
      }
    }

    // Pine Script tabs
    document.querySelectorAll("[data-pine-tab]").forEach((btn) => {
      btn.addEventListener("click", () => {
        activePineKey = btn.dataset.pineTab;
        renderPineCode();
      });
    });

    // Spring Reel
    const reelBtn = document.querySelector("[data-kt-reel]");
    if (reelBtn) reelBtn.addEventListener("click", advanceReel);
    setInterval(advanceReel, 3400);

    // Determine initial language (?lang=en or saved or html lang)
    const params = new URLSearchParams(location.search);
    const forced = params.get("lang");
    let savedLang = null;
    try { savedLang = localStorage.getItem("ktrade-site-lang"); } catch {}
    const initLang = forced || (root.dataset.defaultLang) || savedLang || "zh";

    syncAccentUI();
    initHeroCanvas();
    initShowcase();
    initLocaleShowcase();
    initCopyButtons();
    initScrollUI();
    setSiteLang(initLang);
  });
})();

(function initKenseUnifiedMega() {
  var cluster = document.querySelector("[data-kense-nav-cluster]");
  var veil = document.querySelector("[data-kense-nav-veil]");
  if (!cluster || cluster.hasAttribute("data-nav-bound")) return;
  cluster.setAttribute("data-nav-bound", "");
  var openKey = null, timer = 0;
  function clearTimer() { if (timer) { clearTimeout(timer); timer = 0; } }
  function clearHl(scope) {
    if (!scope) return;
    scope.querySelectorAll("[data-mega-col]").forEach(function (col) {
      col.removeAttribute("data-has-highlight");
      var hl = col.querySelector(".kense-mega-highlight");
      if (hl) hl.style.opacity = "0";
    });
  }
  function moveHl(entry) {
    var col = entry.closest("[data-mega-col]");
    if (!col) return;
    var panel = col.closest(".kense-mega-panel");
    if (panel) panel.querySelectorAll("[data-mega-col]").forEach(function (o) {
      if (o !== col) { o.removeAttribute("data-has-highlight"); var h = o.querySelector(".kense-mega-highlight"); if (h) h.style.opacity = "0"; }
    });
    var hl = col.querySelector(".kense-mega-highlight");
    if (!hl) return;
    var cr = col.getBoundingClientRect(), er = entry.getBoundingClientRect();
    col.setAttribute("data-has-highlight", "");
    hl.style.width = er.width.toFixed(1) + "px";
    hl.style.height = er.height.toFixed(1) + "px";
    hl.style.transform = "translate3d(" + (er.left - cr.left).toFixed(1) + "px," + (er.top - cr.top).toFixed(1) + "px,0)";
    hl.style.opacity = "1";
  }
  function setMenu(next) {
    clearTimer();
    if (openKey === next) return;
    openKey = next;
    if (next) cluster.setAttribute("data-menu-active", ""); else cluster.removeAttribute("data-menu-active");
    cluster.querySelectorAll("[data-kense-menu-toggle]").forEach(function (b) {
      b.setAttribute("aria-expanded", b.getAttribute("data-kense-menu-toggle") === next ? "true" : "false");
    });
    cluster.querySelectorAll("[data-kense-mega]").forEach(function (p) {
      var on = p.getAttribute("data-kense-mega") === next;
      if (on) { p.setAttribute("data-open", ""); p.removeAttribute("inert"); p.setAttribute("aria-hidden", "false"); }
      else { p.removeAttribute("data-open"); p.setAttribute("inert", ""); p.setAttribute("aria-hidden", "true"); clearHl(p); }
    });
    if (veil) { if (next) veil.setAttribute("data-open", ""); else veil.removeAttribute("data-open"); }
  }
  cluster.addEventListener("pointerover", function (e) {
    if (e.pointerType === "touch") return;
    clearTimer();
    var btn = e.target.closest && e.target.closest("[data-kense-menu-toggle]");
    if (btn) { clearHl(cluster); if ((window.innerWidth || 1024) >= 760) setMenu(btn.getAttribute("data-kense-menu-toggle")); return; }
    if (e.target.closest && e.target.closest(".company-nav-link")) { setMenu(null); return; }
    var entry = e.target.closest && e.target.closest("[data-mega-entry]");
    if (entry) moveHl(entry); else clearHl(cluster);
  });
  cluster.addEventListener("pointerleave", function (e) {
    if (e.pointerType === "touch") return;
    clearHl(cluster);
    if (!openKey) return;
    clearTimer();
    timer = setTimeout(function () { setMenu(null); timer = 0; }, 175);
  });
  cluster.addEventListener("click", function (e) {
    var btn = e.target.closest && e.target.closest("[data-kense-menu-toggle]");
    if (btn) { e.preventDefault(); var k = btn.getAttribute("data-kense-menu-toggle"); setMenu(openKey === k ? null : k); return; }
    if (e.target.closest && e.target.closest(".kense-mega-panel a")) setMenu(null);
  });
  if (veil) veil.addEventListener("click", function () { setMenu(null); });
  document.addEventListener("keydown", function (e) { if (e.key === "Escape" && openKey) setMenu(null); });
})();
