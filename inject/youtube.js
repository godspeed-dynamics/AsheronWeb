// YouTube sends its ads from the same servers as its films, so address lists cannot tell them apart. But every answer says where
// the ads go; without that part the player shows none. Runs in the page itself, before its own scripts.
(() => {
  "use strict";
  if (!/(^|\.)youtube(-nocookie)?\.com$/.test(location.hostname)) return;
  const ADS = ["adPlacements", "playerAds", "adSlots", "adBreakHeartbeatParams"];
  const clean = o => {
    if (o && typeof o === "object") for (const x of [o, o.playerResponse, o[2]?.playerResponse, ...(Array.isArray(o) ? o.map(i => i?.playerResponse) : [])]) if (x && typeof x === "object") for (const k of ADS) if (k in x) delete x[k];
    return o;
  };
  const parse = JSON.parse, json = Response.prototype.json;
  JSON.parse = function (...a) { return clean(parse.apply(this, a)); };
  Response.prototype.json = async function () { return clean(await json.call(this)); };
  let first;
  Object.defineProperty(window, "ytInitialPlayerResponse", { configurable: true, get: () => first, set: v => { first = clean(v); } });
  // What still slips through: skip it.
  setInterval(() => {
    const player = document.querySelector(".html5-video-player.ad-showing, .html5-video-player.ad-interrupting"), film = player?.querySelector("video");
    if (!film) return;
    player.querySelector(".ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button")?.click();
    if (isFinite(film.duration) && film.duration > 0 && film.currentTime < film.duration - .2) film.currentTime = film.duration;
  }, 300);
  const hide = () => {
    const s = document.createElement("style");
    s.textContent = "ytd-ad-slot-renderer,ytd-in-feed-ad-layout-renderer,ytd-promoted-sparkles-web-renderer,ytd-display-ad-renderer,ytd-companion-slot-renderer,ytd-player-legacy-desktop-watch-ads-renderer,ytd-banner-promo-renderer,#masthead-ad,#player-ads,.ytp-ad-overlay-container,ytd-rich-item-renderer:has(> #content > ytd-ad-slot-renderer){display:none!important}";
    (document.head || document.documentElement).append(s);
  };
  document.documentElement ? hide() : addEventListener("DOMContentLoaded", hide);
})();
