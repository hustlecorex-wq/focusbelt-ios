/**
 * FOCUS BELT - the Instagram blocker for the iPhone.
 *
 * One file, two homes:
 *   - the app's DMs tab (a WKWebView), injected at document start in the page's own world,
 *     with the rules inlined as window.__FB_RULES and blocks reported to webkit.messageHandlers
 *   - the Safari extension (YouTube Shorts only, instagram.com is left alone there), with the
 *     rules fetched from the app through the extension's background page
 *
 * Ported from the Chrome extension's content/instagram.js, which earned every rule here on real
 * Instagram. The short version of why it works the way it does:
 *
 * THE URL DECIDES. Instagram never reloads: tapping Reels rewrites the address with pushState.
 * If the address says /reels/ you are on Reels, whatever the page looks like, and Instagram
 * renaming its CSS classes changes nothing.
 *
 * ONE REDIRECT, THEN HANDS OFF. A document that has started leaving never starts leaving again,
 * or a slow page load restarts forever and the blocked surface stays on screen.
 *
 * WHERE A BLOCK SENDS YOU: your DMs. That is the one thing this app is for on Instagram.
 *
 * A /reel/<code>/ can be fine (yours, or an account you allowed), so that path puts an opaque
 * cover up, reads the author out of the page, and only then decides. Nothing plays meanwhile.
 */
(() => {
  "use strict";

  if (window.__FB_LOADED) return;
  window.__FB_LOADED = true;

  const host = location.hostname.toLowerCase();
  const IS_IG = /(^|[.])instagram[.]com$/.test(host);
  const IS_YT = /(^|[.])youtube[.]com$/.test(host);
  if (!IS_IG && !IS_YT) return;

  /* ---------------------------------------------------------------- */
  /* where this runs                                                   */
  /* ---------------------------------------------------------------- */

  const EXT = (() => {
    try {
      if (typeof browser !== "undefined" && browser.runtime && browser.runtime.id) return browser;
    } catch {}
    try {
      if (typeof chrome !== "undefined" && chrome.runtime && chrome.runtime.id) return chrome;
    } catch {}
    return null;
  })();
  const IN_APP = !EXT;

  // Instagram in the browser stays open: only the app's own DMs tab holds it.
  if (IS_IG && !IN_APP) return;

  const DEFAULTS = {
    myHandle: "",
    allowedHandles: [],
    blockHome: true,
    blockReelsTab: true,
    blockExplore: true,
    blockSearch: true,
    blockStories: true,
    blockOtherReels: true,
    dmReelsOnce: false,
    blockShorts: true,
  };

  function withDefaults(raw) {
    const s = Object.assign({}, DEFAULTS, raw || {});
    s.allowedHandles = Array.isArray(s.allowedHandles) ? s.allowedHandles : [];
    return s;
  }

  let S = IN_APP && window.__FB_RULES ? withDefaults(window.__FB_RULES) : null;

  function report(what) {
    try {
      if (IN_APP) {
        window.webkit.messageHandlers.focusbelt.postMessage({ type: "note", what });
      } else {
        const p = EXT.runtime.sendMessage({ type: "note", what });
        if (p && p.catch) p.catch(() => {});
      }
    } catch {}
  }

  /* ---------------------------------------------------------------- */
  /* styles: injected, so the app and Safari share one file            */
  /* ---------------------------------------------------------------- */

  const CSS = `
html.fb-hold::before{content:""!important;position:fixed!important;inset:0!important;background:#0a0a0b!important;z-index:2147483646!important;pointer-events:auto!important}
html.fb-hold::after{content:var(--fb-hold-text,"Checking")!important;position:fixed!important;inset:0!important;display:flex!important;align-items:center!important;justify-content:center!important;z-index:2147483647!important;color:#8a8f98!important;font:500 14px/1.6 -apple-system,system-ui,sans-serif!important;pointer-events:none!important}
html.fb-single,html.fb-single body{overflow:hidden!important;overscroll-behavior:none!important}
html.fb-single [aria-label="Next"],html.fb-single [aria-label="Previous"]{display:none!important}
.fb-dead{filter:grayscale(1)!important;opacity:.28!important;-webkit-user-select:none!important;user-select:none!important}
.fb-dead *{pointer-events:none!important}
.fb-dead-input{opacity:.5!important}
#fb-toast{position:fixed!important;left:50%!important;bottom:calc(88px + env(safe-area-inset-bottom))!important;z-index:2147483647!important;transform:translate(-50%,14px)!important;opacity:0!important;pointer-events:none!important;transition:opacity .16s ease,transform .22s cubic-bezier(.22,1,.36,1)!important;max-width:88vw!important;padding:11px 16px!important;border-radius:14px!important;border:1px solid rgba(255,122,0,.35)!important;background:#17120d!important;box-shadow:0 12px 34px rgba(0,0,0,.5)!important;color:#f3ede6!important;font:600 14px/1.4 -apple-system,system-ui,sans-serif!important;text-align:center!important}
#fb-toast.fb-on{opacity:1!important;transform:translate(-50%,0)!important}
ytm-reel-shelf-renderer,ytm-shorts-lockup-view-model,ytm-shorts-lockup-view-model-v2,ytd-reel-shelf-renderer,ytd-rich-shelf-renderer[is-shorts],grid-shelf-view-model,ytm-pivot-bar-item-renderer:has(.pivot-shorts){display:none!important}
`;

  function addStyle() {
    if (document.getElementById("fb-style")) return;
    const el = document.createElement("style");
    el.id = "fb-style";
    el.textContent = IS_YT && !(S && S.blockShorts) ? CSS.split("\nytm-reel")[0] : CSS;
    (document.head || document.documentElement).appendChild(el);
  }

  /* ---------------------------------------------------------------- */
  /* YouTube: Shorts open as normal videos                             */
  /* ---------------------------------------------------------------- */

  if (IS_YT) {
    const shorts = () => {
      if (!S || !S.blockShorts) return;
      const m = location.pathname.match(/^\/shorts\/([A-Za-z0-9_-]{5,})/);
      if (!m) return;
      report("shorts");
      location.replace("/watch?v=" + m[1]);
    };
    const boot = () => {
      addStyle();
      shorts();
      let last = location.href;
      setInterval(() => {
        if (location.href !== last) {
          last = location.href;
          shorts();
        }
      }, 250);
    };
    if (S) boot();
    else
      loadRules((fresh) => {
        S = withDefaults(fresh);
      }).then((r) => {
        S = r;
        boot();
      });
    return;
  }

  /* ---------------------------------------------------------------- */
  /* Instagram                                                         */
  /* ---------------------------------------------------------------- */

  const SHORTCODE_KEY = "__fb_allowed_reels";
  const DMS = "https://www.instagram.com/direct/inbox/";

  /** First segments of a path that are Instagram's, not a person's. */
  const RESERVED = new Set([
    "explore", "reels", "reel", "p", "tv", "stories", "direct", "accounts", "about",
    "developer", "legal", "privacy", "terms", "challenge", "emails", "session", "ajax",
    "api", "graphql", "oauth", "web", "static", "data", "s", "e", "u", "invites", "qr",
    "nametag", "push", "create", "archive", "saved", "settings", "notifications", "wifi",
    "business", "blog", "help", "press", "your_activity", "lite", "locations", "directory",
    "topics", "igtv", "tags", "favorites", "sitemap", "download", "about-us", "explore_locations",
  ]);
  const HANDLE_RE = /^[a-z0-9._]{1,30}$/;

  let holding = false;
  let singleCode = null;
  let scrollLocked = false;
  let verifying = null;
  let leaving = null;
  const FIRST_HREF = location.href;
  let sawNavigation = false;
  let lastHref = location.href;
  let prevKind = null;

  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  function hold(on, text) {
    holding = !!on;
    const html = document.documentElement;
    if (!on) {
      html.classList.remove("fb-hold");
      return;
    }
    html.style.setProperty("--fb-hold-text", JSON.stringify(text || "Checking who this reel is from"));
    html.classList.add("fb-hold");
  }

  addStyle();
  // A reel or story URL is covered before the first byte of markup is parsed. If anything below
  // throws, the timer makes sure the page is not left dark forever.
  if (/^\/(reels?|stories)\//.test(location.pathname)) hold(true, "One moment");
  setTimeout(() => {
    if (holding && !verifying && !leaving) hold(false);
  }, 6000);

  function killVideos() {
    for (const v of document.querySelectorAll("video")) {
      try {
        v.muted = true;
        v.pause();
      } catch {}
    }
  }

  function allowedHandle(h) {
    if (!h || !S) return false;
    const l = String(h).toLowerCase();
    if (S.myHandle && l === String(S.myHandle).toLowerCase()) return true;
    return S.allowedHandles.some((x) => String(x).toLowerCase() === l);
  }

  function knownGood() {
    try {
      return new Set(JSON.parse(sessionStorage.getItem(SHORTCODE_KEY) || "[]"));
    } catch {
      return new Set();
    }
  }

  function rememberGood(code) {
    try {
      const s = knownGood();
      s.add(code);
      sessionStorage.setItem(SHORTCODE_KEY, JSON.stringify(Array.from(s).slice(-200)));
    } catch {}
  }

  /* ---------------------------------------------------------------- */
  /* what a URL is                                                     */
  /* ---------------------------------------------------------------- */

  function classify(url) {
    const seg = url.pathname.split("/").filter(Boolean);
    if (seg.length === 0) return { kind: "home" };

    const a = seg[0].toLowerCase();
    if (a === "reels") return { kind: "reelsFeed" };
    if (a === "reel") return { kind: "reel", code: seg[1] || "" };
    if (a === "explore") return { kind: "explore" };
    if (a === "stories") {
      const who = (seg[1] || "").toLowerCase();
      return { kind: "stories", handle: who === "highlights" ? "" : who };
    }
    if (a === "direct") return { kind: "direct" };
    if (a === "p" || a === "tv") return { kind: "post", code: seg[1] || "" };
    if (a === "web" && (seg[1] || "").toLowerCase() === "search") return { kind: "search" };
    if (RESERVED.has(a) || !HANDLE_RE.test(a)) return { kind: "other" };

    const tab = (seg[1] || "").toLowerCase();
    if (tab === "reels") return { kind: "profileReels", handle: a };
    return { kind: "profile", handle: a, tab };
  }

  const OK = { verdict: "ok" };
  const block = (reason, to) => ({ verdict: "block", reason, to });

  function decide(url) {
    const c = classify(url);
    switch (c.kind) {
      case "home":
        return S.blockHome ? block("home") : OK;
      case "reelsFeed":
        return S.blockReelsTab ? block("reels") : OK;
      case "explore":
        return S.blockExplore ? block("explore") : OK;
      case "search":
        return S.blockSearch ? block("search") : OK;
      case "stories":
        // Your own story (and an allowed account's) stays, like on Android.
        return S.blockStories && !allowedHandle(c.handle) ? block("stories") : OK;
      case "profileReels":
        return S.blockOtherReels && !allowedHandle(c.handle)
          ? block("reel", "https://www.instagram.com/" + c.handle + "/")
          : OK;
      case "reel":
        return decideReel(c.code, url);
      default:
        return OK;
    }
  }

  function decideReel(code, url) {
    if (!code) return block("reel");
    if (!S.blockOtherReels) return OK;
    if (singleCode && code === singleCode) return OK;
    if (knownGood().has(code)) return OK;

    // A reel sent to you: opened from the DMs, or a link opened straight in the address bar.
    // With the setting on it plays once, locked to that one reel.
    const fromDms = prevKind === "direct";
    const pasted = !sawNavigation && url.href === FIRST_HREF;
    if ((fromDms || pasted) && S.dmReelsOnce) return { verdict: "single", code };

    return { verdict: "verify", code };
  }

  /* ---------------------------------------------------------------- */
  /* reading the author out of the page                                */
  /* ---------------------------------------------------------------- */

  function biggestVideo() {
    let best = null;
    let bestArea = 0;
    for (const v of document.querySelectorAll("video")) {
      const r = v.getBoundingClientRect();
      const area = Math.max(0, r.width) * Math.max(0, r.height);
      if (area > bestArea) {
        bestArea = area;
        best = v;
      }
    }
    return best;
  }

  function firstProfileLink(root) {
    if (!root || !root.querySelectorAll) return null;
    for (const a of root.querySelectorAll('a[href^="/"]')) {
      const segs = (a.getAttribute("href") || "").split("?")[0].split("/").filter(Boolean);
      if (segs.length !== 1) continue;
      const h = segs[0].toLowerCase();
      if (RESERVED.has(h) || !HANDLE_RE.test(h)) continue;
      return h;
    }
    return null;
  }

  function fromText(text) {
    if (!text) return null;
    let m = text.match(/\(@([A-Za-z0-9._]{1,30})\)/);
    if (m) return m[1].toLowerCase();
    m = text.match(/^([A-Za-z0-9._]{1,30}) on Instagram/);
    if (m) return m[1].toLowerCase();
    return null;
  }

  /** The tightest box holding both the video and a profile link is the reel's own header. */
  function findReelAuthor() {
    let node = biggestVideo();
    for (let i = 0; i < 10 && node; i++) {
      node = node.parentElement;
      const h = firstProfileLink(node);
      if (h) return h;
    }
    const h = firstProfileLink(document.querySelector("main"));
    if (h) return h;
    const og = document.querySelector('meta[property="og:title"]');
    return fromText(document.title) || fromText(og && og.content);
  }

  /* ---------------------------------------------------------------- */
  /* acting on a decision                                              */
  /* ---------------------------------------------------------------- */

  function labelFor(reason) {
    return (
      {
        home: "The feed",
        reels: "Reels",
        explore: "Explore",
        search: "Search",
        stories: "Stories",
        reel: "That reel",
      }[reason] || "That"
    );
  }

  function leaveFor(target, reason) {
    if (leaving) return true;
    if (target.split("#")[0] === location.href.split("#")[0]) return false;

    leaving = target;
    // Up before the next paint, so the reel never shows while the DMs load behind it.
    hold(true, labelFor(reason) + " is blocked");
    killVideos();
    // If the load is cancelled, give the page back rather than leave it dark for good.
    setTimeout(() => {
      if (leaving !== target) return;
      leaving = null;
      hold(false);
      lastHref = location.href;
      enforce();
    }, 8000);

    // replace, not assign: a blocked page must not sit in the back stack.
    location.replace(target + "#fb=" + reason);
    return true;
  }

  function doBlock(reason, to) {
    if (leaving) return;
    report(reason);
    exitSingle();
    if (!leaveFor(to || DMS, reason)) {
      hold(false);
      toast(labelFor(reason) + " is blocked.");
    }
  }

  /* ---------------------------------------------------------------- */
  /* one reel, no scrolling                                            */
  /* ---------------------------------------------------------------- */

  function swallow(e) {
    e.preventDefault();
    e.stopPropagation();
  }

  function enterSingle(code) {
    const fresh = singleCode !== code;
    singleCode = code;
    hold(false);
    if (!scrollLocked) {
      scrollLocked = true;
      document.documentElement.classList.add("fb-single");
      addEventListener("wheel", swallow, { capture: true, passive: false });
      addEventListener("touchmove", swallow, { capture: true, passive: false });
    }
    if (fresh) void upgradeSingleIfAllowed(code);
  }

  async function upgradeSingleIfAllowed(code) {
    const deadline = Date.now() + 5000;
    while (Date.now() < deadline) {
      if (currentCode() !== code) return;
      const author = findReelAuthor();
      if (author) {
        if (allowedHandle(author)) {
          rememberGood(code);
          exitSingle();
        }
        return;
      }
      await sleep(150);
    }
  }

  function exitSingle() {
    singleCode = null;
    if (!scrollLocked) return;
    scrollLocked = false;
    document.documentElement.classList.remove("fb-single");
    removeEventListener("wheel", swallow, { capture: true });
    removeEventListener("touchmove", swallow, { capture: true });
  }

  /* ---------------------------------------------------------------- */
  /* the loop                                                          */
  /* ---------------------------------------------------------------- */

  async function verify(code) {
    if (verifying === code) return;
    verifying = code;
    hold(true, "Checking who this reel is from");
    killVideos();

    const deadline = Date.now() + 5000;
    let author = null;
    while (Date.now() < deadline) {
      killVideos();
      author = findReelAuthor();
      if (author) break;
      await sleep(120);
      if (currentCode() !== code) {
        verifying = null;
        return;
      }
    }

    verifying = null;
    if (currentCode() !== code) return;

    if (author && allowedHandle(author)) {
      rememberGood(code);
      hold(false);
      return;
    }
    doBlock("reel");
  }

  function currentCode() {
    const c = classify(new URL(location.href));
    return c.kind === "reel" ? c.code : null;
  }

  function enforce() {
    if (!S) return;
    const url = new URL(location.href);
    const d = decide(url);

    if (d.verdict === "block") return doBlock(d.reason, d.to);
    if (d.verdict === "single") return enterSingle(d.code);
    if (d.verdict === "verify") return void verify(d.code);

    if (singleCode && currentCode() !== singleCode) exitSingle();
    if (!leaving) hold(false);
  }

  function onUrlChange(fromHref) {
    sawNavigation = true;
    try {
      prevKind = classify(new URL(fromHref)).kind;
    } catch {
      prevKind = null;
    }
    if (singleCode) {
      const code = currentCode();
      // Swiping on to the next reel is the thing this exists to stop.
      if (code && code !== singleCode) return doBlock("reel");
      if (!code) exitSingle();
    }
    enforce();
  }

  function checkUrl() {
    if (leaving) return;
    if (location.href !== lastHref) {
      const from = lastHref;
      lastHref = location.href;
      onUrlChange(from);
    }
  }

  function watch() {
    checkUrl();
    requestAnimationFrame(watch);
  }

  // In the app the script runs in the page's own world, so Instagram's pushState itself can be
  // wrapped: the check runs in the same task, before anything paints.
  if (IN_APP) {
    for (const name of ["pushState", "replaceState"]) {
      const orig = history[name];
      history[name] = function () {
        const r = orig.apply(this, arguments);
        queueMicrotask(checkUrl);
        return r;
      };
    }
  }
  try {
    if (typeof navigation !== "undefined" && navigation && navigation.addEventListener) {
      navigation.addEventListener("navigate", (e) => {
        if (e && e.destination && e.destination.sameDocument !== false) queueMicrotask(checkUrl);
      });
    }
  } catch {}
  addEventListener("popstate", checkUrl);
  addEventListener("hashchange", checkUrl);
  addEventListener("pageshow", (e) => {
    if (!e || !e.persisted) return;
    leaving = null;
    hold(false);
    lastHref = "";
    checkUrl();
  });
  setInterval(checkUrl, 300);
  requestAnimationFrame(watch);

  /* ---------------------------------------------------------------- */
  /* greying the nav out                                               */
  /* ---------------------------------------------------------------- */

  function mark(el, label) {
    if (!el || el.dataset.fbBlocked) return;
    el.dataset.fbBlocked = label;
    el.classList.add("fb-dead");
    el.setAttribute("aria-disabled", "true");
  }

  function markAll(selector, label) {
    for (const el of document.querySelectorAll(selector)) mark(el, label);
  }

  function inDirect() {
    return classify(new URL(location.href)).kind === "direct";
  }

  function inSearchBar(svg) {
    let el = svg.parentElement;
    for (let i = 0; el && i < 4; i++, el = el.parentElement) {
      if (el.querySelector("input")) return true;
    }
    return false;
  }

  // The search box inside the DMs finds people to message, so it stays. Only Instagram's main
  // search is dead.
  function killSearchInputs() {
    const direct = inDirect();
    const sel = 'input[placeholder="Search"], input[aria-label="Search input"], input[name="queryText"]';
    for (const inp of document.querySelectorAll(sel)) {
      if (direct) {
        if (inp.dataset.fbKilled) {
          delete inp.dataset.fbKilled;
          inp.readOnly = false;
          inp.placeholder = "Search";
          inp.classList.remove("fb-dead-input");
          inp.removeEventListener("focus", inp._fbBlur, true);
        }
        continue;
      }
      if (inp.dataset.fbKilled) continue;
      inp.dataset.fbKilled = "1";
      inp.value = "";
      inp.readOnly = true;
      inp.placeholder = "Search is blocked";
      inp.classList.add("fb-dead-input");
      inp._fbBlur = () => inp.blur();
      inp.addEventListener("focus", inp._fbBlur, true);
    }
  }

  function paint() {
    if (!S) return;
    if (S.blockHome) markAll('a[href="/"]', "Home");
    if (S.blockReelsTab) markAll('a[href^="/reels"]', "Reels");
    if (S.blockExplore) markAll('a[href^="/explore"]', "Explore");
    if (S.blockStories) {
      for (const a of document.querySelectorAll('a[href^="/stories/"]')) {
        const who = (a.getAttribute("href") || "").split("/").filter(Boolean)[1] || "";
        if (!allowedHandle(who)) mark(a, "Stories");
      }
    }
    if (S.blockSearch) {
      const direct = inDirect();
      for (const svg of document.querySelectorAll('svg[aria-label="Search"], svg[aria-label="Search & explore"]')) {
        if (direct && inSearchBar(svg)) continue;
        mark(svg.closest('a,[role="link"],[role="button"],div[tabindex]'), "Search");
      }
      killSearchInputs();
    }
    if (S.blockOtherReels) {
      for (const a of document.querySelectorAll('a[href$="/reels/"]')) {
        const h = (a.getAttribute("href") || "").split("/").filter(Boolean)[0];
        if (h && !RESERVED.has(h.toLowerCase()) && !allowedHandle(h)) mark(a, "Reels");
      }
    }
  }

  /* ---------------------------------------------------------------- */
  /* taps                                                              */
  /* ---------------------------------------------------------------- */

  function rememberReelClick(target) {
    const a = target.closest && target.closest('a[href^="/reel/"]');
    if (!a) return;
    const code = (a.getAttribute("href") || "").split("/").filter(Boolean)[1];
    if (!code) return;
    const c = classify(new URL(location.href));
    const owner = c.kind === "profile" || c.kind === "profileReels" ? c.handle : null;
    if (owner && allowedHandle(owner)) rememberGood(code);
  }

  function blockedLink(target) {
    const a = target.closest('a[href^="/"]');
    if (!a) return null;
    let url;
    try {
      url = new URL(a.getAttribute("href"), location.href);
    } catch {
      return null;
    }
    const d = decide(url);
    return d.verdict === "block" ? { reason: d.reason, to: d.to } : null;
  }

  function onClick(e) {
    if (!S || leaving || !e.target || !e.target.closest) return;
    const dead = e.target.closest("[data-fb-blocked]");
    const hit = dead ? { reason: dead.dataset.fbBlocked.toLowerCase() } : blockedLink(e.target);
    if (!hit) {
      rememberReelClick(e.target);
      return;
    }
    e.preventDefault();
    e.stopPropagation();
    e.stopImmediatePropagation();
    report(hit.reason === "home" ? "home" : hit.reason);
    toast(labelFor(hit.reason) + " is blocked.");
  }

  document.addEventListener("click", onClick, true);

  /* ---------------------------------------------------------------- */
  /* toast                                                             */
  /* ---------------------------------------------------------------- */

  let toastTimer = null;

  function toast(message) {
    if (!document.body) return;
    let el = document.getElementById("fb-toast");
    if (!el) {
      el = document.createElement("div");
      el.id = "fb-toast";
      document.body.appendChild(el);
    }
    el.textContent = message;
    el.classList.add("fb-on");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove("fb-on"), 3000);
  }

  function announceArrival() {
    const m = location.hash.match(/^#fb=([a-z]+)$/);
    if (!m) return;
    try {
      history.replaceState(null, "", location.pathname + location.search);
    } catch {}
    lastHref = location.href;
    setTimeout(() => toast(labelFor(m[1]) + " is blocked. Your DMs are here."), 600);
  }

  /* ---------------------------------------------------------------- */
  /* rules                                                             */
  /* ---------------------------------------------------------------- */

  function rulesKey(s) {
    return JSON.stringify(s);
  }

  function applyRules(next) {
    const n = withDefaults(next);
    const same = S && rulesKey(S) === rulesKey(n);
    S = n;
    if (same) return;
    for (const el of document.querySelectorAll("[data-fb-blocked]")) {
      el.removeAttribute("data-fb-blocked");
      el.classList.remove("fb-dead");
      el.removeAttribute("aria-disabled");
    }
    paint();
    enforce();
  }

  // The app pushes new rules in without a reload.
  window.__FB_apply = applyRules;

  function observe() {
    const run = () => {
      paint();
      if (holding || verifying) killVideos();
    };
    let queued = false;
    const mo = new MutationObserver(() => {
      if (queued) return;
      queued = true;
      requestAnimationFrame(() => {
        queued = false;
        run();
      });
    });
    mo.observe(document.documentElement, { childList: true, subtree: true });
    run();
  }

  function afterBody(fn) {
    if (document.body) fn();
    else document.addEventListener("DOMContentLoaded", fn);
  }

  if (S) {
    enforce();
  } else {
    loadRules(applyRules).then(applyRules);
  }
  afterBody(() => {
    addStyle();
    observe();
    announceArrival();
  });

  /* ---------------------------------------------------------------- */
  /* Safari: rules come from the app                                   */
  /* ---------------------------------------------------------------- */

  /** Cached rules first (instant), then the app's current ones through onFresh. */
  function loadRules(onFresh) {
    // Hoisted for the YouTube branch above. In the app the rules are already inline.
    if (IN_APP) return Promise.resolve(withDefaults(window.__FB_RULES));
    return (async () => {
      let cached = null;
      try {
        const got = await EXT.storage.local.get("fb_rules");
        cached = got && got.fb_rules;
      } catch {}
      if (cached) {
        // Refresh in the background; the cached copy decides this page.
        fetchFresh().then((fresh) => fresh && onFresh(fresh));
        return withDefaults(cached);
      }
      const fresh = await fetchFresh();
      return withDefaults(fresh || DEFAULTS);
    })();
  }

  async function fetchFresh() {
    try {
      const r = await EXT.runtime.sendMessage({ type: "rules" });
      if (r && r.rules) {
        try {
          await EXT.storage.local.set({ fb_rules: r.rules });
        } catch {}
        return r.rules;
      }
    } catch {}
    return null;
  }
})();
