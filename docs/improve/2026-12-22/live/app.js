const root = document.documentElement, app = document.getElementById('app'), finger = document.getElementById('finger');
const $ = (s, r = app) => r.querySelector(s), $$ = (s, r = app) => [...r.querySelectorAll(s)];
const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const store = {
  get(k, d) { try { return JSON.parse(localStorage.getItem(`moozig-live:${k}`)) ?? d; } catch { return d; } },
  set(k, v) { try { localStorage.setItem(`moozig-live:${k}`, JSON.stringify(v)); } catch {} },
};

// id: название, исполнитель, альбом, обложка, секунды
const T = {
  rua: ['Se Essa Rua Fosse Minha', 'Бразильская народная', 'Cantigas de Roda', 'rua', 96],
  venice: ['Venice Queen', 'Red Hot Chili Peppers', 'By the Way', 'btw', 367],
  btw: ['By the Way', 'Red Hot Chili Peppers', 'By the Way', 'btw', 217],
  everlong: ['Everlong', 'Foo Fighters', 'The Colour and the Shape', 'foo', 251],
  wonder: ['Wonderwall', 'Oasis', 'Time Flies… 1994-2009', 'oasis', 260],
  horse: ['A Horse With No Name', 'America', 'America', 'america', 252],
  wicked: ['Wicked Game', 'Chris Isaak', 'Best Of Chris Isaak', 'isaak', 287],
  duality: ['Duality', 'Slipknot', 'Vol. 3 The Subliminal Verses', 'duality', 253],
  angry: ['Angry Again', 'Megadeth', 'Greatest Hits: Back to the Start', 'mega', 227],
  box: ['Man in the Box', 'Alice In Chains', 'Facelift', 'facelift', 285],
  hole: ['Down In a Hole', 'Alice In Chains', 'Dirt', 'dirt', 338],
  nutshell: ['Nutshell', 'Alice In Chains', 'Jar of Flies', 'jar', 259],
  would: ['Would?', 'Alice In Chains', 'Dirt', 'dirt', 208],
  rooster: ['Rooster', 'Alice In Chains', 'Dirt', 'dirt', 375],
  clint: ['Clint Eastwood', 'Gorillaz', 'Gorillaz', 'gorillaz', 343],
  til: ["93 'Til Infinity", 'Souls Of Mischief', "93 'til Infinity", 'souls', 287],
  props: ['Who Got Da Props', 'Black Moon', 'Enta Da Stage', 'moon', 270],
  take: ['Take You There', 'Pete Rock & C.L. Smooth', 'The Main Ingredient', 'rock', 285],
  aria: ['Потерянный рай', 'Ария', '2000 и одна ночь', 'aria', 357],
  kino: ['Группа крови', 'Кино', 'Группа крови', 'kino', 287],
  style: ['God Gave Me Style', '50 Cent', 'The Massacre', 'fifty', 182],
};
const URI = Object.fromEntries(Object.keys(ART).map(k => [k, uri(k)]));
const cov = id => `<img src="${URI[T[id]?.[3] || id]}" alt="" draggable="false">`;
const mmss = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;
const bars = '<span class="bars"><i></i><i></i><i></i></span>';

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
const halt = () => { timers.forEach(clearTimeout); timers = []; stopDemo(); };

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
  const was = root.classList.contains('short'), short = h < 620;
  root.classList.toggle('short', short);
  root.classList.toggle('round', !embed && !!window.frameElement);
  // В тёмной теме обёртка кладёт под кадр светлое: оно видно щелью между телефонами.
  if (window.frameElement) window.frameElement.style.background = 'transparent';
  if (was !== short && app.firstChild) { if (Q === 'FUN-08') SCENE[Q].start(); if (Q === 'GET-01') drawSearch(); $$('.player').forEach(title); }
  const p = $('.pager');
  if (p && p.classList.contains('wide') !== innerWidth >= 700) SCENE['DIZ-06'].start();
}
addEventListener('resize', size);

/* Кадр телефона */
const clock = () => new Date().toLocaleTimeString('ru', { hour: '2-digit', minute: '2-digit' });
const status = () => `<div class="island"></div><div class="status"><b>${clock()}</b><span>${ic('signal', 17)}${ic('wifi', 18)}${ic('battery', 26)}</span></div>`;
const phone = (html, cls = '', style = '') => `<section class="phone ${cls}" style="${style}">${html}${status()}<div class="toast off" role="status"></div></section>`;

let sticky = null, toastT = 0;
function toast(o, host = $('.phone')) {
  clearTimeout(toastT);
  const el = host && $('.toast', host);
  if (!el) return;
  if (o?.stick) sticky = o;
  if (!o) { sticky = null; el.classList.add('off'); return; }
  el.className = `toast ${o.at || 'low'}`;
  el.innerHTML = `${o.cover ? cov(o.cover) : ''}<div class="grow"><b>${esc(o.msg)}</b>${o.sub ? `<small class="one">${esc(o.sub)}</small>` : ''}</div>${o.act ? `<button data-act="${o.act[1]}">${o.act[0]}</button>` : ''}`;
  if (!o.stick) toastT = setTimeout(() => { el.classList.add('off'); if (sticky) toastT = setTimeout(() => toast(sticky, host), 350); }, 2200);
}
const outside = host => toast({ msg: 'В макете не открывается', at: Q === 'GET-01' && $('.over.off') ? 'bottom' : Q === 'FUN-08' || Q === 'DIZ-06' ? 'low' : 'top' }, host);

/* Звук: один «плеер» на макет */
const A = { t: '', prev: '', pos: 0, playing: false, wave: false, card: false, queue: [], liked: new Set(store.get('liked', [])), rep: false, shuf: false };
const WAVE = ['everlong', 'horse', 'wonder', 'wicked', 'clint'];
function play(id, pos = 0) { toast(null); A.queue = A.queue.filter(x => x !== id); A.prev = A.t !== id ? A.t : ''; A.t = id; A.pos = pos; A.playing = true; A.card = false; paint(); }
function next() {
  const id = A.queue.shift();
  if (id) { if (A.wave && A.queue.length < 3) A.queue.push(...WAVE.filter(x => x !== id && !A.queue.includes(x)).slice(0, 2)); return play(id); }
  A.pos = T[A.t][4];
  ended();
}
function ended() {
  if (A.rep) return play(A.t);
  if (A.queue.length) return next();
  A.playing = false;
  if (Q === 'MEX-02' && V === 'wave') { const from = T[A.t][0]; wave(); return toast({ msg: `Волна от «${from}»`, at: 'top', cover: A.prev, stick: true }); }
  if (Q === 'MEX-02' && V === 'card') A.card = true;
  paint();
}
function wave() { A.wave = true; A.queue = WAVE.slice(); next(); }
setInterval(() => {
  if (!A.playing || !T[A.t]) return;
  A.pos += .25;
  if (A.pos >= T[A.t][4]) ended(); else patch();
}, 250);

const range = (cls, label, val, max = 100) => `<input type="range" class="${cls}" aria-label="${label}" min="0" max="${max}" value="${val}" style="--p:${val / max * 100}%">`;
function playerHTML() {
  const [title, artist, album, , len] = T[A.t];
  return `<button class="grab" data-act="close" aria-label="Закрыть плеер"><i></i></button>
    <div class="cov"><div ${A.prev ? `style='background-image:url("${URI[T[A.prev][3]]}")'` : ''}>${cov(A.t)}</div></div>
    <div class="info"><h1>${esc(title)}</h1><p class="one">${esc(artist)}</p><small class="one">${esc(album)}</small></div>
    <div class="prog">${range('seek', 'Перемотка', A.pos, len)}<div class="times"><span class="at"></span><span>${mmss(len)}</span></div></div>
    ${A.card ? `<button class="go" data-act="wave">${ic('wave')}<span class="grow"><b>Продолжить волной</b><small class="one">От «${esc(title)}»</small></span>${ic('play', 20)}</button>` : ''}
    <div class="transport">${A.wave ? `<button data-act="skip" aria-label="Не нравится">${ic('no')}</button>` : '<span></span>'}
      <button data-act="prev" aria-label="Назад" style="transform:scaleX(-1)">${ic('fwd', 28)}</button>
      <button class="pp" data-act="toggle"></button>
      <button data-act="next" aria-label="Далее">${ic('fwd', 28)}</button>
      <button class="like" data-act="like" aria-label="Любимое">${ic('heart')}</button></div>
    <div class="vol">${ic('spk', 16)}${range('volume', 'Громкость', store.get('vol', 60))}${ic('spk3', 18)}</div>
    ${Q === 'FUN-07' ? `<button class="go plate" data-act="course">${ic('dial')}<span class="grow"><b>Курс волны</b><small class="one">${esc(C.label)}</small></span></button>` : `
    <div class="tools"><button data-act="lyrics" aria-label="Текст песни">${ic('quote', 23)}</button>${A.wave ? `<button data-act="out" aria-label="Вайбы">${ic('grid', 22)}</button>` : ''}<button data-act="out" aria-label="AirPlay">${ic('airplay', 23)}</button><button data-act="queue" aria-label="Дальше">${ic('list', 23)}</button><button data-act="out" aria-label="Ещё">${ic('dots', 23)}</button></div>`}`;
}
const miniHTML = () => `<button class="open" data-act="open" aria-label="Открыть плеер">${cov(A.t)}<span class="grow"><b class="one">${esc(T[A.t][0])}</b><small class="one">${esc(T[A.t][1])}</small></span></button><button class="pp" data-act="toggle"></button><button data-act="next" aria-label="Далее">${ic('fwd', 23)}</button>`;
// Полная перерисовка только при смене песни или состава кнопок, иначе перемотка рвётся под пальцем.
function paint() {
  const key = [Q, A.t, A.wave, A.card].join();
  for (const [sel, html] of [['.player', playerHTML], ['.mini', miniHTML]]) for (const el of $$(sel)) if (el.dataset.k !== key) {
    el.dataset.k = key; el.innerHTML = html();
    if (sel === '.player') { el.style.background = room(A.t); title(el); }
  }
  patch();
  SCENE[Q]?.paint?.();
}
// Название до двух строк, как в приложении: кегль ниже, пока не влезет в 80.
function title(el) { const h = $('h1', el); if (!h) return; h.style.fontSize = ''; for (const s of [32, 28, 24]) { if (h.offsetHeight <= 80 && (!root.classList.contains('short') || h.offsetHeight < 40)) break; h.style.fontSize = `${s}px`; } }
function patch() {
  $$('.pp').forEach(b => { const s = A.playing ? 'pause' : 'play'; if (b.dataset.s !== s) { b.dataset.s = s; b.innerHTML = ic(s, b.closest('.mini') ? 22 : 27); b.setAttribute('aria-label', A.playing ? 'Пауза' : 'Слушать'); } });
  $$('.seek').forEach(r => { r.value = A.pos; r.style.setProperty('--p', `${A.pos / r.max * 100}%`); });
  $$('.at').forEach(e => { e.textContent = mmss(A.pos); });
  $$('.like').forEach(b => { b.classList.toggle('on', A.liked.has(A.t)); b.setAttribute('aria-pressed', A.liked.has(A.t)); });
  SCENE[Q]?.tick?.();
}

/* Листы */
const sheetHead = t => `<header><span></span><h2 class="one">${esc(t)}</h2><button class="round44 glass" data-act="shut" aria-label="Закрыть">${ic('x', 18)}</button></header>`;
const queueSheet = '<div class="dim off" data-act="shut"></div><div class="sheet half off" id="queue" role="dialog" aria-label="Дальше"></div>';
function drawQueue() {
  const el = $('#queue');
  if (!el) return;
  el.style.background = room(A.t, true);
  el.innerHTML = `${sheetHead('Дальше')}<div class="body qbody"><div class="modes"><button data-act="shuf" aria-pressed="${A.shuf}">${ic('shuffle', 18)}Перемешать</button><button data-act="rep" aria-pressed="${A.rep}">${ic('repeat', 18)}Повтор</button></div>
    ${A.queue.map((id, i) => `<button class="row" data-act="jump" data-i="${i}">${cov(id)}<span class="grow"><b class="one">${esc(T[id][0])}</b><small class="one">${esc(T[id][1])}</small></span></button>`).join('') || '<p class="empty">Дальше пусто</p>'}</div>`;
}
const sheet = (id, open) => { $(`#${id}`)?.classList.toggle('off', !open); $('.dim')?.classList.toggle('off', !open || id !== 'queue'); };

/* Показ сам жмёт кнопки. Любое живое касание его останавливает. */
const STOP = Symbol();
function stopDemo() { run++; finger.className = ''; $$('.press').forEach(e => e.classList.remove('press')); }
async function demo(fn) {
  const id = ++run;
  const wait = ms => new Promise((ok, no) => setTimeout(() => id === run ? ok() : no(STOP), ms));
  const tap = async sel => {
    const el = $(sel), r = el.getBoundingClientRect();
    finger.style.left = `${r.left + r.width / 2}px`; finger.style.top = `${r.top + r.height / 2}px`;
    finger.className = 'in'; await wait(500);
    finger.className = 'in dn'; el.classList.add('press'); await wait(180);
    el.classList.remove('press'); finger.className = ''; el.click();
  };
  try { await fn({ wait, tap }); } catch (e) { if (e !== STOP) throw e; }
}
for (const t of ['pointerdown', 'keydown', 'wheel']) addEventListener(t, e => { if (e.isTrusted) stopDemo(); }, { capture: true, passive: true });

/* FUN-06. Народная песня, перевод свой. */
const LINES = [
  ['Se essa rua, se essa rua fosse minha', 'Если б эта улица была моей'],
  ['Eu mandava, eu mandava ladrilhar', 'Я велел бы вымостить её'],
  ['Com pedrinhas, com pedrinhas de brilhante', 'Камушками из бриллиантов'],
  ['Para o meu, para o meu amor passar', 'Чтобы шла по ней моя любовь'],
  ['Nessa rua, nessa rua tem um bosque', 'На этой улице есть лес'],
  ['Que se chama, que se chama solidão', 'Зовётся он «одиночество»'],
  ['Dentro dele, dentro dele mora um anjo', 'В нём живёт ангел'],
  ['Que roubou, que roubou meu coração', 'Что украл моё сердце'],
].map((l, i) => [...l, 12 + i * 9]);
const L = { cur: -1, follow: true, hold: 0, raf: 0 };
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
    const to = el.offsetTop + el.offsetHeight / 2 - box.clientHeight * .44, d = to - box.scrollTop;
    box.scrollTop = calm || t - t0 > 700 ? to : box.scrollTop + d * .16;
    if (t - t0 <= 720 && !calm) L.raf = requestAnimationFrame(step);
  };
  L.raf = requestAnimationFrame(step);
}

/* GET-01 */
const G = { st: {} };
const CAT = ['nutshell', 'would', 'rooster'], SAY = { queued: 'В очереди…', downloading: 'Скачиваю на сервер…', importing: 'Добавляю в библиотеку…' };
function drawSearch() {
  const short = root.classList.contains('short'), lib = short ? ['box'] : ['box', 'hole'];
  $('.search').innerHTML = `<h3>Песни</h3>${lib.map(id => `<button class="row" data-act="song" data-id="${id}">${cov(id)}<span class="grow"><b class="one">${T[id][0]}</b><small class="one">${T[id][1]}</small></span><span class="end">${A.t === id && A.playing ? bars : `<em>${mmss(T[id][4])}</em>`}</span></button>`).join('')}
    <h3>Яндекс Музыка и Apple Music</h3>${CAT.slice(0, short ? 2 : 3).map(id => {
      const s = G.st[id], busy = SAY[s];
      return `<button class="row" data-act="get" data-id="${id}" ${busy ? 'aria-label="Отменить загрузку"' : ''}>${cov(id)}<span class="grow"><b class="one">${T[id][0]}</b><small class="one">${busy || (s ? `В библиотеке · ${T[id][1]}` : `${T[id][1]} · ${T[id][2]}`)}</small></span><span class="end">${busy ? '<i class="stop"></i>' : s ? (A.t === id && A.playing ? bars : '') : ic('dl', 23)}</span></button>`;
    }).join('')}`;
}
function ready(id, quiet) {
  G.st[id] = 'ready';
  if (V === 'now') play(id);
  if (V === 'next') { A.queue.unshift(id); toast({ msg: 'Сыграет следующей', sub: `${T[id][0]} · ${T[id][1]}`, cover: id, at: 'bottom', stick: true }); }
  if (V === 'toast') { G.last = id; toast({ msg: `Скачалась «${T[id][0]}»`, sub: T[id][1], cover: id, at: 'bottom', act: ['Включить', 'playgot'], stick: true }); }
  paint();
}
function fetchSong(id) {
  const steps = [['queued', 0], ['downloading', 600], ['importing', 2300], ['ready', 3300]];
  const mine = G[id] = {};
  steps.forEach(([s, ms]) => later(ms, () => { if (G[id] !== mine) return; if (s === 'ready') return ready(id); G.st[id] = s; drawSearch(); }));
}

/* FUN-08 */
const PICKS = [
  [['hole', '★ Alice In Chains'], ['clint', 'Gorillaz'], ['til', 'Souls Of Mischief']],
  [['angry', 'Megadeth'], ['wicked', '★ Chris Isaak'], ['take', 'Pete Rock & C.L. Smooth']],
  [['aria', '★ Ария'], ['props', 'Black Moon'], ['everlong', 'Foo Fighters']],
];
let pick = 0;
const APPS = [['photo', 'Фото', '#5b8def'], ['camera', 'Камера', '#3a3a3e'], ['cal', 'Календарь', '#fff'], ['clock', 'Часы', '#17171a'], ['cloud', 'Погода', '#3b82d6'], ['note', 'Заметки', '#d9a520'], ['pin', 'Карты', '#2f9e5b'], ['gear', 'Настройки', '#6d7078'],
  ['book', 'Книги', '#e07b27'], ['folder', 'Файлы', '#2c7be0'], ['list', 'Напоминания', '#5a55c8'], ['compass', 'Компас', '#26262a']];
const appIcon = ([k, name, c]) => `<button class="app" data-act="out" aria-label="${name}"><span style="--bg:${c}">${k === 'moozig' ? '<img src="moozig.png" alt="">' : k === 'cal' ? `<strong>${new Date().getDate()}</strong>` : ic(k, 34)}</span><small>${name}</small></button>`;
function widget() {
  const on = id => A.t === id && A.playing, item = PICKS[pick];
  const h = new Date().getHours(), part = h >= 5 && h < 12 ? 'утро' : h >= 12 && h < 18 ? 'день' : h >= 18 && h < 23 ? 'вечер' : 'ночь';
  const day = new Date().toLocaleDateString('ru', { weekday: 'long' });
  return `<div class="widget"><div class="whead"><span>${day[0].toUpperCase() + day.slice(1)}, ${part}</span><button data-act="more" aria-label="Другие треки">${ic('reload', 17)}</button></div>${V === 'covers'
    ? `<div class="wcovs">${item.map(([id]) => `<button data-act="pick" data-id="${id}">${cov(id)}<b class="one">${esc(T[id][0])}</b>${on(id) ? bars : ''}</button>`).join('')}</div>`
    : item.map(([id, sub]) => `<button class="wrow" data-act="pick" data-id="${id}">${cov(id)}<span class="grow"><b class="one">${esc(T[id][0])}</b><small class="one">${on(id) ? 'Играет, дальше волна' : esc(sub)}</small></span>${on(id) ? bars : ''}</button>`).join('')}</div><p class="wname">Moozig</p>`;
}

/* FUN-07 */
const EXAMPLES = ['что-то злое для зала', 'спокойнее, под учёбу', 'в духе Pete Rock, но новое'];
const MINE = ['злее, но без крика', 'русский рок под дорогу', 'тихо, под книгу'];
const ANSWER = {
  'что-то злое для зала': ['Тяжёлое и быстрое из твоей библиотеки. Начну со Slipknot «Duality», потом Megadeth «Angry Again».', ['duality', 'angry', 'box'], 16, 14],
  'спокойнее, под учёбу': ['Ровнее и тише. Начну с Pete Rock & C.L. Smooth «Take You There», потом Chris Isaak «Wicked Game».', ['take', 'wicked', 'horse'], 58, 80],
  'в духе Pete Rock, но новое': ['Тёплые сэмплы, которых у тебя ещё нет. Начну с Souls Of Mischief «93 \'Til Infinity».', ['til', 'props', 'take'], 76, 60],
  'злее, но без крика': ['Тяжёлое, но с мелодией. Начну с Alice In Chains «Man in the Box», потом Megadeth «Angry Again».', ['box', 'angry', 'everlong'], 24, 28],
  'русский рок под дорогу': ['Русский рок с ходом. Начну с Кино «Группа крови», потом Ария «Потерянный рай».', ['kino', 'aria', 'everlong'], 34, 50],
  'тихо, под книгу': ['Негромкое и ровное. Начну с America «A Horse With No Name», потом Chris Isaak «Wicked Game».', ['horse', 'wicked', 'take'], 62, 84],
};
const HOME = [70, 34];
const C = { x: HOME[0], y: HOME[1], label: 'как обычно', answer: '', next: ['style', 'til', 'clint'], busy: false, text: '' };
const TILES = [['duality', 12, 16], ['mega', 26, 32], ['facelift', 15, 46], ['dirt', 10, 80], ['gorillaz', 33, 68], ['kino', 38, 46], ['foo', 32, 16], ['aria', 22, 63], ['rock', 47, 58], ['souls', 60, 66], ['isaak', 62, 88], ['america', 74, 78], ['fifty', 84, 34], ['oasis', 42, 84], ['btw', 48, 30], ['jar', 90, 62]];
const mapSVG = () => { const pts = [[C.x, C.y], ...C.next.map(id => TILES.find(t => t[0] === T[id][3])).filter(Boolean).map(t => [t[1], t[2]])]; return `<svg viewBox="0 0 100 100" preserveAspectRatio="none"><polyline points="${pts.map(p => p.join()).join(' ')}" fill="none" stroke="#fff" stroke-opacity=".55" stroke-width="2" vector-effect="non-scaling-stroke" stroke-linejoin="round"/></svg>`; };
function courseHTML() {
  const mine = V !== 'now';
  return `<header><button class="usual glass" data-act="usual">Как обычно</button><h2>Курс волны</h2><button class="x36 glass" data-act="shut" aria-label="Закрыть">${ic('x', 15)}</button></header>
  <div class="body"><div class="map"><div class="line"></div>${TILES.map(([id, x, y]) => `<img src="${URI[id]}" data-c="${id}" alt="" style="left:${x}%;top:${y}%">`).join('')}<img class="me" src="${URI.moon}" alt="">
    <button class="chip n" data-act="steer" data-d="0,-14,энергичнее">Энергичнее</button><button class="chip s" data-act="steer" data-d="0,14,спокойнее">Спокойнее</button><button class="chip w" data-act="steer" data-d="-14,0,только моё">Только моё</button><button class="chip e" data-act="steer" data-d="14,0,незнакомое">Незнакомое</button></div>
  <div class="say" aria-live="polite"></div>
  <form class="ask act">${ic('bubble', 18)}<input type="text" aria-label="Скажи словами" placeholder="Скажи словами, что включить" autocomplete="off" autocorrect="off" enterkeyhint="send" maxlength="200"><button type="button" class="clr" data-act="clear" aria-label="Очистить" hidden>${ic('x', 13)}</button><button class="send" aria-label="Отправить" hidden><i>${ic('up', 19)}</i></button></form>
  <div class="hint"><h4>${mine ? 'Недавно' : 'Например'}</h4><div class="chips"></div></div>
  <div class="tune"><div><span>Похожие на эту</span><span>Разные</span></div>${range('tun', 'Похожие или разные', store.get('flow', 30))}<div><span>Незнакомых песен</span><span class="pct"></span></div>${range('nov', 'Незнакомых песен', store.get('nov', 20))}</div>
  <h3>Дальше</h3><div class="after"></div></div>`;
}
const recents = () => store.get('recents', MINE);
function drawCourse() {
  if (!$('.course')) return;
  const inp = $('.ask input'), next = C.next.map(id => T[id]);
  $('.usual').disabled = C.label === 'как обычно';
  $('.say').innerHTML = C.busy ? '<h4><i class="spin"></i>Думаю, куда повернуть…</h4>' : C.answer ? `<h4>Claude</h4><p>${esc(C.answer)}</p>` : `<h4>Курс</h4><p>${esc(C.label[0].toUpperCase() + C.label.slice(1))}</p><p class="one">Дальше: ${esc(next[0][1])} «${esc(next[0][0])}»</p>`;
  if (inp.value !== C.text) inp.value = C.text;
  $('.clr').hidden = $('.send').hidden = !C.text.trim();
  $('.chips').innerHTML = (V === 'now' ? EXAMPLES : recents()).map(p => `<button class="chip" data-act="phrase">${esc(p)}${V === 'put' ? ic('put', 13) : ''}</button>`).join('');
  $('.me').style.left = `${C.x}%`; $('.me').style.top = `${C.y}%`;
  $('.map .line').innerHTML = mapSVG();
  $$('.map > img[data-c]').forEach(i => i.classList.toggle('near', C.next.some(id => T[id][3] === i.dataset.c)));
  $('.pct').textContent = `${$('.nov').value}%`;
  $('.after').innerHTML = C.next.map(id => `<button class="row" data-act="after" data-id="${id}">${cov(id)}<span class="grow"><b class="one">${esc(T[id][0])}</b><small class="one">${esc(T[id][1])}</small></span></button>`).join('');
}
function send(text, own) {
  text = text.trim();
  if (!text || C.busy) return;
  if (own) store.set('recents', [text, ...recents().filter(p => p !== text)].slice(0, 5));
  C.busy = true; C.text = ''; if (own) store.set('draft', '');
  drawCourse();
  later(1300, () => {
    const [say, next, x, y] = ANSWER[text] || [`Повернул: «${text}». Начну с Foo Fighters «Everlong».`, ['everlong', 'clint', 'wonder'], 40, 40];
    Object.assign(C, { busy: false, answer: say, next, x, y, label: `«${text}»` });
    drawCourse();
  });
}

const ALBUMS = {
  light: ['btw', 'By the Way', 'Red Hot Chili Peppers', '2002 · Рок · ≋ FLAC', '#1f342a', [['By the Way', 217], ['Universally Speaking', 259], ['This Is the Place', 257], ['Dosed', 312], ["Don't Forget Me", 277], ['The Zephyr Song', 232], ["Can't Stop", 269], ['I Could Die for You', 193], ['Midnight', 295], ['Throw Away Your Television', 224]]],
  dark: ['mezz', 'Mezzanine', 'Massive Attack', '1998 · Трип-хоп · ≋ FLAC', '#21181e', [['Angel', 379], ['Risingson', 298], ['Teardrop', 330], ['Inertia Creeps', 356], ['Exchange', 251], ['Dissolved Girl', 367], ['Man Next Door', 356], ['Black Milk', 380], ['Mezzanine', 354], ['Group Four', 492]]],
};
const albumState = { light: { on: -1 }, dark: { on: -1 } };
function drawAlbum(k) {
  const [, , artist, , , rows] = ALBUMS[k], s = albumState[k], el = $(`.album[data-k=${k}]`);
  $('.main', el).innerHTML = s.on >= 0 ? `${ic('pause', 17)}Пауза` : `${ic('play', 17)}Слушать`;
  $('.list', el).innerHTML = rows.map(([t, d], i) => `<button class="trk" data-act="trk" data-i="${i}"><i>${s.on === i ? bars : i + 1}</i><span class="grow"><b class="one">${esc(t)}</b><small class="one">${artist}</small></span><em>${mmss(d)}</em></button>`).join('');
}

/* Сцены: start = исходный кадр, end = чем кончается вариант (если показ не пошёл), demo = показ. */
const SCENE = {
  'FUN-06': {
    start() {
      Object.assign(A, { t: 'rua', prev: '', pos: LINES[3][2], playing: false, wave: false, card: false, queue: [] });
      L.follow = true; L.hold = 0; L.cur = -1;
      app.innerHTML = phone(`<div class="player"></div>${queueSheet}<div class="sheet" id="lyrics" role="dialog" aria-label="Текст песни" style="background:${room('rua', true)}">${sheetHead(T.rua[0])}
        <div class="lyr"><button class="follow" data-act="follow" aria-pressed="true" aria-label="Автопрокрутка">${ic('follow', 24)}</button><div class="lines">${LINES.map(([o, r], i) => `<button data-act="line" data-i="${i}"><span lang="pt">${o}</span><span class="tr"><span>${r}</span></span></button>`).join('')}</div></div></div>`);
      paint();
      const box = $('.lines');
      for (const t of ['wheel', 'touchmove']) box.addEventListener(t, () => { L.hold = Date.now() + 3000; box.classList.add('free'); cancelAnimationFrame(L.raf); }, { passive: true });
    },
    tick() { let i = 0; LINES.forEach((l, k) => { if (A.pos >= l[2]) i = k; }); if (i !== L.cur) lyricsAt(i); },
    demo: async ({ wait }) => {
      A.playing = false; L.hold = 0; sheet('lyrics', true);
      for (let i = 0; i < 6; i++) { A.pos = LINES[i][2]; patch(); await wait(i ? 2100 : 1300); }
    },
  },
  'DIZ-06': {
    start() {
      const wide = innerWidth >= 700;
      const page = k => { const [c, t, a, m, deep] = ALBUMS[k]; return phone(`<div class="scroll"><div class="hero">${cov(c)}</div><div class="head"><h1>${t}</h1><p>${a}</p><small>${m}</small></div>
        <div class="acts"><button class="round44" data-act="trk" data-i="3" aria-label="Перемешать">${ic('shuffle', 20)}</button><button class="main" data-act="trk" data-i="0"></button><button class="round44" data-act="out" aria-label="Скачать">${ic('down', 20)}</button></div><div class="list"></div></div>
        <div class="scrim"></div><div class="nav"><button class="round44 glass" data-act="out" aria-label="Назад">${ic('back', 21)}</button><span class="grow"></span><button class="round44 glass star" data-act="star" aria-label="В любимое" aria-pressed="false">${ic('star', 20)}</button><button class="round44 glass" data-act="out" aria-label="Ещё">${ic('dots', 20)}</button></div>`,
        'album', `--cover:rgb(${AVG[c]});--deep:${deep}`).replace('<section', `<section data-k="${k}" aria-label="${t}"`); };
      app.innerHTML = `<div class="pager ${wide ? 'wide' : ''}">${page('light')}${page('dark')}</div>${wide ? '' : `<nav class="dotsnav"><button data-act="page" data-i="0" aria-label="Светлая обложка" aria-current="true"><i></i></button><button data-act="page" data-i="1" aria-label="Тёмная обложка" aria-current="false"><i></i></button></nav>`}`;
      for (const k in ALBUMS) { drawAlbum(k); $(`.album[data-k=${k}] .star`).classList.toggle('on', store.get(`star-${k}`, false)); }
      const p = $('.pager');
      p.scrollLeft = store.get('page', 0) * p.clientWidth;
      p.addEventListener('scroll', () => { const i = Math.round(p.scrollLeft / p.clientWidth); $$('.dotsnav button').forEach((b, k) => b.setAttribute('aria-current', k === i)); if (!wide) store.set('page', i); }, { passive: true });
    },
    demo: async ({ wait }) => {
      const go = (el, prop, v) => el.scrollTo({ [prop]: v, behavior: calm ? 'auto' : 'smooth' });
      const p = $('.pager');
      if (p.classList.contains('wide')) { const all = $$('.album .scroll'); await wait(300); all.forEach(e => go(e, 'top', 300)); await wait(1700); all.forEach(e => go(e, 'top', 0)); return; }
      // Снап мешает плавной прокрутке кодом в WebKit: на время показа снят.
      try { p.style.scrollSnapType = 'none'; go(p, 'left', 0); await wait(1300); go(p, 'left', p.clientWidth); await wait(2300); go(p, 'left', 0); await wait(700); } finally { p.style.scrollSnapType = ''; }
    },
  },
  'GET-01': {
    start() {
      Object.assign(A, { t: 'duality', prev: '', pos: 96, playing: true, wave: false, card: false, queue: ['angry', 'aria'] });
      G.st = {}; for (const id of CAT) G[id] = null;
      app.innerHTML = phone(`<div class="search"></div><div class="bar"><div class="mini"></div><div class="tabs"><button class="round48" data-act="out" aria-label="Главная">${ic('house', 24)}</button><button class="field" data-act="out" aria-label="Поиск: alice in chains">${ic('search', 19)}<span class="grow one">alice in chains</span></button></div></div><div class="over off"><div class="player"></div></div>${queueSheet}`);
      paint();
    },
    paint: drawSearch,
    end() { ready('nutshell'); },
    demo: async ({ wait, tap }) => { await wait(700); await tap('[data-act=get][data-id=nutshell]'); },
  },
  'MEX-02': {
    start() {
      Object.assign(A, { t: 'venice', prev: '', pos: T.venice[4] - 3.5, playing: false, wave: false, card: false, queue: [] });
      app.innerHTML = phone(`<div class="player"></div>${queueSheet}`);
      paint();
    },
    end() { A.pos = T.venice[4]; ended(); },
    demo: async () => { A.playing = true; paint(); },
  },
  'FUN-08': {
    start() {
      Object.assign(A, { t: '', playing: false });
      const s = root.classList.contains('short'), apps = V === 'now' ? APPS : APPS.slice(0, s ? 4 : 12);
      app.innerHTML = phone(`<div class="home" style='background-image:url("${URI.wall}")'>${V === 'now' ? '' : '<div class="wslot"></div>'}<div class="icons">${apps.map(appIcon).join('')}</div>
        <div class="dock icons glass">${[['phone', 'Телефон', '#34a853'], ['chat', 'Сообщения', '#34a853'], ['compass', 'Браузер', '#2c7be0'], ['moozig', 'Moozig', '#e8491d']].map(appIcon).join('')}</div></div>`);
      this.paint();
    },
    paint() { const w = $('.wslot'); if (w) w.innerHTML = widget(); },
  },
  'FUN-07': {
    start() {
      Object.assign(A, { t: 'props', prev: '', pos: 72, playing: true, wave: true, card: false, queue: ['style', 'til', 'clint'] });
      Object.assign(C, { x: HOME[0], y: HOME[1], label: 'как обычно', answer: '', next: ['style', 'til', 'clint'], busy: false, text: store.get('draft', '') });
      app.innerHTML = phone(`<div class="player"></div><div class="sheet course" id="course" role="dialog" aria-label="Курс волны" style="background:${room('props', true)}">${courseHTML()}</div>`);
      paint(); drawCourse();
      // Поле в фокусе: лист прокручен к нему, карта ушла вверх, как в приложении.
      if (root.classList.contains('short')) $('.course .body').scrollTop = $('.say').offsetTop - $('.course .body').offsetTop;
    },
    demo: async ({ wait, tap }) => { C.text = ''; drawCourse(); await wait(700); await tap('.chips .chip'); },
  },
};

/* Кнопки */
const ACT = {
  out: b => outside(b.closest('.phone')),
  toggle() { if (A.pos >= T[A.t][4]) return play(Q === 'MEX-02' ? 'btw' : A.t); A.playing = !A.playing; paint(); },
  prev() { A.pos = 0; patch(); },
  next, skip: next,
  like() { A.liked.has(A.t) ? A.liked.delete(A.t) : A.liked.add(A.t); store.set('liked', [...A.liked]); patch(); },
  wave() { wave(); },
  open() { toast(null); $('.over').classList.remove('off'); },
  close(b) { const o = b.closest('.over'); if (o) return o.classList.add('off'); outside(); },
  lyrics() { if (Q === 'FUN-06') { sheet('lyrics', true); center(); } else outside(); },
  queue() { drawQueue(); sheet('queue', true); },
  shut(b) { sheet(b.closest('.sheet')?.id || 'queue', false); },
  course() { sheet('course', true); drawCourse(); },
  shuf() { A.shuf = !A.shuf; if (A.shuf) A.queue.reverse(); drawQueue(); },
  rep() { A.rep = !A.rep; drawQueue(); },
  jump(b) { const i = +b.dataset.i, id = A.queue[i]; A.queue.splice(0, i + 1); play(id); sheet('queue', false); },
  follow(b) { L.follow = !L.follow; L.hold = 0; b.setAttribute('aria-pressed', L.follow); center(); },
  line(b) { A.pos = LINES[b.dataset.i][2]; L.hold = 0; patch(); center(); },
  page(b) { const p = $('.pager'); p.scrollTo({ left: b.dataset.i * p.clientWidth, behavior: calm ? 'auto' : 'smooth' }); },
  trk(b) { const k = b.closest('.album').dataset.k, s = albumState[k], i = +b.dataset.i; s.on = s.on === i || (s.on >= 0 && b.classList.contains('main')) ? -1 : i; for (const o in albumState) if (o !== k) albumState[o].on = -1; Object.keys(ALBUMS).forEach(drawAlbum); },
  star(b) { const on = b.classList.toggle('on'); b.setAttribute('aria-pressed', on); store.set(`star-${b.closest('.album').dataset.k}`, on); },
  song(b) { play(b.dataset.id); },
  get(b) { const id = b.dataset.id; if (SAY[G.st[id]]) { G[id] = null; delete G.st[id]; return drawSearch(); } if (G.st[id]) return play(id); fetchSong(id); },
  playgot() { play(G.last); },
  pick(b) { const id = b.dataset.id; if (A.t === id) { A.playing = !A.playing; return paint(); } A.queue = []; play(id); },
  more() { pick = (pick + 1) % PICKS.length; paint(); },
  usual() { Object.assign(C, { x: HOME[0], y: HOME[1], label: 'как обычно', answer: '', next: ['style', 'til', 'clint'] }); drawCourse(); },
  steer(b) { const [dx, dy, label] = b.dataset.d.split(','); C.x = Math.max(12, Math.min(88, C.x + +dx)); C.y = Math.max(16, Math.min(84, C.y + +dy)); C.label = label; C.answer = ''; drawCourse(); },
  // Показ (real = false) набранный черновик не трогает.
  phrase(b, real) {
    const p = b.textContent;
    if (real) store.set('draft', V === 'put' ? p : '');
    if (V !== 'put') return send(p);
    C.text = p; drawCourse();
    const i = $('.ask input'); i.focus({ preventScroll: true }); i.setSelectionRange(p.length, p.length);
  },
  clear() { C.text = ''; store.set('draft', ''); drawCourse(); $('.ask input').focus({ preventScroll: true }); },
  after(b) { play(b.dataset.id); C.next = C.next.filter(id => id !== A.t); C.next.push(WAVE.find(id => id !== A.t && !C.next.includes(id))); drawCourse(); },
};
app.addEventListener('click', e => { const b = e.target.closest('[data-act]'); if (b) ACT[b.dataset.act](b, e.isTrusted); });
app.addEventListener('submit', e => { e.preventDefault(); $('.ask input').blur(); send(C.text, true); });
app.addEventListener('input', e => {
  const i = e.target;
  if (i.type === 'range') i.style.setProperty('--p', `${i.value / i.max * 100}%`);
  if (i.matches('.seek')) { A.pos = +i.value; patch(); }
  if (i.matches('.volume')) store.set('vol', +i.value);
  if (i.matches('.tun')) store.set('flow', +i.value);
  if (i.matches('.nov')) { store.set('nov', +i.value); $('.pct').textContent = `${i.value}%`; }
  if (i.closest('.ask')) { C.text = i.value; store.set('draft', C.text); $('.clr').hidden = $('.send').hidden = !C.text.trim(); }
});
app.addEventListener('change', e => { if (e.target.matches('.seek') && A.pos >= T[A.t][4]) ended(); });

/* Обёртка */
function show(q, v) {
  halt(); toast(null); sticky = null;
  Q = q; V = v;
  size();
  SCENE[q].start();
  // Показ стартует через 450 мс; не пришёл, значит его уже видели: сразу итог варианта.
  if (SCENE[q].end) later(calm ? 0 : 650, () => SCENE[q].end());
}
addEventListener('live:variant', e => show(e.detail.q, e.detail.v));
addEventListener('live:demo', e => { show(e.detail.q, e.detail.v); halt(); demo(SCENE[Q].demo || (async () => {})); });
if (!window.frameElement) { const [q = 'FUN-06', v = 'now'] = decodeURIComponent(location.hash.slice(1)).split(':'); root.setAttribute(`data-${q}`, v); show(q in SCENE ? q : 'FUN-06', v); }
