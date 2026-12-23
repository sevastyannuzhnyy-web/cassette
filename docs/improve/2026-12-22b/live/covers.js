// Обложки нарисованы для макета. avg = среднее всей картинки, как его берёт приложение (CIAreaAverage).
const many = (n, f) => Array.from({ length: n }, (_, i) => f(i)).join('');
const lg = (id, ...stops) => `<linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1">${stops.map(([o, c]) => `<stop offset="${o}" stop-color="${c}"/>`).join('')}</linearGradient>`;
const bg = c => `<rect width="600" height="600" fill="${c}"/>`;

const ART = {
  // Улица, вымощенная ромбами
  rua: `<defs>${lg('g', [0, '#0d2b36'], [1, '#14505a'])}</defs>${bg('url(#g)')}<circle cx="430" cy="140" r="54" fill="#f1dfae"/>
    <path d="M0 262h120v-60h70v60h90v-96h84v96h96v-44h72v44h68v60H0z" fill="#0a2029"/>
    ${many(8, r => { const y = 300 + r * r * 5 + r * 8, w = 26 + r * 11, h = 7 + r * 5; return many(25, c => { const x = 300 + (c - 12) * w * 1.5 + (r % 2 ? w * .75 : 0); return x < -80 || x > 680 ? '' : `<path d="M${x - w / 2} ${y}l${w / 2} ${-h}l${w / 2} ${h}l${-w / 2} ${h}z" fill="${(r + c) % 3 ? '#e9d9ac' : '#e8845c'}"/>`; }); })}`,
  // Светлая: холмы в тумане
  btw: `<defs>${lg('s', [0, '#d6ded0'], [.6, '#afc1b3'])}</defs>${bg('url(#s)')}<circle cx="404" cy="168" r="66" fill="#f6f3e4"/>
    <path d="M0 292c90-44 150-30 230 2s170 26 370-46v352H0z" fill="#7f9a8b"/>
    <path d="M0 352c120-10 180-62 290-34s200 60 310 8v274H0z" fill="#55786b"/>
    <path d="M0 438c110-52 220-18 320 4s190-6 280-46v204H0z" fill="#365449"/>
    <path d="M0 520c140-34 250 14 370 2s160-26 230-22v100H0z" fill="#1f342d"/>
    <path d="M172 456v-88M172 392l-26-22M172 408l24-26" stroke="#1c2d25" stroke-width="7" stroke-linecap="round" fill="none"/>`,
  // Тёмная: ночной мотылёк
  mezz: `<defs>${lg('g', [0, '#17151b'], [1, '#2a2128'])}</defs>${bg('url(#g)')}<circle cx="300" cy="286" r="196" fill="#4a1f28"/>
    <path d="M300 196c-34-74-150-116-236-78 14 96 66 140 120 146-46 26-60 92-34 142 66 8 124-42 150-112 26 70 84 120 150 112 26-50 12-116-34-142 54-6 106-50 120-146-86-38-202 4-236 78z" fill="#0c0b0e"/>
    <path d="M300 178v214" stroke="#0c0b0e" stroke-width="30" stroke-linecap="round"/><path d="M292 168c-10-40-32-58-56-64M308 168c10-40 32-58 56-64" stroke="#0c0b0e" stroke-width="6" fill="none" stroke-linecap="round"/>
    <circle cx="168" cy="190" r="17" fill="#a8574f"/><circle cx="432" cy="190" r="17" fill="#a8574f"/>`,
  // Девять зарубок
  duality: `${bg('#6e1218')}${many(9, i => `<path d="M${76 + i * 56} ${150 + (i * 37) % 46}l${(i % 3) * 7 - 7} ${270 + (i * 53) % 60}" stroke="#eadfce" stroke-width="${20 + (i * 5) % 9}" stroke-linecap="round"/>`)}`,
  // Треснувшая земля
  dirt: `<defs>${lg('g', [0, '#e19a4d'], [.42, '#c4652c'], [1, '#6d2c18'])}</defs>${bg('url(#g)')}<path d="M0 250h600" stroke="#7b3218" stroke-width="5"/>
    <path d="M60 250l54 96-40 92 92 162M114 346l122 26 64 110-26 118M236 372l70-122M300 482l128-52 60-180M428 430l66 80-20 90M494 510l106-40M74 438L0 470" stroke="#4d1c10" stroke-width="9" fill="none" stroke-linejoin="round"/><circle cx="452" cy="128" r="46" fill="#f6d9a0"/>`,
  // Вытянутое лицо
  facelift: `${bg('#3a2d5c')}${many(7, i => `<ellipse cx="300" cy="300" rx="${232 - i * 32}" ry="${286 - i * 34}" fill="${['#59407e', '#7a4f92', '#a35f98', '#cb7a92', '#e59d8b', '#f2c594', '#3a2d5c'][i]}"/>`)}`,
  // Банка с мухами
  jar: `${bg('#c9b13d')}<path d="M190 150h220v46c44 22 60 56 60 104v196c0 24-16 40-40 40H170c-24 0-40-16-40-40V300c0-48 16-82 60-104z" fill="#e9dd98"/><rect x="176" y="104" width="248" height="56" rx="12" fill="#5b4a17"/>
    ${[[230, 300], [340, 260], [390, 360], [270, 400], [350, 456], [210, 470]].map(([x, y]) => `<g transform="translate(${x} ${y})"><ellipse rx="11" ry="16" fill="#2b230a"/><path d="M-6-8l-22-12M6-8l22-12" stroke="#2b230a" stroke-width="7" stroke-linecap="round"/></g>`).join('')}`,
  mega: `${bg('#d8cf3f')}<path d="M0 0h600L300 330z" fill="#15140f"/><path d="M0 600l210-250 90 110 90-110 210 250z" fill="#15140f"/><circle cx="300" cy="150" r="58" fill="#d8cf3f"/>`,
  gorillaz: `${bg('#1f1f22')}<rect width="300" height="300" fill="#86a83a"/><rect x="300" y="300" width="300" height="300" fill="#cf4b35"/><circle cx="150" cy="150" r="82" fill="#1f1f22"/><circle cx="450" cy="450" r="82" fill="#1f1f22"/><circle cx="450" cy="150" r="82" fill="#e7e0cd"/><circle cx="150" cy="450" r="82" fill="#e7e0cd"/>`,
  rock: `${bg('#e0c79b')}<circle cx="300" cy="600" r="420" fill="#40210f"/>${many(5, i => `<circle cx="300" cy="600" r="${380 - i * 46}" fill="none" stroke="#6b3b1d" stroke-width="5"/>`)}<circle cx="300" cy="600" r="138" fill="#d4622c"/><circle cx="300" cy="600" r="24" fill="#e0c79b"/>`,
  isaak: `<defs>${lg('g', [0, '#0f1c3f'], [1, '#2c5b8c'])}</defs>${bg('url(#g)')}<circle cx="300" cy="230" r="104" fill="#e8ecef"/>${many(6, i => `<path d="M0 ${392 + i * 36}q75 -26 150 0t150 0t150 0t150 0" stroke="#d6e2ea" stroke-opacity="${.85 - i * .13}" stroke-width="7" fill="none"/>`)}`,
  kino: `${bg('#111')}<path d="M0 420L600 180v116L0 536z" fill="#c8202b"/><circle cx="300" cy="358" r="92" fill="#f2ead9"/><circle cx="300" cy="358" r="34" fill="#111"/>`,
  moon: `${bg('#1b1d22')}<circle cx="300" cy="300" r="190" fill="#d9d3c3"/><circle cx="368" cy="256" r="172" fill="#1b1d22"/>`,
  souls: `${bg('#f0b44c')}${many(12, i => `<path d="M300 470L${300 + 900 * Math.cos(Math.PI * i / 12 + .05)} ${470 - 900 * Math.sin(Math.PI * i / 12 + .05)}L${300 + 900 * Math.cos(Math.PI * i / 12 + .18)} ${470 - 900 * Math.sin(Math.PI * i / 12 + .18)}z" fill="#e2683a"/>`)}<rect y="470" width="600" height="130" fill="#1f5a5c"/><circle cx="300" cy="470" r="96" fill="#1f5a5c"/>`,
  foo: `${bg('#8f2430')}<circle cx="212" cy="300" r="138" fill="none" stroke="#f1e4d2" stroke-width="26"/><circle cx="388" cy="300" r="138" fill="none" stroke="#f1e4d2" stroke-width="26"/>`,
  fifty: `${bg('#8b8d90')}<path d="M0 0h260L600 600H340z" fill="#1a1a1c"/><path d="M330 0h70l200 352v124z" fill="#b3261e"/>`,
  america: `<defs>${lg('g', [0, '#f0cf96'], [1, '#d99a5b'])}</defs>${bg('url(#g)')}<path d="M0 420l130-120h110l60 120 90-170h120l90 170v180H0z" fill="#9c4a2c"/><rect y="470" width="600" height="130" fill="#6d3220"/>`,
  aria: `<defs>${lg('g', [0, '#101a30'], [1, '#6b2a3a'])}</defs>${bg('url(#g)')}<path d="M300 90l60 210 210 60-210 60-60 150-60-150-210-60 210-60z" fill="#e8c56a"/>`,
  oasis: `${bg('#d9dfe2')}<rect x="90" y="180" width="420" height="240" fill="#23262b"/><rect x="118" y="208" width="364" height="184" fill="none" stroke="#d9dfe2" stroke-width="9"/>`,
  // Костёр в степи
  vecher: `<defs>${lg('g', [0, '#2a1a1e'], [.55, '#8c3a24'], [1, '#e08a45'])}</defs>${bg('url(#g)')}<circle cx="418" cy="352" r="58" fill="#f6d79a"/>
    <path d="M0 404c120-34 210-20 330-6s190-10 270-22v224H0z" fill="#1c1213"/><path d="M150 404c10-46 44-70 40-116 34 30 58 66 44 116z" fill="#f0a24e"/><path d="M168 404c6-28 24-40 24-66 18 20 28 42 20 66z" fill="#fbe3ac"/>`,
};
// Обои экрана «Домой»: те же холмы без дерева, чтобы не лезло под подписи.
ART.wall = ART.btw.replace(/<path d="M172.*$/s, '');
const AVG = { rua: [63,86,84], btw: [132,152,139], mezz: [33,24,30], duality: [133,57,58], dirt: [174,95,46], facelift: [111,77,119], jar: [205,185,88], mega: [120,115,39], gorillaz: [108,88,62], rock: [137,100,69], isaak: [56,83,120], kino: [57,33,33], moon: [48,49,52], souls: [181,129,73], foo: [155,59,68], fifty: [93,83,85], america: [187,132,89], aria: [89,61,62], oasis: [171,176,180], vecher: [104,56,42] };

const uri = id => `data:image/svg+xml,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 600" width="600" height="600">${ART[id]}</svg>`)}`;
