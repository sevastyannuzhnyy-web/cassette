const root = document.documentElement, app = document.getElementById('app'), finger = document.getElementById('finger');
const $ = (s, r = app) => r.querySelector(s), $$ = (s, r = app) => [...r.querySelectorAll(s)];
const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const store = {
  get(k, d) { try { return JSON.parse(localStorage.getItem(`moozig-live2:${k}`)) ?? d; } catch { return d; } },
  set(k, v) { try { localStorage.setItem(`moozig-live2:${k}`, JSON.stringify(v)); } catch {} },
};

// обложка: альбом, исполнитель, песни с секундами
const LIB = {
  btw: ['By the Way', 'Red Hot Chili Peppers', ['By the Way', 217], ['Universally Speaking', 259], ['This Is the Place', 257], ['Dosed', 312], ["Don't Forget Me", 277], ['The Zephyr Song', 232], ["Can't Stop", 269], ['I Could Die for You', 193], ['Midnight', 295], ['Throw Away Your Television', 224], ['Cabron', 218], ['Tear', 317], ['On Mercury', 208], ['Minor Thing', 217], ['Warm Tape', 256], ['Venice Queen', 367]],
  kino: ['Группа крови', 'Кино', ['Группа крови', 287], ['Закрой за мной дверь, я ухожу', 257], ['Война', 245], ['Спокойная ночь', 367], ['Мама, мы все тяжело больны', 246], ['Бошетунмай', 248], ['В наших глазах', 216], ['Попробуй спеть вместе со мной', 279], ['Прохожий', 220], ['Легенда', 251]],
  duality: ['Vol. 3 The Subliminal Verses', 'Slipknot', ['Duality', 253], ['Vermilion', 317]],
  dirt: ['Dirt', 'Alice In Chains', ['Would?', 208], ['Down In a Hole', 338], ['Rooster', 375], ['Them Bones', 150]],
  jar: ['Jar of Flies', 'Alice In Chains', ['Nutshell', 259], ['No Excuses', 255]],
  mega: ['Greatest Hits: Back to the Start', 'Megadeth', ['Trust', 311], ['Angry Again', 227]],
  mezz: ['Mezzanine', 'Massive Attack', ['Angel', 379], ['Teardrop', 330]],
  gorillaz: ['Gorillaz', 'Gorillaz', ['Clint Eastwood', 343], ['19-2000', 207]],
  rock: ['The Main Ingredient', 'Pete Rock & C.L. Smooth', ['Take You There', 285], ['I Got a Love', 299]],
  isaak: ['Best Of Chris Isaak', 'Chris Isaak', ['Wicked Game', 287], ['Blue Hotel', 191]],
  moon: ['Enta Da Stage', 'Black Moon', ['Who Got Da Props', 270], ['I Got Cha Opin', 247]],
  souls: ["93 'til Infinity", 'Souls Of Mischief', ["93 'Til Infinity", 287], ["That's When Ya Lost", 215]],
  foo: ['The Colour and the Shape', 'Foo Fighters', ['Everlong', 251], ['My Hero', 260], ['Monkey Wrench', 231]],
  fifty: ['The Massacre', '50 Cent', ['God Gave Me Style', 182], ['Just a Lil Bit', 237]],
  america: ['America', 'America', ['A Horse With No Name', 252], ['Sandman', 245]],
  aria: ['2000 и одна ночь', 'Ария', ['Потерянный рай', 357], ['Осколок льда', 325]],
  oasis: ['Time Flies… 1994-2009', 'Oasis', ['Wonderwall', 260], ['Supersonic', 284]],
  rua: ['Cantigas de Roda', 'Бразильская народная', ['Se Essa Rua Fosse Minha', 96]],
  vecher: ['Казачьи песни', 'Народная', ['Ой, то не вечер', 100]],
};
// id песни = обложка + номер: [название, исполнитель, альбом, обложка, секунды]
const T = {};
for (const [k, [album, artist, ...rows]] of Object.entries(LIB)) rows.forEach(([t, d], i) => { T[k + i] = [t, artist, album, k, d]; });
const ids = k => LIB[k].slice(2).map((_, i) => k + i);

const URI = Object.fromEntries(Object.keys(ART).map(k => [k, uri(k)]));
const cov = id => `<img src="${URI[T[id]?.[3] || id]}" alt="" draggable="false">`;
const mosaic = list => `<div class="mosaic">${list.map(cov).join('')}</div>`;
const mmss = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;
const bars = '<span class="bars"><i></i><i></i><i></i></span>';
const rows2 = (id, extra = '') => `<span class="grow"><b class="one">${esc(T[id][0])}</b><small class="one">${esc(T[id][1])}${extra}</small></span>`;

// Комната из обложки: те же числа, что в WaveRoomPalette.
function room(id, sheet) {
  const [r, g, b] = AVG[T[id][3]].map(v => v / 255), max = Math.max(r, g, b), d = max - Math.min(r, g, b);
  const h = d ? 60 * (max === r ? ((g - b) / d + 6) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4) : 0;
  const s = Math.min(.85, max ? d / max * 1.05 : 0);
  const hsb = (S, B) => `rgb(${[5, 3, 1].map(n => { const k = (n + h / 60) % 6; return Math.round(255 * (B - B * S * Math.max(0, Math.min(k, 4 - k, 1)))); })})`;
  return `linear-gradient(${sheet ? hsb(s * .6, .2) : hsb(s, .15)}, ${hsb(s, .075)})`;
}

let Q = '', V = '', timers = [], run = 0;
const later = (ms, fn) => timers.push(setTimeout(fn, ms));
const halt = () => { timers.forEach(clearTimeout); timers = []; clearTimeout(L.nap); stopDemo(); };

/* На телефоне обёртка даёт кадру высоту из live.json, а низ уходит под док: кадр ужимается до видимой части сцены. */
function size() {
  let h = innerHeight, embed = false;
  try {
    const f = window.frameElement;
    if (f && parent.innerWidth <= 720) {
      embed = true;
      h = Math.max(parent.document.getElementById('stage').clientHeight, 440);
      f.style.height = f.parentElement.style.height = `${h}px`;
    }
  } catch {}
  root.style.setProperty('--h', `${h}px`);
  root.classList.toggle('short', h < 620);
  root.classList.toggle('round', !embed && !!window.frameElement);
  if (window.frameElement) window.frameElement.style.background = 'transparent';
  const s = `${innerWidth}x${h}`;
  if (size.was && size.was !== s && app.firstChild) SCENE[Q].resize?.();
  size.was = s;
}
addEventListener('resize', size);

/* Кадр телефона */
const clock = () => new Date().toLocaleTimeString('ru', { hour: '2-digit', minute: '2-digit' });
const status = () => `<div class="island"></div><div class="status"><b>${clock()}</b><span>${ic('signal', 17)}${ic('wifi', 18)}${ic('battery', 26)}</span></div>`;
const phone = (html, cls = '', style = '') => `<section class="phone ${cls}" style="${style}">${html}${status()}<div class="toast off" role="status"></div></section>`;

let toastT = 0;
const AT = { 'DIZ-01': 'bottom', 'DIZ-06': 'low', 'FUN-09': 'bottom' };
function toast(msg, cover) {
  clearTimeout(toastT);
  const el = $('.toast');
  if (!el) return;
  if (!msg) return el.classList.add('off');
  el.className = `toast ${AT[Q] || 'top'}`;
  el.innerHTML = `${cover ? cov(cover) : ''}<div class="grow"><b>${esc(msg)}</b></div>`;
  toastT = setTimeout(() => el.classList.add('off'), 2200);
}
const outside = () => toast('В макете не открывается');

/* Звук: один «плеер» на макет */
const A = { t: 'foo0', prev: '', pos: 0, playing: false, wave: false, queue: [], src: '', liked: new Set(store.get('liked', [])), rep: false, shuf: false };
const set = o => Object.assign(A, { prev: '', playing: false, wave: false, queue: [], src: '' }, o);
function play(id, pos = 0) { toast(); A.queue = A.queue.filter(x => x !== id); A.prev = A.t !== id ? A.t : ''; A.t = id; A.pos = pos; A.playing = true; paint(); }
function next() {
  const id = A.queue.shift();
  if (!id) { A.pos = 0; A.playing = false; return paint(); }
  if (A.queue.length < 3) A.queue.push(...['foo0', 'mezz0', 'isaak0', 'gorillaz0', 'rock0'].filter(x => x !== id && !A.queue.includes(x)).slice(0, 2));
  play(id);
}
setInterval(() => {
  if (!A.playing) return;
  A.pos += .25;
  if (A.pos >= T[A.t][4]) A.rep ? play(A.t) : next(); else patch();
}, 250);

const range = (cls, label, val, max = 100) => `<input type="range" class="${cls}" aria-label="${label}" min="0" max="${max}" value="${val}" style="--p:${val / max * 100}%">`;
const pp = z => `<button class="pp" data-act="toggle" data-z="${z}"></button>`;
const skipBtn = z => `<button data-act="next" aria-label="Дальше">${ic('fwd', z)}</button>`;
const prevBtn = z => `<button data-act="prev" aria-label="Назад" style="transform:scaleX(-1)">${ic('fwd', z)}</button>`;
function playerHTML() {
  const [title, artist, album, , len] = T[A.t];
  return `<button class="grab" data-act="out" aria-label="Закрыть плеер"><i></i></button>
    <div class="cov"><div ${A.prev ? `style='background-image:url("${URI[T[A.prev][3]]}")'` : ''}>${cov(A.t)}</div></div>
    <div class="info"><h1>${esc(title)}</h1><p class="one">${esc(artist)}</p><small class="one">${esc(album)}</small></div>
    <div class="prog">${range('seek', 'Перемотка', A.pos, len)}<div class="times"><span class="at"></span><span>${mmss(len)}</span></div></div>
    <div class="transport">${A.wave ? `<button data-act="next" aria-label="Не нравится">${ic('no')}</button>` : '<span></span>'}${prevBtn(28)}${pp(27)}${skipBtn(28)}<button class="like" data-act="like" aria-label="Любимое">${ic('heart')}</button></div>
    <div class="vol">${ic('spk', 16)}${range('volume', 'Громкость', store.get('vol', 60))}${ic('spk3', 18)}</div>
    ${Q === 'DIZ-06' ? `<button class="go plate" data-act="course">${ic('dial')}<span class="grow"><b>Курс волны</b><small class="one lab">${esc(C.label)}</small></span></button>` : `
    <div class="tools"><button data-act="lyrics" aria-label="Текст песни">${ic('quote', 23)}</button><button data-act="out" aria-label="AirPlay">${ic('airplay', 23)}</button><button data-act="queue" aria-label="Дальше">${ic('list', 23)}</button><button data-act="out" aria-label="Ещё">${ic('dots', 23)}</button></div>`}`;
}
const miniHTML = () => `<button class="open" data-act="out" aria-label="Открыть плеер">${cov(A.t)}${rows2(A.t)}</button>${pp(22)}${skipBtn(23)}`;
// Полная перерисовка только при смене песни, иначе перемотка рвётся под пальцем.
function paint() {
  for (const [sel, html] of [['.player', playerHTML], ['.mini', miniHTML]]) for (const el of $$(sel)) if (el.dataset.k !== A.t) {
    el.dataset.k = A.t; el.innerHTML = html();
    if (sel === '.player') { el.style.background = room(A.t); title(el); }
  }
  SCENE[Q]?.paint?.();
  patch();
}
// Название до двух строк, как в приложении: кегль ниже, пока не влезет в 80.
function title(el) { const h = $('h1', el); h.style.fontSize = ''; for (const s of [32, 28, 24]) { if (h.offsetHeight <= 80 && (!root.classList.contains('short') || h.offsetHeight < 40)) break; h.style.fontSize = `${s}px`; } }
function patch() {
  $$('.pp').forEach(b => { const s = A.playing ? 'pause' : 'play'; if (b.dataset.s !== s) { b.dataset.s = s; b.innerHTML = ic(s, +b.dataset.z); b.setAttribute('aria-label', A.playing ? 'Пауза' : 'Слушать'); } });
  $$('.seek').forEach(r => { r.value = A.pos; r.style.setProperty('--p', `${A.pos / r.max * 100}%`); });
  $$('.pline').forEach(e => e.style.setProperty('--p', `${A.pos / T[A.t][4] * 100}%`));
  $$('.at').forEach(e => { e.textContent = mmss(A.pos); });
  $$('.like').forEach(b => { b.classList.toggle('on', A.liked.has(A.t)); b.setAttribute('aria-pressed', A.liked.has(A.t)); });
  SCENE[Q]?.tick?.();
}

/* Листы */
const sheetHead = t => `<header><span></span><h2 class="one">${esc(t)}</h2><button class="round44 glass" data-act="shut" aria-label="Закрыть">${ic('x', 18)}</button></header>`;
const queueSheet = '<div class="dim off" data-act="shut"></div><div class="sheet half off" id="queue" role="dialog" aria-label="Дальше"></div>';
function drawQueue() {
  const el = $('#queue');
  el.style.background = room(A.t, true);
  el.innerHTML = `${sheetHead('Дальше')}<div class="body qbody"><div class="modes"><button data-act="shuf" aria-pressed="${A.shuf}">${ic('shuffle', 18)}Перемешать</button><button data-act="rep" aria-pressed="${A.rep}">${ic('repeat', 18)}Повтор</button></div>
    ${A.queue.map(id => `<button class="row" data-act="jump" data-id="${id}">${cov(id)}${rows2(id)}</button>`).join('') || '<p class="empty">Дальше пусто</p>'}</div>`;
}
const sheet = (id, open) => { $(`#${id}`)?.classList.toggle('off', !open); $('.dim')?.classList.toggle('off', !open || !['queue', 'share'].includes(id)); };

/* Показ сам жмёт кнопки. Любое живое касание его останавливает. */
const STOP = Symbol();
function stopDemo() { run++; finger.className = ''; $$('.press').forEach(e => e.classList.remove('press')); M?.drop(); }
const ease = k => k < .5 ? 4 * k * k * k : 1 - (-2 * k + 2) ** 3 / 2;
async function demo(fn) {
  const id = ++run;
  const wait = ms => new Promise((ok, no) => setTimeout(() => id === run ? ok() : no(STOP), ms));
  const at = (x, y) => { finger.style.left = `${x}px`; finger.style.top = `${y}px`; };
  const tap = async sel => {
    const el = $(sel), r = el.getBoundingClientRect();
    at(r.left + r.width / 2, r.top + r.height / 2);
    finger.className = 'in'; await wait(500);
    finger.className = 'in dn'; el.classList.add('press'); await wait(180);
    el.classList.remove('press'); finger.className = ''; el.click();
  };
  const tween = (ms, step) => new Promise((ok, no) => {
    const t0 = performance.now(), f = t => { if (id !== run) return no(STOP); const k = Math.max(0, Math.min(1, (t - t0) / ms)); step(ease(k)); k < 1 ? requestAnimationFrame(f) : ok(); };
    requestAnimationFrame(f);
  });
  try { await fn({ wait, tap, tween, at }); } catch (e) { if (e !== STOP) throw e; }
}
for (const t of ['pointerdown', 'keydown', 'wheel']) addEventListener(t, e => { if (e.isTrusted) stopDemo(); }, { capture: true, passive: true });

/* DIZ-01 */
const HOME_MIX = ['america0', 'btw5', 'foo0', 'isaak0', 'oasis0', 'jar0', 'rock0', 'gorillaz0', 'america1', 'isaak1', 'foo1', 'souls0'];
const PAGES = {
  album: { tab: 'Альбом', name: 'By the Way', sub: 'Red Hot Chili Peppers', meta: '2002 · Рок · ≋ FLAC', pg: '#1f342a', hero: cov('btw'), list: ids('btw') },
  playlist: { tab: 'Плейлист', name: 'Дорога домой', sub: '12 песен · 52 мин', pg: '#3a2a22', hero: mosaic(['america', 'btw', 'foo', 'isaak']), list: HOME_MIX, art: true },
  artist: { tab: 'Исполнитель', name: 'Кино', bio: 'Ленинградская рок-группа Виктора Цоя. С 1982 по 1990 год записала восемь альбомов.', pg: '#2c1a1a', hero: cov('kino'), list: ids('kino'), art: true },
};
let tab = 'album';
const starred = k => store.get(`star-${k}`, false);
const starBtn = (k, cls) => `<button class="round44 star ${cls} ${starred(k) ? 'on' : ''}" data-act="star" aria-label="В любимое" aria-pressed="${starred(k)}">${ic('star', 20)}</button>`;
function pageHTML() {
  const p = PAGES[tab], a = tab === 'artist', sub = p.sub ? `<small class="one">${p.sub}</small>` : '';
  return phone(`<div class="scroll"><div class="hero">${p.hero}</div><div class="head"><h1>${p.name}</h1>${a ? `<p class="bio">${p.bio}</p>` : `<p>${p.sub}</p>${p.meta ? `<small>${p.meta}</small>` : ''}`}</div>
    <div class="acts">${a ? `<button class="round44" data-act="mix" aria-label="Микс">${ic('shuffle', 20)}</button><button class="big" data-act="main" aria-label="Слушать"></button>${starBtn(tab, '')}`
      : `<button class="round44" data-act="mix" aria-label="Перемешать">${ic('shuffle', 20)}</button><button class="main" data-act="main"></button><button class="round44" data-act="out" aria-label="Скачать">${ic('down', 20)}</button>`}</div>${a ? '<h3>Популярные песни</h3>' : ''}<div class="list"></div></div>
    <div class="scrim"></div><div class="navbg"></div>
    <div class="nav"><button class="round44 glass" data-act="out" aria-label="Назад">${ic('back', 21)}</button><div class="nt" aria-hidden="true"><b class="one">${p.name}</b>${sub}</div><span class="grow"></span>
      <span class="slot">${a ? '' : starBtn(tab, 'glass')}<button class="round44 np" data-act="main" aria-label="Слушать"></button></span>${a ? '' : `<button class="round44 glass" data-act="out" aria-label="Ещё">${ic('dots', 20)}</button>`}</div>
    <div class="bar"><div class="mini"></div><div class="seg" role="group" aria-label="Экран макета">${Object.entries(PAGES).map(([k, x]) => `<button data-act="tab" data-k="${k}" aria-pressed="${k === tab}">${x.tab}</button>`).join('')}</div></div>`, `page ${tab}`, `--pg:${p.pg}`);
}
function drawPage() {
  const p = PAGES[tab], on = A.playing && A.src === tab;
  $('.list').innerHTML = p.list.map((id, i) => `<button class="trk" data-act="trk" data-id="${id}"><i>${A.t === id && A.src === tab ? bars : i + 1}</i>${p.art ? cov(id) : ''}${rows2(id)}<em>${mmss(T[id][4])}</em></button>`).join('');
  const m = $('.acts .main'), b = $('.acts .big');
  if (m) m.innerHTML = on ? `${ic('pause', 17)}Пауза` : `${ic('play', 17)}Слушать`;
  if (b) b.innerHTML = ic(on ? 'pause' : 'play', 28);
  $('.np').innerHTML = ic(on ? 'pause' : 'play', 21); $('.np').setAttribute('aria-label', on ? 'Пауза' : 'Слушать');
}
// Прокрутки: название только что ушло под шапку; список уже едет под ней.
const pastTop = () => { const s = $('.scroll'), h = $('.head h1'); return h.getBoundingClientRect().bottom + s.scrollTop - $('.nav').getBoundingClientRect().bottom; };
const readTop = () => $('.list').getBoundingClientRect().top + $('.scroll').scrollTop - $('.nav').getBoundingClientRect().bottom + 84;
function openPage(scrolled) {
  app.innerHTML = pageHTML();
  const s = $('.scroll'), past = () => $('.page').classList.toggle('past', s.scrollTop >= pastTop());
  s.addEventListener('scroll', past, { passive: true });
  paint();
  if (scrolled) { s.scrollTop = readTop(); past(); }
}

/* Карта волны. Обложки стоят по посчитанной сетке, точка курса едет за пальцем. */
const C = { label: 'как обычно' };
let M = null;
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const mapHTML = () => `<div class="mapbox"><button class="mchip" data-act="steer" data-d="0,-1">Энергичнее</button><div class="field" aria-label="Карта волны"></div><div class="mrow"><button class="mchip ew" data-act="steer" data-d="-1,0">Только моё</button><button class="mchip" data-act="steer" data-d="0,1">Спокойнее</button><button class="mchip ew" data-act="steer" data-d="1,0">Незнакомое</button></div></div>`;
function makeMap(o) {
  const el = $('.field'); if (!el) { M = null; return; }
  const W = el.clientWidth, H = el.clientHeight, half = o.tile / 2, gap = o.tile + 3;
  let seed = 11; const rnd = () => ((seed = (seed * 16807) % 2147483647) - 1) / 2147483646;
  const kinds = Object.keys(LIB).filter(k => k !== 'rua' && k !== 'vecher'), spots = kinds.map(k => ({ k, x: rnd() * W, y: rnd() * H }));
  const now = { x: W * .7, y: H * .3 }, tiles = [], used = {};
  for (let n = 0; n < 6000; n++) {
    const x = half + 4 + rnd() * (W - o.tile - 8), y = half + 4 + rnd() * (H - o.tile - 8);
    if (Math.max(Math.abs(x - now.x), Math.abs(y - now.y)) < o.now / 2 + half + 4 || tiles.some(t => Math.max(Math.abs(t.x - x), Math.abs(t.y - y)) < gap)) continue;
    const near = spots.map(s => ({ k: s.k, d: Math.hypot(s.x - x, s.y - y) })).sort((a, b) => a.d - b.d), k = near[Math.floor(rnd() ** 2 * 5)].k;
    const i = used[k] = (used[k] ?? -1) + 1, list = ids(k);
    tiles.push({ x, y, id: list[i % list.length] });
  }
  el.innerHTML = `<svg viewBox="0 0 ${W} ${H}"><path class="tr0" fill="none" stroke="#fff" stroke-opacity=".34" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/></svg><div class="zone"></div>${tiles.map(t => cov(t.id)).join('')}
    <svg viewBox="0 0 ${W} ${H}"><path class="rt" fill="none" stroke="#fff" stroke-opacity=".92" stroke-width="2.4" stroke-linecap="round" stroke-dasharray="0 6"/><path class="gh" fill="none" stroke="#fff" stroke-opacity=".7" stroke-width="2" stroke-linecap="round" stroke-dasharray="4 6"/></svg><div class="now"></div><div class="dot"></div>`;
  const imgs = $$('img', el); tiles.forEach((t, i) => { t.el = imgs[i]; t.el.style.width = t.el.style.height = `${o.tile}px`; });
  el.classList.toggle('hot', o.mode !== 'no');
  const D = o.mode === 'no' ? o.ring : o.dot, zone = $('.zone', el), dot = $('.dot', el), nowEl = $('.now', el);
  zone.style.width = zone.style.height = `${o.zone * 2}px`; dot.style.width = dot.style.height = `${D}px`;
  nowEl.style.width = nowEl.style.height = `${o.now}px`; nowEl.style.transform = `translate(${now.x - o.now / 2}px,${now.y - o.now / 2}px)`;
  const home = { x: W * .53, y: H * .5 };
  const far = (a, b) => Math.hypot(a.x - b.x, a.y - b.y), nearest = p => tiles.reduce((a, b) => far(b, p) < far(a, p) ? b : a);
  const trail = [[.92, .78], [.93, .58], [.88, .42]].map(([x, y]) => nearest({ x: W * x, y: H * y }));
  trail.forEach(t => { t.played = true; });
  M = {
    W, H, home, c: { ...home }, from: null, ahead: [], raf: 0,
    // Маршрут: три ближайшие к курсу обложки, от играющей к дальней.
    route() {
      const free = tiles.filter(t => t.id !== A.t && !t.played).sort((a, b) => far(a, this.c) - far(b, this.c));
      this.ahead = free.filter((t, i) => free.findIndex(f => f.id === t.id) === i).slice(0, 3).sort((a, b) => far(a, now) - far(b, now));
    },
    place(t) {
      if (o.mode !== 'part') return [t.x, t.y, 1];
      const dx = t.x - this.c.x, dy = t.y - this.c.y, d = Math.hypot(dx, dy) || 1, R = o.push, r0 = D / 2 + half + 5;
      if (d >= R) return [t.x, t.y, 1];
      const to = r0 + d * (R - r0) / R;
      return [clamp(this.c.x + dx / d * to, half + 2, W - half - 2), clamp(this.c.y + dy / d * to, half + 2, H - half - 2), .74 + .26 * d / R];
    },
    draw() {
      const { c } = this;
      zone.style.transform = `translate(${c.x - o.zone}px,${c.y - o.zone}px)`; dot.style.transform = `translate(${c.x - D / 2}px,${c.y - D / 2}px)`;
      for (const t of tiles) {
        const d = far(t, c), [x, y, s] = this.place(t);
        t.at = [x, y];
        t.el.style.transform = `translate(${x - half}px,${y - half}px) scale(${s})`;
        t.el.className = this.ahead.includes(t) ? 'ahead' : t.played ? 'played' : d < o.zone ? 'lit' : '';
        if (o.mode === 'dot' && d < D / 2 + half + 8) t.el.className = 'dim';
      }
      const line = pts => pts.length > 1 ? `M${pts.map(p => p.map(v => v.toFixed(1)).join(' ')).join('L')}` : '';
      $('.rt', el).setAttribute('d', line([[now.x, now.y], ...this.ahead.map(t => t.at)]));
      $('.tr0', el).setAttribute('d', line([...trail.map(t => t.at), [now.x, now.y]]));
      $('.gh', el).setAttribute('d', this.from ? line([[this.from.x, this.from.y], [c.x, c.y]]) : '');
    },
    move(x, y) { this.c = { x: clamp(x, D / 2 + 4, W - D / 2 - 4), y: clamp(y, D / 2 + 4, H - D / 2 - 4) }; this.draw(); },
    grab() { cancelAnimationFrame(this.raf); this.from = { ...this.c }; },
    drop() { if (this.from) { this.from = null; this.settle(); } },
    settle() {
      const dx = (this.c.x - home.x) / W, dy = (this.c.y - home.y) / H, out = [];
      if (Math.abs(dy) > .1) out.push(dy < 0 ? 'энергичнее' : 'спокойнее');
      if (Math.abs(dx) > .1) out.push(dx < 0 ? 'только моё' : 'незнакомое');
      C.label = out.join(', ') || 'как обычно';
      this.route(); this.draw(); A.queue = this.ahead.map(t => t.id); drawCourse();
    },
    glide(x, y) {
      cancelAnimationFrame(this.raf);
      const a = { ...this.c }, b = { x: clamp(x, W * .1, W * .9), y: clamp(y, H * .1, H * .9) }, t0 = performance.now(), ms = calm ? 1 : 420;
      const f = t => { const k = clamp((t - t0) / ms, 0, 1); this.move(a.x + (b.x - a.x) * ease(k), a.y + (b.y - a.y) * ease(k)); if (k < 1) this.raf = requestAnimationFrame(f); else this.settle(); };
      this.raf = requestAnimationFrame(f);
    },
  };
  let held = false;
  const to = e => { const r = el.getBoundingClientRect(); M.move(e.clientX - r.left, e.clientY - r.top); };
  el.onpointerdown = e => { held = true; el.setPointerCapture(e.pointerId); M.grab(); to(e); };
  el.onpointermove = e => { if (held) to(e); };
  el.onpointerup = el.onpointercancel = () => { if (held) { held = false; M.drop(); } };
  M.settle(); nowCover();
}
function nowCover() { const n = $('.field .now'); if (n) n.style.background = `url("${URI[T[A.t][3]]}") 0 0 / cover`; }
const phoneMap = () => ({ tile: 24, now: 40, zone: 52, ring: 20, dot: 28, push: 78, mode: V });
function drawCourse() {
  const label = C.label[0].toUpperCase() + C.label.slice(1);
  $$('.lab').forEach(e => { e.textContent = C.label; });
  if ($('.usual')) $('.usual').disabled = C.label === 'как обычно';
  if ($('.say')) $('.say').innerHTML = `<h4>Курс</h4><p>${esc(label)}</p>`;
  if ($('.after')) $('.after').innerHTML = A.queue.slice(0, 5).map(id => `<button class="row" data-act="pick" data-id="${id}">${cov(id)}${rows2(id)}</button>`).join('');
  if ($('.cs')) $('.cs').innerHTML = `${esc(label)}<small class="one">Дальше: ${esc(A.queue[0] ? T[A.queue[0]][0] : '')}</small>`;
  $$('.pct').forEach(e => { e.textContent = `${store.get('nov', 20)}%`; });
}
const tune = () => `<div><div><span>Похожие на эту</span><span>Разные</span></div>${range('tun', 'Похожие или разные', store.get('flow', 30))}</div><div><div><span>Незнакомых песен</span><span class="pct"></span></div>${range('nov', 'Незнакомых песен', store.get('nov', 20))}</div>`;

/* POL-08. Песни народные, перевод свой. */
const WORDS = {
  rua0: [['Se essa rua, se essa rua fosse minha', 'Если б эта улица была моей'], ['Eu mandava, eu mandava ladrilhar', 'Я велел бы вымостить её'], ['Com pedrinhas, com pedrinhas de brilhante', 'Камушками из бриллиантов'], ['Para o meu, para o meu amor passar', 'Чтобы шла по ней моя любовь'],
    ['Nessa rua, nessa rua tem um bosque', 'На этой улице есть лес'], ['Que se chama, que se chama solidão', 'Зовётся он «одиночество»'], ['Dentro dele, dentro dele mora um anjo', 'В нём живёт ангел'], ['Que roubou, que roubou meu coração', 'Что украл моё сердце']],
  vecher0: [['Ой, то не вечер, то не вечер'], ['Мне малым-мало спалось'], ['Мне малым-мало спалось'], ['Ой, да во сне привиделось'], ['Мне во сне привиделось'], ['Будто конь мой вороной'], ['Разыгрался, расплясался'], ['Разрезвился подо мной']],
};
const lineAt = i => 8 + i * 9;
const L = { cur: -1, song: '', follow: true, hold: 0, raf: 0, nap: 0, each: false };
function drawLyrics() {
  const el = $('#lyrics');
  if (!el || L.song === A.t) return;
  L.song = A.t; L.cur = -1; L.hold = 0;
  const w = WORDS[A.t], tr = w?.[0][1];
  el.style.background = room(A.t, true);
  el.innerHTML = `${sheetHead(T[A.t][0])}<div class="lyr ${L.each ? 'each' : ''}">${tr ? `<button class="trb" data-act="tr" aria-pressed="${L.each}">${ic('tr', 21)}Перевод</button>` : ''}<button class="follow" data-act="follow" aria-pressed="${L.follow}" aria-label="Автопрокрутка">${ic('follow', 24)}</button>
    <div class="lines">${w ? w.map(([o, r], i) => `<button data-act="line" data-i="${i}"><span ${tr ? 'lang="pt"' : ''}>${o}</span>${r ? `<span class="tr"><span>${r}</span></span>` : ''}</button>`).join('') : '<p class="empty">Текста нет</p>'}</div></div>
    <div class="strip">${pp(24)}<span class="at"></span>${range('seek', 'Перемотка', A.pos, T[A.t][4])}<span>${mmss(T[A.t][4])}</span>${skipBtn(24)}</div><div class="thin pline"><i></i></div>`;
  const box = $('.lines');
  for (const t of ['wheel', 'touchmove']) box.addEventListener(t, () => { L.hold = Date.now() + 3000; box.classList.add('free'); cancelAnimationFrame(L.raf); if (V === 'hide' && A.playing) el.classList.add('quiet'); }, { passive: true });
}
function lyricsAt(i) {
  L.cur = i;
  $$('.lines button').forEach((b, k) => { b.className = `d${Math.min(3, Math.abs(k - i))}`; b.setAttribute('aria-current', k === i); });
  center();
}
// Строка с переводом растёт, пока едет прокрутка: цель считается каждый кадр.
function center() {
  cancelAnimationFrame(L.raf);
  const box = $('.lines'), el = $('.lines .d0'), t0 = performance.now();
  if (!box || !el || !L.follow || Date.now() < L.hold) return;
  box.classList.remove('free');
  const step = t => {
    const to = el.offsetTop + el.offsetHeight / 2 - box.clientHeight * .4, d = to - box.scrollTop;
    box.scrollTop = calm || t - t0 > 700 ? to : box.scrollTop + d * .16;
    if (t - t0 <= 720 && !calm) L.raf = requestAnimationFrame(step);
  };
  L.raf = requestAnimationFrame(step);
}
// Полоса уходит сама, пока музыка играет; на паузе стоит.
function wake() {
  clearTimeout(L.nap);
  $('#lyrics')?.classList.remove('quiet');
  if (V === 'hide' && Q === 'POL-08' && A.playing) L.nap = setTimeout(() => $('#lyrics')?.classList.add('quiet'), 2400);
}

/* FUN-09 */
const VIBES = [['Тяжёлое', ['duality', 'mega', 'dirt', 'foo'], 'Slipknot, Megadeth'], ['Дорога', ['america', 'btw', 'isaak', 'oasis'], 'America, Oasis'], ['Старый рэп', ['souls', 'moon', 'rock', 'fifty'], 'Souls Of Mischief, Black Moon'], ['Ночь', ['mezz', 'gorillaz', 'kino', 'jar'], 'Massive Attack, Gorillaz'], ['Свои песни', ['kino', 'aria', 'vecher', 'rua'], 'Кино, Ария'], ['Гранж', ['dirt', 'jar', 'foo', 'duality'], 'Alice In Chains']];
const PICKS = [
  [['dirt0', 'давно не было'], ['btw3', 'из любимых'], ['mezz0', 'под вечер'], ['kino2', 'часто по вторникам'], ['souls0', 'как Pete Rock'], ['isaak0', 'после America'], ['oasis1', 'давно не было'], ['gorillaz1', 'новое в библиотеке']],
  [['duality0', 'под зал'], ['jar0', 'из любимых'], ['aria1', 'давно не было'], ['foo1', 'как Everlong'], ['moon1', 'незнакомое'], ['america1', 'в дорогу'], ['fifty0', 'часто вечером'], ['rock1', 'после Black Moon']],
  [['mega0', 'как Slipknot'], ['kino3', 'под ночь'], ['mezz1', 'из любимых'], ['btw7', 'давно не было'], ['isaak1', 'незнакомое'], ['foo2', 'под зал'], ['oasis0', 'в дорогу'], ['souls1', 'как Black Moon']],
];
const F = { set: 0, vibe: -1, big: false, text: '', drawn: '' };
const RAIL = [['wave', 'Волна'], ['house', 'Главная'], 0, ['radio', 'Радио'], ['spark', 'Новинки'], ['story', 'Итоги', 1], 0, ['album', 'Альбомы'], ['mic', 'Исполнители'], ['song', 'Песни'], ['list', 'Плейлисты', 1], ['star', 'Любимое', 1], ['down', 'Загрузки', 1]];
const wideMac = () => innerWidth >= 720;
const waveOpen = () => V === 'no' || F.big;
const frameOf = () => [waveOpen(), A.t, F.set, innerWidth].join();
const macMap = () => wideMac() ? { tile: 40, now: 60, zone: 92, ring: 28, mode: 'no' } : { tile: 24, now: 36, zone: 44, ring: 20, mode: 'no' };
function waveView(back) {
  const [t, a, al] = T[A.t];
  return `<div class="wtitle">${back ? `<button data-act="back" aria-label="Назад">${ic('back', 20)}</button>` : ''}Волна</div>
    <div class="wavew"><div class="wl">${cov(A.t)}<h1>${esc(t)}</h1><p class="one">${esc(a)}</p><small class="one">${esc(al)}</small>${range('seek', 'Перемотка', A.pos, T[A.t][4])}<div class="wt">${prevBtn(24)}${pp(22)}${skipBtn(24)}</div></div>
    <div class="wr">${mapHTML()}<div class="cs"></div><div class="caps">${askForm()}</div><div class="wtune">${tune()}</div></div></div>`;
}
const askForm = () => `<form>${ic('bubble', 17)}<input type="text" aria-label="Скажи словами" placeholder="Скажи словами" autocomplete="off" autocorrect="off" enterkeyhint="send" maxlength="200" value="${esc(F.text)}"></form>`;
const listView = () => `<div class="ptitle"><h1>Что включить?</h1><button data-act="more" aria-label="Другие треки">${ic('reload', 20)}</button></div>
    <div class="caps">${askForm()}<button data-act="tune" aria-label="Точнее" aria-expanded="false">${ic('sliders', 19)}<span>Точнее</span></button></div>
    <div class="shelf">${VIBES.map(([name, c, who], i) => `<button class="vibe" data-act="vibe" data-i="${i}">${mosaic(c)}<b class="one">${name}</b><small class="one">${who}</small></button>`).join('')}</div>
    <div class="pscroll"><div class="picks">${PICKS[F.set].map(([id, why]) => `<button class="pk" data-act="pick" data-id="${id}"><span class="pc">${cov(id)}</span>${rows2(id, `<span class="why"> · ${why}</span>`)}</button>`).join('')}</div></div>
    <div class="pop" hidden>${tune()}</div>`;
const capHTML = () => `<div class="cap">${wideMac() ? prevBtn(20) + pp(20) + skipBtn(20) : ''}<button class="open" data-act="big" aria-label="Открыть волну">${cov(A.t)}${rows2(A.t)}</button>${wideMac() ? `<button class="like" data-act="like" aria-label="Любимое">${ic('heart', 20)}</button><button data-act="out" aria-label="Громкость">${ic('spk3', 20)}</button>` : pp(20) + skipBtn(21)}<span class="thinp pline"><i></i></span></div>`;
function drawMac() {
  $('.pane').innerHTML = waveOpen() ? waveView(F.big) : V === 'both' ? `<div class="duo"><div class="left">${listView()}</div>${mapHTML()}</div>${capHTML()}` : listView() + capHTML();
  F.drawn = frameOf();
  const h = $('.wavew h1'); if (h) for (const s of wideMac() ? [34, 28] : [19, 17]) { if (h.offsetHeight <= (wideMac() ? 96 : 52)) break; h.style.fontSize = `${s}px`; }
  makeMap(macMap()); drawCourse(); paint();
}

/* WRAP-01 */
const mk = () => '<div class="mk"><img src="moozig.png" alt="">Moozig</div>';
// исполнитель, часы, корешок, буквы, сдвиг слева и справа, кегль; толщина ровно по часам
const SPINES = [['Red Hot Chili Peppers', 84, '#d63a0c', '#fff', 0, 0, 27], ['Кино', 61, '#4a2423', '#f3dfd4', 10, 6, 44], ['Alice In Chains', 47, '#cdb958', '#1b1a10', 0, 14, 32], ['Foo Fighters', 39, '#8c323c', '#fff', 14, 0, 28], ['Chris Isaak', 28, '#385378', '#fff', 4, 10, 22], ['Gorillaz', 22, '#a7a08c', '#1b1a16', 0, 18, 18], ['Massive Attack', 17, '#24222a', '#fff', 12, 4, 15]];
const CARDS = {
  no: () => `<div class="card c-no"><div class="t1">ТВОИ</div><div class="t2">2026</div><div class="t3">Итоги</div><ul>${[['clock', '486 ч 12 мин', 'listened this year'], ['song', 'Venice Queen', 'Red Hot Chili Peppers'], ['mic', 'Red Hot Chili Peppers', 'top artist'], ['radio', 'Альтернативный рок', 'top genre']].map(([i, b, s]) => `<li>${ic(i, 24)}<span><b>${b}</b><small>${s}</small></span></li>`).join('')}</ul><footer>Moozig</footer></div>`,
  cover: () => `<div class="card c-cover"><div class="art">${cov('btw')}</div><div class="num">486</div><div class="side">часов музыки в 2026</div><div class="who">Red Hot<br>Chili Peppers</div>${mk()}</div>`,
  spines: () => `<div class="card c-spines"><div class="top"><b>486</b><span>часов музыки в 2026</span></div><div class="stack">${SPINES.map(([n, h, bg, fg, l, r, f]) => `<div class="sp" style="height:${Math.round(h * 1.34)}px;margin:0 ${r}px 0 ${l}px;background:${bg};color:${fg};font-size:${f}px"><span>${n}</span><em>${h} ч</em></div>`).join('')}</div>${mk()}</div>`,
  wall: () => `<div class="card c-wall">${['btw', 'kino', 'dirt', 'foo', 'mezz', 'isaak'].map(cov).join('')}<div class="band"><b>486</b><span>часов<br>в 2026</span>${mk()}</div>${['gorillaz', 'souls', 'jar', 'america', 'duality', 'oasis'].map(cov).join('')}</div>`,
};
const fitCard = () => { const s = root.classList.contains('short'), w = $('.wrap'); w.style.setProperty('--z', Math.min((w.clientWidth - (s ? 156 : 32)) / 360, (w.clientHeight - (s ? 20 : 150)) / 640, 1).toFixed(4)); };

/* Сцены: start = исходный кадр, end = чем кончается вариант (если показ не пошёл), demo = показ. */
const SCENE = {
  'DIZ-01': {
    start() { set({ t: 'mezz1', pos: 71, playing: true, queue: ['kino0', 'foo0'] }); openPage(); },
    resize() { openPage($('.page').classList.contains('past')); },
    paint: drawPage,
    end() { openPage(true); },
    demo: async ({ wait, tween }) => {
      const s = $('.scroll'), to = readTop();
      await wait(700);
      await tween(calm ? 1 : 1900, k => { s.scrollTop = to * k; });
    },
  },
  'DIZ-06': {
    start() {
      set({ t: 'moon0', pos: 72, playing: true, wave: true });
      C.label = 'как обычно';
      app.innerHTML = phone(`<div class="player"></div><div class="sheet course" id="course" role="dialog" aria-label="Курс волны" style="background:${room('moon0', true)}"><header><button class="usual glass" data-act="usual">Как обычно</button><h2>Курс волны</h2><button class="round44 glass" data-act="shut" aria-label="Закрыть">${ic('x', 16)}</button></header>
        <div class="body">${mapHTML()}<div class="say" aria-live="polite"></div><div class="after"></div><div class="tune">${tune()}</div></div></div>`);
      paint(); makeMap(phoneMap()); drawCourse();
    },
    resize() { makeMap(phoneMap()); drawCourse(); },
    paint: nowCover,
    end() { M.move(M.W * .3, M.H * .7); M.settle(); },
    demo: async ({ wait, tween, at }) => {
      await wait(500);
      const r = $('.field').getBoundingClientRect(), a = { ...M.c }, b = { x: M.W * .3, y: M.H * .7 };
      // Палец ниже и правее, чтобы не закрывать точку.
      const go = (x, y) => { M.move(x, y); at(r.left + x + 20, r.top + y + 24); };
      at(r.left + a.x + 20, r.top + a.y + 24); finger.className = 'in'; await wait(450);
      finger.className = 'in dn'; M.grab();
      await tween(2000, k => go(a.x + (b.x - a.x) * k + Math.sin(k * Math.PI) * M.W * .16, a.y + (b.y - a.y) * k));
      await wait(250); finger.className = ''; M.drop();
    },
  },
  'POL-08': {
    start() {
      set({ t: 'rua0', pos: lineAt(2) + 1, playing: true, queue: ['vecher0', 'rua0'] });
      Object.assign(L, { song: '', follow: true, hold: 0, each: false });
      app.innerHTML = phone(`<div class="player"></div>${queueSheet}<div class="sheet" id="lyrics" role="dialog" aria-label="Текст песни"></div>`);
      paint(); wake();
    },
    resize: center,
    paint() { drawLyrics(); if (V === 'hide') wake(); },
    tick() { const w = WORDS[A.t]; if (!w) return; let i = 0; w.forEach((_, k) => { if (A.pos >= lineAt(k)) i = k; }); if (i !== L.cur) lyricsAt(i); },
    demo: async ({ wait, tap }) => {
      await wait(V === 'hide' ? 3300 : 900);
      if (V === 'no') { await tap('#lyrics [data-act=shut]'); await wait(700); await tap('.player .pp'); await wait(900); await tap('.player [data-act=lyrics]'); return; }
      if (V === 'hide') { await tap('.lines .d0'); await wait(700); }
      await tap('.strip .pp'); await wait(1100); await tap('.strip .pp');
      if (V === 'bar') { await wait(900); await tap('.strip [data-act=next]'); }
    },
  },
  'FUN-09': {
    start() {
      set({ t: 'foo0', pos: 64, playing: true, wave: true });
      Object.assign(F, { set: 0, vibe: -1, big: false, text: '' }); C.label = 'как обычно';
      app.innerHTML = `<section class="phone mac" style='background-image:url("${URI.wall}")'><div class="mbar"><b>Moozig</b><span>Файл</span><span>Правка</span><span>Окно</span><span class="grow"></span><span>${clock()}</span></div>
        <div class="win"><div class="lights"><i></i><i></i><i></i></div><nav class="rail" aria-label="Разделы">${RAIL.map((r, i) => r ? `<button data-act="${i ? 'out' : 'first'}" aria-label="${r[1]}" title="${r[1]}" ${i ? '' : 'aria-current="page"'} ${r[2] ? 'class="big"' : ''}>${ic(r[0], 21)}</button>` : '<i></i>').join('')}</nav><div class="pane"></div></div><div class="toast off" role="status"></div></section>`;
      drawMac();
    },
    resize: () => drawMac(),
    paint() {
      if (F.drawn !== frameOf()) {
        if (waveOpen()) return drawMac();
        $('.cap').outerHTML = capHTML(); F.drawn = frameOf(); nowCover();
      }
      $$('.pk').forEach(b => mark(b, b.dataset.id === A.t, '.pc'));
      $$('.vibe').forEach((b, i) => mark(b, i === F.vibe, '.mosaic'));
    },
  },
  'WRAP-01': {
    start() {
      A.playing = false;
      app.innerHTML = phone(`<div class="wfit">${CARDS[V]()}</div><button class="round44 glass wx" data-act="out" aria-label="Закрыть">${ic('x', 18)}</button><button class="wshare" data-act="share">${ic('share', 20)}Поделиться</button>
        <div class="dim off" data-act="shut"></div><div class="sheet half off share" id="share" role="dialog" aria-label="Поделиться">${sheetHead('Поделиться')}<div class="prev"><div class="mini-card">${CARDS[V]()}</div><span><b>Мой 2026 в Moozig</b><small>Картинка, 1080 × 1920</small></span></div>
          <div class="go2">${[['bubble', 'Сообщения'], ['up', 'Телеграм'], ['down', 'Сохранить'], ['list', 'Скопировать']].map(([i, n]) => `<button data-act="sent" data-n="${n}"><span>${ic(i, 25)}</span>${n}</button>`).join('')}</div></div>`, 'wrap');
      fitCard();
    },
    resize: fitCard,
  },
};
function mark(b, on, sel) { b.setAttribute('aria-pressed', on); const had = $('.bars', b); if (on && !had) $(sel, b).insertAdjacentHTML('beforeend', bars); if (!on && had) had.remove(); }

/* Кнопки */
const ACT = {
  out: outside,
  toggle() { A.playing = !A.playing; paint(); },
  prev() { A.pos = 0; patch(); },
  next,
  like() { A.liked.has(A.t) ? A.liked.delete(A.t) : A.liked.add(A.t); store.set('liked', [...A.liked]); patch(); },
  shut(b) { sheet(b.closest('.sheet')?.id || ($('#queue') ? 'queue' : 'share'), false); },
  queue() { drawQueue(); sheet('queue', true); },
  shuf() { A.shuf = !A.shuf; A.queue.reverse(); drawQueue(); },
  rep() { A.rep = !A.rep; drawQueue(); },
  jump(b) { play(b.dataset.id); sheet('queue', false); },
  // DIZ-01
  tab(b) { const past = $('.page').classList.contains('past'); tab = b.dataset.k; openPage(past); },
  star() { const on = !starred(tab); store.set(`star-${tab}`, on); $$('.star').forEach(s => { s.setAttribute('aria-pressed', on); s.classList.toggle('on', on); }); },
  main() { if (A.src === tab) { A.playing = !A.playing; return paint(); } const l = PAGES[tab].list; A.src = tab; A.queue = l.slice(1); play(l[0]); },
  mix() { const l = PAGES[tab].list, i = 1 + Math.floor(Math.random() * (l.length - 1)); A.src = tab; A.queue = l.filter((_, k) => k !== i).reverse(); play(l[i]); },
  trk(b) { const id = b.dataset.id, l = PAGES[tab].list; if (A.t === id && A.src === tab) { A.playing = !A.playing; return paint(); } A.src = tab; A.queue = l.slice(l.indexOf(id) + 1); play(id); },
  // Карта
  course() { sheet('course', true); },
  usual() { M.glide(M.home.x, M.home.y); },
  steer(b) { const [dx, dy] = b.dataset.d.split(','); M.glide(M.c.x + dx * M.W * .2, M.c.y + dy * M.H * .2); },
  pick(b) { F.vibe = -1; if (A.t === b.dataset.id) { A.playing = !A.playing; return paint(); } play(b.dataset.id); M?.settle(); },
  // Текст
  lyrics() { sheet('lyrics', true); wake(); center(); },
  tr(b) { L.each = !L.each; b.setAttribute('aria-pressed', L.each); $('.lyr').classList.toggle('each', L.each); center(); },
  follow(b) { L.follow = !L.follow; L.hold = 0; b.setAttribute('aria-pressed', L.follow); center(); },
  line(b) { A.pos = lineAt(+b.dataset.i); L.hold = 0; patch(); center(); },
  // Мак
  first() { F.big = false; drawMac(); },
  back() { F.big = false; drawMac(); },
  big() { F.big = true; drawMac(); },
  more() { F.set = (F.set + 1) % PICKS.length; drawMac(); },
  vibe(b) { const i = +b.dataset.i; if (F.vibe === i) { A.playing = !A.playing; return paint(); } F.vibe = i; A.queue = VIBES[i][1].slice(1).map(k => `${k}0`); play(`${VIBES[i][1][0]}0`); },
  tune(b) { const p = $('.pop'); p.hidden = !p.hidden; b.setAttribute('aria-expanded', !p.hidden); },
  // Итоги
  share() { sheet('share', true); },
  sent(b) { sheet('share', false); toast({ Сохранить: 'Сохранено в Фото', Скопировать: 'Скопировано' }[b.dataset.n] || 'В макете не отправляется'); },
};
app.addEventListener('click', e => {
  const quiet = $('#lyrics.quiet');
  if (Q === 'POL-08' && V === 'hide' && e.target.closest('#lyrics')) { wake(); if (quiet && e.target.closest('.lines')) return; }
  if ($('.pop') && !e.target.closest('.pop, [data-act=tune]')) $('.pop').hidden = true;
  const b = e.target.closest('[data-act]');
  if (b) ACT[b.dataset.act](b);
});
app.addEventListener('submit', e => {
  e.preventDefault();
  const i = $('.caps input'), t = i.value.trim(); i.blur();
  if (!t) return;
  F.text = ''; F.set = (F.set + 1) % PICKS.length; F.vibe = -1; A.t = PICKS[F.set][0][0]; A.pos = 0; A.playing = true;
  drawMac(); toast(`Подобрал: «${t}»`, A.t);
});
app.addEventListener('input', e => {
  const i = e.target;
  if (i.type === 'range') i.style.setProperty('--p', `${i.value / i.max * 100}%`);
  if (i.matches('.seek')) { A.pos = +i.value; patch(); if (V === 'hide') wake(); }
  if (i.matches('.volume')) store.set('vol', +i.value);
  if (i.matches('.tun')) store.set('flow', +i.value);
  if (i.matches('.nov')) { store.set('nov', +i.value); $$('.pct').forEach(p => { p.textContent = `${i.value}%`; }); }
  if (i.closest('.caps')) F.text = i.value;
});

/* Обёртка */
function show(q, v) {
  halt(); toast(); M = null;
  if (q !== Q) tab = 'album';
  Q = q; V = v;
  size();
  SCENE[q].start();
  // Показ стартует через 450 мс; не пришёл, значит его уже видели: сразу итог варианта.
  if (SCENE[q].end) later(calm ? 0 : 650, () => SCENE[q].end());
}
addEventListener('live:variant', e => show(e.detail.q, e.detail.v));
addEventListener('live:demo', e => { show(e.detail.q, e.detail.v); halt(); if (Q === 'POL-08') wake(); demo(SCENE[Q].demo || (async () => {})); });
if (!window.frameElement) { const [q, v = 'no'] = decodeURIComponent(location.hash.slice(1)).split(':'), k = q in SCENE ? q : 'DIZ-01'; root.setAttribute(`data-${k}`, v); show(k, v); }
