// 统一到 https://flipic.app：http 和 www 都 301，其余交给静态资源。
const BOT_RE = /bot|crawler|spider|slurp/i;
const HOME_VARY = "Accept-Language, Cookie";

// 合并 Vary，别把静态资源本来带的 Vary 覆盖掉
function addVary(headers, values) {
  const current = (headers.get("Vary") || "")
    .split(",")
    .map(value => value.trim())
    .filter(Boolean);
  for (const value of values) {
    if (!current.some(item => item.toLowerCase() === value.toLowerCase())) current.push(value);
  }
  headers.set("Vary", current.join(", "));
}

const SECURITY_HEADERS = {
  "Strict-Transport-Security": "max-age=31536000; includeSubDomains; preload",
  "X-Frame-Options": "SAMEORIGIN",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "strict-origin-when-cross-origin",
  "Permissions-Policy": "interest-cohort=()",
  "Content-Security-Policy-Report-Only":
    "default-src 'self'; img-src 'self' data: https:; script-src 'self' 'unsafe-inline' https://www.googletagmanager.com; style-src 'self' 'unsafe-inline'; connect-src 'self' https://www.google-analytics.com https://region1.google-analytics.com https://pay.flipic.app; frame-ancestors 'self'",
};

function withSeoHeaders(response, pathname) {
  const headers = new Headers(response.headers);
  for (const [k, v] of Object.entries(SECURITY_HEADERS)) {
    if (!headers.has(k)) headers.set(k, v);
  }
  if (pathname && pathname.endsWith(".md") && response.status === 200) {
    headers.set("Content-Type", "text/markdown; charset=utf-8");
    headers.set("X-Robots-Tag", "noindex");
    let canonicalPath = pathname.slice(0, -3);
    if (canonicalPath === "/index") canonicalPath = "/";
    else if (canonicalPath.endsWith("/index")) canonicalPath = canonicalPath.slice(0, -5);
    else if (!canonicalPath.endsWith("/")) canonicalPath += "/";
    headers.set("Link", `<https://flipic.app${canonicalPath}>; rel="canonical"`);
  }
  return new Response(response.body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}

const LOCALE_HOMES = {
  zh: "/",
  en: "/en/",
  ja: "/ja/",
  "zh-hant": "/zh-hant/",
  ko: "/ko/",
  de: "/de/",
  fr: "/fr/",
  es: "/es/",
};
const VALID_WAITLIST_LANGS = new Set(Object.keys(LOCALE_HOMES));

function redirectLocale(url, targetPath) {
  return new Response(null, {
    status: 302,
    headers: {
      Location: `${targetPath}${url.search}`,
      Vary: HOME_VARY,
      "Cache-Control": "private, no-store",
    },
  });
}

function matchAcceptLocale(tags) {
  for (const { tag } of tags) {
    if (tag === "zh-tw" || tag === "zh-hk" || tag === "zh-mo" || tag.startsWith("zh-hant")) return "zh-hant";
    if (tag === "zh" || tag === "zh-cn" || tag === "zh-sg" || tag.startsWith("zh-hans")) return "zh";
    const base = tag.split("-")[0];
    if (base === "ja") return "ja";
    if (base === "ko") return "ko";
    if (base === "de") return "de";
    if (base === "fr") return "fr";
    if (base === "es") return "es";
    if (base === "en") return "en";
  }
  return tags.length ? "en" : "zh";
}

// 容忍空格、大小写、缺 q、q=0 和无效项；按 q 从高到低排
function parseAcceptLanguage(header) {
  if (!header) return [];
  return header
    .split(",")
    .map(part => {
      const [rawTag, ...params] = part.split(";");
      const tag = rawTag.trim().toLowerCase().replace(/_/g, "-");
      if (!tag || tag === "*") return null;
      let q = 1;
      for (const param of params) {
        const eq = param.indexOf("=");
        if (eq === -1) continue;
        if (param.slice(0, eq).trim().toLowerCase() !== "q") continue;
        const parsed = Number.parseFloat(param.slice(eq + 1).trim());
        if (Number.isFinite(parsed)) q = parsed;
      }
      return q > 0 ? { tag, q } : null;
    })
    .filter(Boolean)
    .sort((a, b) => b.q - a.q);
}

function cookieValue(header, name) {
  if (!header) return "";
  for (const part of header.split(";")) {
    const eq = part.indexOf("=");
    if (eq === -1) continue;
    if (part.slice(0, eq).trim() !== name) continue;
    const value = part.slice(eq + 1).trim();
    try {
      return decodeURIComponent(value);
    } catch {
      return value;
    }
  }
  return "";
}

// 首页 200 也要带 Vary，复制响应以免丢掉 ASSETS 原有的头
function withHomeVary(response) {
  const headers = new Headers(response.headers);
  addVary(headers, ["Accept-Language", "Cookie"]);
  return new Response(response.body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}

// 下载和检查更新只累加次数（按北京时间的日期、国家、来源），不存 IP，没有任何标识。
// App 检查更新时的 User-Agent 是 "Flipic/版本号"，据此按版本分开数
function clientOf(userAgent) {
  const app = /^Flipic\/([0-9][0-9.]{0,11})/.exec(userAgent);
  if (app) return `app ${app[1]}`;
  if (!userAgent || BOT_RE.test(userAgent)) return "bot";
  return /^Mozilla\//.test(userAgent) ? "browser" : "other";
}

async function countHit(env, kind, request) {
  if (!env.STATS) return;
  const day = new Date(Date.now() + 8 * 3600 * 1000).toISOString().slice(0, 10);
  const country = String(request.cf?.country || "").slice(0, 2);
  await env.STATS.prepare(
    "INSERT INTO hits (day, kind, country, client, n) VALUES (?, ?, ?, ?, 1) " +
    "ON CONFLICT (day, kind, country, client) DO UPDATE SET n = n + 1",
  ).bind(day, kind, country, clientOf(request.headers.get("user-agent") || "")).run();
}

// App 每天自动检查更新一次，请求带 a（安装时长区间）和 p（是否已激活 Pro）。
// 只认白名单里的值、只数 App 的自动检查（手动检查带 m=1）；其余一概不记，也不存原始查询串
const AGE_BUCKETS = new Set(["0-6", "7-29", "30+"]);

async function countActive(env, request, url) {
  if (!env.STATS) return;
  const params = url.searchParams;
  if (params.has("m")) return;
  const age = params.get("a");
  const pro = params.get("p");
  if (!AGE_BUCKETS.has(age) || (pro !== "0" && pro !== "1")) return;
  const client = clientOf(request.headers.get("user-agent") || "");
  if (!client.startsWith("app ")) return;
  const day = new Date(Date.now() + 8 * 3600 * 1000).toISOString().slice(0, 10);
  const country = String(request.cf?.country || "").slice(0, 2);
  await env.STATS.prepare(
    "INSERT INTO active (day, age, pro, client, country, n) VALUES (?, ?, ?, ?, ?, 1) " +
    "ON CONFLICT (day, age, pro, client, country) DO UPDATE SET n = n + 1",
  ).bind(day, age, Number(pro), client, country).run();
  // d：Flipic 是不是 JPEG 的默认打开方式（1 / 0）。老版本 App 不带 d，不记。单独一张表，只有次数；
  // 表还没建时这里报错被吞掉，不影响上面 active 的累加
  const def = params.get("d");
  if (def !== "0" && def !== "1") return;
  await env.STATS.prepare(
    "INSERT INTO active_def (day, def, age, client, n) VALUES (?, ?, ?, ?, 1) " +
    "ON CONFLICT (day, def, age, client) DO UPDATE SET n = n + 1",
  ).bind(day, Number(def), age, client).run().catch(() => {});
}

// 一次下载只数一次：浏览器续传、分段下载会发好几个 Range 请求，只认不带 Range 或从 0 开始的那个
function isDownloadStart(request, response) {
  if (request.method !== "GET") return false;
  const range = request.headers.get("range");
  if (range && !/^bytes=0-/.test(range.trim())) return false;
  return response.status === 200 || response.status === 206;
}

// Windows 版候补名单：只存邮箱、页面语言、国家（粗粒度）、日期；不存 IP、UA、来源页。
// 防刷靠同源检查、蜜罐、2 KB 体积上限和每天新增上限，不记录访客任何标识
const WAITLIST_MAX_BODY = 2048;
const WAITLIST_DAILY_CAP = 500;
const WAITLIST_ORIGINS = new Set(["https://flipic.app", "https://www.flipic.app"]);
const EMAIL_RE = /^[a-z0-9](?:[a-z0-9._%+-]{0,62}[a-z0-9])?@(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,24}$/;

function jsonReply(status, body, extra = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", ...extra },
  });
}

function sameSite(request) {
  const origin = request.headers.get("origin");
  if (origin) return WAITLIST_ORIGINS.has(origin);
  const referer = request.headers.get("referer");
  if (!referer) return false;
  try {
    return WAITLIST_ORIGINS.has(new URL(referer).origin);
  } catch {
    return false;
  }
}

export function normalizeEmail(value) {
  if (typeof value !== "string") return null;
  const email = value.trim().toLowerCase();
  if (!email || email.length > 254 || /[\u0000-\u001f\u007f]/.test(email)) return null;
  if (email.includes("..") || !EMAIL_RE.test(email)) return null;
  return email;
}

async function handleWaitlist(request, env) {
  if (request.method !== "POST") return jsonReply(405, { ok: false, error: "invalid" }, { Allow: "POST" });
  if (!env.STATS) return jsonReply(503, { ok: false, error: "server" });
  if (!sameSite(request)) return jsonReply(403, { ok: false, error: "invalid" });
  if (!/^application\/json\b/i.test(request.headers.get("content-type") || "")) return jsonReply(415, { ok: false, error: "invalid" });
  const declared = Number(request.headers.get("content-length"));
  if (Number.isFinite(declared) && declared > WAITLIST_MAX_BODY) return jsonReply(413, { ok: false, error: "invalid" });
  let text;
  try {
    text = await request.text();
  } catch {
    return jsonReply(400, { ok: false, error: "invalid" });
  }
  if (text.length > WAITLIST_MAX_BODY) return jsonReply(413, { ok: false, error: "invalid" });
  let data;
  try {
    data = JSON.parse(text);
  } catch {
    return jsonReply(400, { ok: false, error: "invalid" });
  }
  if (!data || typeof data !== "object" || Array.isArray(data)) return jsonReply(400, { ok: false, error: "invalid" });
  // 蜜罐：真人看不到这个字段；填了的当成功处理，不存，不让脚本知道被拦了
  if (data.website !== undefined && data.website !== "") return jsonReply(200, { ok: true });
  const email = normalizeEmail(data.email);
  if (!email || !VALID_WAITLIST_LANGS.has(data.lang)) return jsonReply(400, { ok: false, error: "invalid" });
  const country = /^[A-Za-z]{2}$/.test(request.cf?.country || "") ? request.cf.country.toUpperCase() : null;
  const now = new Date();
  try {
    const today = await env.STATS.prepare("SELECT COUNT(*) AS n FROM waitlist_windows WHERE created_at >= ?")
      .bind(now.toISOString().slice(0, 10)).first();
    if ((today?.n ?? 0) >= WAITLIST_DAILY_CAP) return jsonReply(429, { ok: false, error: "busy" }, { "Retry-After": "86400" });
    await env.STATS.prepare("INSERT OR IGNORE INTO waitlist_windows (email, lang, country, created_at) VALUES (?, ?, ?, ?)")
      .bind(email, data.lang, country, now.toISOString()).run();
  } catch {
    return jsonReply(500, { ok: false, error: "server" });
  }
  return jsonReply(200, { ok: true });
}


// MARK: - 渠道（分销）
// flipic.app/d/<code> 是渠道专属下载地址：先问 pay.flipic.app（service binding PAY）这个渠道是否启用、叫什么、优惠码和折扣，
// 再记一次点击（waitUntil，不拖慢页面），种 30 天的 flipic_ref cookie，回「首页 + 顶部推荐条」；点下载走 /d/<code>/dmg 记一次下载再 302 到 dmg。
// 渠道不存在或已停用：当普通访问，302 回首页，不种 cookie。带 flipic_ref cookie 的访客在任何页面上，购买按钮都会带上
// prefilled_promo_code 和 client_reference_id=ch_<code>，pay worker 按订单归属渠道。
// 不存 IP、不存 UA：pay 那边只累加（渠道、天、国家、设备类别）的次数。
const CHANNEL_CODE_RE = /^[a-z0-9]{3,24}$/;
const REF_COOKIE = "flipic_ref";
const REF_MAX_AGE = 30 * 86400;
const PRO_BUY_URL = "https://buy.stripe.com/9B66oI6Rg3uocmU2BAcbC02"; // 和 build.py 的 PRO_BUY_URL 保持一致
const PAY_ORIGIN = "https://pay.flipic.app";
const LOOKUP_TTL = 60; // 渠道停用后，最多这么多秒下载页才恢复成普通页（env.CHANNEL_LOOKUP_TTL 只给本地测试缩短用）

function deviceClass(ua) {
  if (/iPhone|iPad|iPod/.test(ua)) return "ios";
  if (/Android/.test(ua)) return "android";
  if (/Windows/.test(ua)) return "windows";
  if (/Macintosh|Mac OS X/.test(ua)) return "mac";
  return "other";
}

async function channelInfo(env, ctx, code) {
  if (!CHANNEL_CODE_RE.test(code) || !env.PAY || !env.CHANNEL_TRACK_KEY) return null;
  const cache = typeof caches !== "undefined" ? caches.default : null;
  const key = new Request(`https://flipic.app/__channel/${code}`);
  if (cache) {
    const hit = await cache.match(key).catch(() => null);
    if (hit) { const j = await hit.json().catch(() => null); return j && j.ok ? j : null; }
  }
  let info = null;
  try {
    const r = await env.PAY.fetch(`${PAY_ORIGIN}/ch/lookup?code=${code}`, { headers: { "x-track-key": env.CHANNEL_TRACK_KEY } });
    if (r.status === 200) info = await r.json();
    else if (r.status !== 404) return null; // 出错不缓存，也当作普通访问
  } catch {
    return null;
  }
  if (cache) ctx.waitUntil(cache.put(key, new Response(JSON.stringify(info || { ok: false }), { headers: { "Cache-Control": `max-age=${Number(env.CHANNEL_LOOKUP_TTL) > 0 ? Number(env.CHANNEL_LOOKUP_TTL) : LOOKUP_TTL}` } })).catch(() => {}));
  return info && info.ok ? info : null;
}

function trackChannel(env, ctx, request, code, kind) {
  if (!env.PAY || !env.CHANNEL_TRACK_KEY || request.method !== "GET") return;
  const ua = request.headers.get("user-agent") || "";
  if (!ua || BOT_RE.test(ua)) return;
  const country = /^[A-Za-z]{2}$/.test(request.cf?.country || "") ? request.cf.country.toUpperCase() : "";
  ctx.waitUntil(env.PAY.fetch(`${PAY_ORIGIN}/ch/track`, {
    method: "POST",
    headers: { "x-track-key": env.CHANNEL_TRACK_KEY, "content-type": "application/json" },
    body: JSON.stringify({ code, kind, country, device: deviceClass(ua) }),
  }).then((r) => r.arrayBuffer()).catch(() => {}));
}

const refCookie = (code) => `${REF_COOKIE}=${code}; Domain=.flipic.app; Path=/; Max-Age=${REF_MAX_AGE}; Secure; SameSite=Lax`;

function buyUrl(base, info) {
  const u = new URL(base);
  if (info.promo) u.searchParams.set("prefilled_promo_code", info.promo); // 渠道暂时没有可用的码：只带渠道标记
  u.searchParams.set("client_reference_id", `ch_${info.code}`);
  return u.toString();
}

const escHtml = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);

function bannerHtml(info, zh) {
  const name = escHtml(info.name), pct = Number(info.discount);
  // 当前默认码到期日（北京时间 YYYY-MM-DD，pay worker 给的）；格式不对就不显示
  const until = /^\d{4}-\d{2}-\d{2}$/.test(info.expires || "") ? info.expires : "";
  let text;
  if (!info.promo) text = zh ? `由 <b>${name}</b> 推荐` : `Recommended by <b>${name}</b>`;
  else {
    const code = escHtml(info.promo);
    text = zh
      ? `由 <b>${name}</b> 推荐 · 专属优惠码 <code>${code}</code> 购买 Pro 立减 ${pct}%${until ? ` · 截至 ${until}` : ""}`
      : `Recommended by <b>${name}</b> · Use code <code>${code}</code> for ${pct}% off Pro${until ? ` until ${until}` : ""}`;
  }
  const cta = zh ? "购买 Pro" : "Buy Pro";
  return `<div class="ref-bar" role="note"><style>
.ref-bar{background:var(--bg-2);border-bottom:1px solid var(--rule);color:var(--ink-2);font-size:.875rem;line-height:1.5}
.ref-bar .in{width:min(72rem,100% - 2 * var(--gutter));margin-inline:auto;display:flex;align-items:center;justify-content:center;gap:.5rem 1.1rem;flex-wrap:wrap;padding-block:.55rem}
.ref-bar b{font-weight:600;color:var(--ink)}
.ref-bar code{font:600 .8125rem ui-monospace,SFMono-Regular,Menlo,monospace;letter-spacing:.05em;color:var(--accent-2);background:var(--bg);border:1px solid var(--line);border-radius:5px;padding:.08rem .4rem}
.ref-bar a{color:var(--accent);font-weight:500;white-space:nowrap}
</style><div class="in"><span>${text}</span><a href="${escHtml(buyUrl(PRO_BUY_URL, info))}" data-value="${zh ? 68 : 12.99}" data-currency="${zh ? "CNY" : "USD"}">${cta}</a></div></div>`;
}

function homeForRequest(request) {
  const preference = cookieValue(request.headers.get("cookie"), "flipic_lang").toLowerCase();
  if (preference && LOCALE_HOMES[preference]) return preference;
  const al = request.headers.get("accept-language");
  if (!al || !al.trim()) return "zh";
  if (BOT_RE.test(request.headers.get("user-agent") || "")) return "zh";
  return matchAcceptLocale(parseAcceptLanguage(al));
}

/// /d/<code> 和 /d/<code>/dmg。返回 null 表示这条路径不归渠道管
async function handleChannelRoute(request, env, ctx, url) {
  const m = /^\/d\/([^/]+)(\/dmg)?\/?$/.exec(url.pathname);
  if (!m || (request.method !== "GET" && request.method !== "HEAD")) return null;
  const code = m[1].toLowerCase();
  const dmg = !!m[2];
  const info = await channelInfo(env, ctx, code);
  const noStore = { "Cache-Control": "private, no-store", Vary: HOME_VARY };
  if (dmg) {
    const headers = { Location: "/download/Flipic.dmg", ...noStore };
    if (info) {
      const range = request.headers.get("range");
      if (!range || /^bytes=0-/.test(range.trim())) trackChannel(env, ctx, request, code, "download");
      const h = new Headers(headers);
      h.append("Set-Cookie", refCookie(code));
      return new Response(null, { status: 302, headers: h });
    }
    return new Response(null, { status: 302, headers });
  }
  if (!info) return new Response(null, { status: 302, headers: { Location: "/", ...noStore } });
  trackChannel(env, ctx, request, code, "click");
  const locale = homeForRequest(request);
  const home = LOCALE_HOMES[locale] || "/";
  const assetReq = new Request(new URL(home, url).toString(), { method: "GET", headers: request.headers });
  const res = await env.ASSETS.fetch(assetReq);
  if (res.status !== 200) return new Response(null, { status: 302, headers: { Location: "/", ...noStore } });
  const zh = locale === "zh" || locale === "zh-hant";
  const rewritten = new HTMLRewriter()
    .on("body", { element(el) { el.prepend(bannerHtml(info, zh), { html: true }); } })
    .on('a[href$="/download/Flipic.dmg"]', { element(el) { el.setAttribute("href", `/d/${code}/dmg`); } })
    .on('a[href^="https://buy.stripe.com/"]', { element(el) { el.setAttribute("href", buyUrl(el.getAttribute("href"), info)); } })
    .transform(res);
  const h = new Headers(rewritten.headers);
  for (const [k, v] of Object.entries(noStore)) h.set(k, v);
  h.append("Set-Cookie", refCookie(code));
  return new Response(rewritten.body, { status: 200, headers: h });
}

/// 带 flipic_ref cookie 的访客：页面里的购买按钮加上优惠码和渠道标记。cookie 里的渠道已停用或查不到就原样返回
function withRefLinks(request, env, ctx, response) {
  if (request.method !== "GET" || response.status !== 200) return response;
  if (!/^text\/html/i.test(response.headers.get("content-type") || "")) return response;
  const code = cookieValue(request.headers.get("cookie"), REF_COOKIE).toLowerCase();
  if (!CHANNEL_CODE_RE.test(code) || !env.PAY) return response;
  let pending = null;
  const info = () => (pending ||= channelInfo(env, ctx, code));
  const out = new HTMLRewriter()
    .on('a[href^="https://buy.stripe.com/"]', {
      async element(el) {
        const i = await info();
        if (i) el.setAttribute("href", buyUrl(el.getAttribute("href"), i));
      },
    })
    .transform(response);
  const headers = new Headers(out.headers);
  addVary(headers, ["Cookie"]);
  return new Response(out.body, { status: out.status, statusText: out.statusText, headers });
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const host = (request.headers.get("host") || url.hostname).split(":")[0].toLowerCase();
    const proto = (request.headers.get("x-forwarded-proto") || url.protocol.replace(":", "")).toLowerCase();

    // 先统一域名和协议，这一步和语言无关
    if (proto === "http" || host === "www.flipic.app" || url.hostname === "www.flipic.app") {
      return new Response(null, {
        status: 301,
        headers: { Location: `https://flipic.app${url.pathname}${url.search}` },
      });
    }

    if (url.pathname === "/api/waitlist") return handleWaitlist(request, env);

    if (url.pathname.startsWith("/d/")) {
      const channel = await handleChannelRoute(request, env, ctx, url);
      if (channel) return channel;
    }

    // 只判断中文首页，其他路径一律原样交给静态资源
    if (url.pathname !== "/") {
      const response = await env.ASSETS.fetch(request);
      // 静态资源补斜杠、去 index.html 时给的是 307，改成永久的 301，搜索引擎才会把旧地址并到新地址上
      if (response.status === 307 || response.status === 308) {
        const location = response.headers.get("location");
        if (location) return new Response(null, { status: 301, headers: { Location: location } });
      }
      const kind = url.pathname === "/download/Flipic.dmg" ? "download" : url.pathname === "/version.json" ? "version" : "";
      if (kind === "download" ? isDownloadStart(request, response) : kind && request.method === "GET" && response.status === 200) {
        ctx.waitUntil(countHit(env, kind, request).catch(() => {}));
        if (kind === "version") ctx.waitUntil(countActive(env, request, url).catch(() => {}));
      }
      return withSeoHeaders(withRefLinks(request, env, ctx, response), url.pathname);
    }

    const serveHome = async () => withSeoHeaders(withRefLinks(request, env, ctx, withHomeVary(await env.ASSETS.fetch(request))), "/");
    const preference = cookieValue(request.headers.get("cookie"), "flipic_lang").toLowerCase();
    if (preference === "zh") return serveHome();
    if (preference && LOCALE_HOMES[preference]) return redirectLocale(url, LOCALE_HOMES[preference]);

    const acceptLanguage = request.headers.get("accept-language");
    if (!acceptLanguage || !acceptLanguage.trim()) return serveHome();

    // 爬虫不跳，免得 Google 只看到其他语种
    const userAgent = request.headers.get("user-agent") || "";
    if (BOT_RE.test(userAgent)) return serveHome();

    const languages = parseAcceptLanguage(acceptLanguage);
    const matched = matchAcceptLocale(languages);
    if (matched !== "zh" && LOCALE_HOMES[matched]) return redirectLocale(url, LOCALE_HOMES[matched]);

    return serveHome();
  },
};
