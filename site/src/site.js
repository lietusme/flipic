// 首页翻页演示（← → 和按钮）、手机访客提示
(() => {
  const root = document.documentElement;
  const phone = /iPhone|Android|Mobile/i.test(navigator.userAgent) && !/iPad|Macintosh/i.test(navigator.userAgent);
  if (phone) root.classList.add('is-phone');
  const copy = document.querySelector('.copy');
  if (copy) copy.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(copy.dataset.url);
      copy.textContent = copy.dataset.done;
    } catch {
      copy.textContent = copy.dataset.url;
    }
  });

  // 首页演示区标签切换：38 秒宣传片 / 交互式方向键试翻
  const stageTabs = document.querySelectorAll('.stage-tab');
  const stagePanels = document.querySelectorAll('.stage-panel');
  const reelVideo = document.querySelector('.reel-video');
  let activeStage = stageTabs.length ? 'reel' : 'deck';
  const setStage = name => {
    activeStage = name;
    stageTabs.forEach(b => {
      const on = b.dataset.stage === name;
      b.classList.toggle('on', on);
      b.setAttribute('aria-selected', on ? 'true' : 'false');
    });
    stagePanels.forEach(p => { p.hidden = p.dataset.panel !== name; });
    if (reelVideo) {
      if (name === 'reel') { reelVideo.play().catch(() => {}); }
      else { reelVideo.pause(); }
    }
  };
  stageTabs.forEach(b => b.addEventListener('click', () => {
    setStage(b.dataset.stage);
    if (typeof window.gtag === 'function') window.gtag('event', 'stage_tab_switch', { tab: b.dataset.stage });
  }));
  if (reelVideo) {
    let trackedUnmute = false;
    reelVideo.addEventListener('volumechange', () => {
      if (!trackedUnmute && !reelVideo.muted && typeof window.gtag === 'function') {
        trackedUnmute = true;
        window.gtag('event', 'promo_video_unmute');
      }
    });
  }

  const frame = document.getElementById('frame');
  if (!frame) return;
  const total = Number(frame.dataset.total), base = frame.dataset.base, altText = frame.dataset.alt;
  const count = document.getElementById('count');
  const imgs = [frame.querySelector('img')];
  const deck = frame.closest('.paging-demo');
  const inArticle = !!frame.closest('article, .article');
  let i = 0, requested = 0, played = false;
  const get = n => {
    if (!imgs[n]) {
      const im = new Image(1440, 900);
      im.src = `${base}browse-${String(n + 1).padStart(2, '0')}.webp`;
      im.alt = altText.replace('{n}', n + 1);
      im.decoding = 'async';
      im.setAttribute('aria-hidden', 'true');
      frame.appendChild(im);
      imgs[n] = im;
    }
    return imgs[n];
  };
  const go = (step, method) => {
    const next = (requested + step + total) % total;
    requested = next;
    const im = get(next);
    const show = () => {
      if (next !== requested || next === i) return;
      imgs[i].classList.remove('on');
      imgs[i].setAttribute('aria-hidden', 'true');
      im.classList.add('on');
      im.removeAttribute('aria-hidden');
      i = next;
      count.textContent = `${i + 1} / ${total}`;
      get((i + step + total) % total);
      if (!played && typeof window.gtag === 'function') {
        played = true;
        window.gtag('event', 'demo_flip', { method });
      }
    };
    const failed = () => {
      if (next === requested) requested = i;
      im.remove();
      imgs[next] = null;
    };
    if (im.complete) {
      if (im.naturalWidth) show();
      else failed();
    } else {
      im.addEventListener('load', show, { once: true });
      im.addEventListener('error', failed, { once: true });
    }
  };
  const flash = step => {
    const b = document.querySelector(`.keys button[data-step="${step}"]`);
    b.classList.add('hit');
    setTimeout(() => b.classList.remove('hit'), 140);
  };
  document.addEventListener('keydown', e => {
    if (stageTabs.length && activeStage !== 'deck') return;
    if (e.metaKey || e.ctrlKey || e.altKey || e.target.closest('input, textarea, video, select, [contenteditable]')) return;
    if (inArticle && !deck.contains(e.target)) {
      const rect = frame.getBoundingClientRect();
      if (e.target !== document.body || rect.top < 0 || rect.bottom > innerHeight) return;
    }
    if (e.key === 'ArrowRight') { e.preventDefault(); flash(1); go(1, 'keyboard'); }
    if (e.key === 'ArrowLeft') { e.preventDefault(); flash(-1); go(-1, 'keyboard'); }
  });
  document.querySelectorAll('.keys button').forEach(b => b.addEventListener('click', () => go(Number(b.dataset.step), 'button')));
  if (!inArticle) window.addEventListener('load', () => { get(1); get(total - 1); });
})();

// 记住语言选择：点页头的语言切换链接时写一年 cookie，首页就不再按浏览器语言自动跳
(() => {
  const VALID = new Set(['zh', 'en', 'ja', 'zh-hant', 'ko', 'de', 'fr', 'es']);
  document.addEventListener('click', e => {
    const link = e.target.closest('a.lang');
    if (link) {
      const code = (link.dataset.langCode || '').toLowerCase();
      if (VALID.has(code)) {
        document.cookie = `flipic_lang=${code}; path=/; max-age=31536000; SameSite=Lax; Secure`;
      }
      return;
    }
    // 点菜单外部自动收起语言下拉
    document.querySelectorAll('details.lang-menu[open]').forEach(d => {
      if (!d.contains(e.target)) d.open = false;
    });
  });
  document.addEventListener('keydown', e => {
    if (e.key === 'Escape') document.querySelectorAll('details.lang-menu[open]').forEach(d => { d.open = false; });
  });
})();

// GA4 埋点：下载、购买、GitHub、找回激活码、切换语言、手机复制网址、首页翻页演示。gtag 没加载（被拦截、国内网络）时什么都不做
(() => {
  const send = (name, params = {}) => { if (typeof window.gtag === 'function') window.gtag('event', name, params); };
  const where = el => (el.closest('[id]') || {}).id || (el.closest('header, footer, section, main') || {}).tagName?.toLowerCase() || 'page';
  document.addEventListener('click', e => {
    const a = e.target.closest('a');
    if (a) {
      const href = a.getAttribute('href') || '';
      if (/\/download\/Flipic\.dmg$|\/releases\/(latest\/)?download\//.test(href)) send('download_click', { link_location: where(a), link_url: href });
      else if (href.startsWith('https://buy.stripe.com')) send('begin_checkout', { currency: a.dataset.currency, value: Number(a.dataset.value), link_location: where(a), items: [{ item_id: 'flipic_pro', item_name: 'Flipic Pro' }] });
      else if (href.startsWith('https://apps.apple.com/')) send('app_store_click', { link_location: where(a), link_url: href });
      else if (href.startsWith('https://github.com/xmasdong/flipic')) send('github_click', { link_location: where(a), link_url: href });
      else if (href.includes('pay.flipic.app/recover')) send('recover_key_click', { link_location: where(a) });
      else if (a.classList.contains('lang')) send('language_switch', { to: a.getAttribute('hreflang') });
    }
    if (e.target.closest('.copy')) send('phone_copy_url');
  });
})();

// Windows 版候补名单：提交到 /api/waitlist（只存邮箱、语言、国家、日期）。没有 JS 时表单一直是隐藏的
(() => {
  const form = document.querySelector('.wl-form');
  if (!form) return;
  form.hidden = false;
  const status = document.querySelector('.waitlist .wl-status');
  const button = form.querySelector('button');
  const msg = JSON.parse(form.dataset.msg);
  const say = (text, bad) => { status.textContent = text; status.classList.toggle('bad', !!bad); };
  form.addEventListener('submit', async e => {
    e.preventDefault();
    const email = form.elements.email.value.trim();
    if (!email || !form.elements.email.checkValidity()) { say(msg.invalid, true); return; }
    button.disabled = true;
    say(msg.sending);
    try {
      const res = await fetch('/api/waitlist', {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, credentials: 'omit',
        body: JSON.stringify({ email, lang: form.dataset.lang, website: form.elements.website.value }),
      });
      const data = await res.json().catch(() => ({}));
      if (res.ok && data.ok) {
        say(msg.ok);
        form.elements.email.value = '';
        if (typeof window.gtag === 'function') window.gtag('event', 'waitlist_windows', { site_lang: form.dataset.lang });
        return;
      }
      say(res.status === 429 ? msg.busy : res.status === 400 ? msg.invalid : msg.error, true);
    } catch {
      say(msg.error, true);
    }
    button.disabled = false;
  });
})();
