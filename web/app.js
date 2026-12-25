// 舞台の画の操作盤。押したものは台本の手順（fc85do …）として UZDoom に送る。並びは台本から作る（足したものはすぐ出る）。
'use strict';
const $ = (id) => document.getElementById(id);
const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
let ws, def = null, st = null;
const send = (o) => { if (ws && ws.readyState === 1) ws.send(JSON.stringify(o)); };
const run = (s) => send({ t: 'do', s });

const ROLE = ['引き', '二人', 'A の側', 'B の側', 'fc85 の A の画', 'fc85 の B の画', '2 台の画', '見せ物'];
const WIRE = { acid: '配色を飛ばす', sand: '色の砂に', magenta: '赤紫に', cyan: '青緑に', wash: '色を飛ばす', unravel: '絵をほどく', kana: 'カナに', kanji: '漢字に', split: '横に割る', pour: '縦に流す' };
const KNOB = { mix: ['DOOM ⇄ fc85', 'purple'], beatmix: ['拍で混ぜる', 'purple'], speed: ['カメラの速さ', 'sky'], fov: ['寄り（微調整）', 'sky'], blend: ['切り替えを混ぜる', 'sky'], flash: ['拍の光', 'purple'],
  tear: ['画面の裂け', 'amber'], noise: ['砂嵐', 'amber'], hum: ['うなり', 'amber'], comp: ['崩れ', 'amber'], color: ['色ずれ', 'amber'], cable: ['反射', 'amber'], roll: ['縦流れ', 'amber'], buzz: ['うなり', 'amber'], vizsize: ['球の大きさ', 'teal'], wobble: ['球の歪み', 'teal'],
  hue: ['色を回す', 'red'], slide: ['横へずらす', 'red'], shake: ['絵を揺らす', 'red'], glyph: ['字の線', 'red'], howlpic: ['音を絵に', 'red'], tapgate: ['叩く刻み', 'red'], taptail: ['叩いた余韻', 'red'] };
const VIEW = { desk: '卓', bars: '柱', ring: '輪', stripe: '縞', scope: '波', grid: '升', type: '字', wire: '線', echo: '残像', zoom: '拡大', road: '走る道', duel: '対決', rally: '打ち合い', dive: '潜る', drive: '走る', clash: 'ぶつかる', range: '荒れ地', tape: '録音の機械' };

const held = new Map();
function hold(b, key, on, off) {
  const up = () => { if (held.delete(key)) { b.classList.remove('down'); off(); } };
  const down = () => { if (!held.has(key)) { held.set(key, up); b.classList.add('down'); on(); } };
  b.addEventListener('pointerdown', (e) => { if (!e.button) { b.setPointerCapture(e.pointerId); down(); } });
  for (const x of ['pointerup', 'pointercancel', 'lostpointercapture']) b.addEventListener(x, up);
  b.addEventListener('keydown', (e) => { if ((e.key === ' ' || e.key === 'Enter') && !e.repeat) { e.preventDefault(); down(); } });
  b.addEventListener('keyup', (e) => { if (e.key === ' ' || e.key === 'Enter') up(); });
}
const releaseAll = () => { for (const up of [...held.values()]) up(); };
window.addEventListener('blur', releaseAll);

const chip = (text, sub, fn, title) => { const b = el('button', '', text); b.type = 'button'; if (sub) b.append(' ', el('small', '', sub)); if (title) b.title = title; b.onclick = fn; return b; };

function knob(name, lo, hi, log, neutral, apply, note) {
  const [label, c] = KNOB[name] || [name, 'red'], l = el('label'), s = el('span', '', label), i = el('input'), o = el('output', '', '–');
  s.style.setProperty('--c', `var(--${c})`); l.title = note || name;
  i.type = 'range'; i.min = 0; i.max = 1000; i.value = neutral;
  const val = () => { const u = i.value / 1000; return log && lo > 0 && hi > 0 ? lo * (hi / lo) ** u : lo + (hi - lo) * u; };
  i.oninput = () => { const v = val(); o.textContent = v.toFixed(2); apply(v); };
  l.ondblclick = () => { i.value = neutral; i.oninput(); };
  l.append(s, i, o); return l;
}

function build() {
  $('chapters').replaceChildren(...def.chapters.map((c) => {
    const b = el('button'); b.style.flex = `${Math.max(c.bars, 28)} 1 0`; b.dataset.n = c.n;
    b.append(c.title || c.n, el('small', '', `${c.n}  ${c.bars} 小節`), el('i')); b.title = 'この章の頭から'; b.onclick = () => send({ t: 'jump', c: c.n }); return b;
  }));
  $('shots').replaceChildren(...def.shots.map((s) => chip(s.n, '', () => send({ t: 'cam', n: s.n }), s.note)));
  $('views').replaceChildren(chip('chapter', '章のまま', () => run('vjview chapter')), ...def.views.map((v) => chip(v, VIEW[v] || '', () => run('atbar vjview ' + v))));
  $('big').replaceChildren(...[['big auto', '番の席を映す'], ['big 0', 'A'], ['big 1', 'B'], ['big 2 0 1', '2 つ並べる'], ['big off', '消す']].map(([c, t]) => chip(t, c, () => run(c))));
  $('wires').replaceChildren(...def.wires.map((w) => {
    const b = el('button', '', WIRE[w.n] || w.n); b.type = 'button'; b.title = w.c; b.append(el('small', '', w.n));
    hold(b, w.n, () => run(`lane ${w.n} 64`), () => run(`lane ${w.n} 0`)); return b;
  }));
  const used = (n) => def.wires.concat(def.dials).some((x) => x.c.includes('=' + n) || x.c.includes(`$${n}(`));
  $('knobs').replaceChildren(
    ...def.vj.map((k) => knob(k.n, k.lo, k.hi, k.log, 0, (v) => run(`vj ${k.n} ${v.toFixed(3)}`), `vj ${k.n} ${k.lo}〜${k.hi}`)),
    ...def.dials.filter((d) => d.k === 'pic' || used(d.n)).map((d) => knob(d.n, 0, 1, false, 0, (v) => run(`dial ${d.n} ${v.toFixed(3)}`), d.c)));
  $('viz').replaceChildren(chip('出す', '', () => run('viz on 1 radius=40 wobble=1 spin=20')), chip('消す', '', () => run('viz off 1')), ...def.looks.map((l) => chip(l, '', () => run(`viz set look=${l}`))));
  $('scenes').replaceChildren(...def.scenes.map((s) => chip(s.n, s.title, () => send({ t: 'scene', n: s.n }))));
  slots('');
  $('hand').onclick = () => run('vj hand');
  $('src').replaceChildren(...[['a', 'A'], ['b', 'B'], ['both', '2 台']].map(([c, t]) => chip(t, '', () => run('vj src ' + c), '混ぜる fc85 の画を選ぶ')));
}

let bankNow = null;
function slots(vj) {
  // 今の組：VJ の知らせに出る組の名前か、章の最初の組
  const c = def.chapters.find((x) => st && x.n === st.chap), name = Object.keys(def.banks).find((b) => new RegExp(`(^|[ 　（])${b}([ 　）]|$)`).test(vj)) || (c && c.bank) || Object.keys(def.banks)[0];
  if (name === bankNow) return;
  bankNow = name;
  $('slots').replaceChildren(...(def.banks[name] || []).map((s, i) => { const b = el('button', '', ROLE[i] || String(i + 1)); b.type = 'button'; b.append(el('small', '', s)); b.dataset.s = s; b.onclick = () => run(`vj slot ${i + 1}`); return b; }));
}

const set = (e, k, v) => { if (e[k] !== v) e[k] = v; };
const SHOW = ['', '開演を待っている', '起動の画面', '上演中', '終わった'];
function state(s) {
  st = s;
  const bad = s.errors.length > 0; $('err').hidden = !bad; if (bad) set($('err'), 'textContent', s.errors.join('\n'));
  set($('conn'), 'textContent', s.busy ? s.busy + '…' : s.run ? '' : 'UZDoom が動いていない。「組み直す」で始める');
  set($('pos'), 'textContent', s.bpm > 0 ? `${String(Math.floor(Math.max(s.bar, 0)) + 1).padStart(3, ' ')}.${s.beat || 1}` : '--.-');
  set($('bpm'), 'textContent', s.bpm > 0 ? `${Math.round(s.bpm)} BPM` : '');
  const wait = s.show === 1 || s.show === 4;
  set($('goText'), 'textContent', wait ? '始める' : s.chap ? '次の章へ' : '1 章から'); $('go').classList.toggle('wait', !wait && !!s.chap);
  document.querySelectorAll('#chapters button').forEach((b) => {
    const now = b.dataset.n === s.chap, c = def.chapters.find((x) => x.n === b.dataset.n); b.classList.toggle('now', now); b.classList.toggle('over', now && s.bar > c.bars);
    b.querySelector('i').style.width = now ? Math.min(100, s.bar / c.bars * 100) + '%' : '0';
  });
  slots(s.vj);
  document.querySelectorAll('#slots button').forEach((b) => b.classList.toggle('on', s.vj.split(/[ 　]+/).includes(b.dataset.s)));
  const byHand = /VJ 手/.test(s.vj); $('hand').classList.toggle('hand', byHand); set($('handText'), 'textContent', byHand ? '手' : '自動');
  if (!$('vol').matches(':active')) set($('vol'), 'value', String(Math.round(s.vol * 100)));
  const rows = [['上演', SHOW[s.show] || '稽古'], ['次', s.next], ['カメラ', s.vj], ['ベンド', s.bend], ['場面', s.scene]].filter((r) => r[1]), key = JSON.stringify(rows);
  if ($('now').dataset.k !== key) { $('now').dataset.k = key; $('now').replaceChildren(...rows.flatMap(([a, b]) => [el('dt', '', a), el('dd', '', b.replace(/\x1c(\[[^\]]*\]|.)/g, ''))])); }
}

function log(l) {
  const o = $('log'), end = o.scrollHeight - o.scrollTop - o.clientHeight < 30;
  for (const [t, m] of l) { const li = el('li'); li.append(el('time', '', t), m); o.append(li); }
  while (o.children.length > 200) o.firstChild.remove();
  if (end) o.scrollTop = o.scrollHeight;
}

function connect() {
  ws = new WebSocket(`ws://${location.host}/ws`);
  ws.onopen = () => { $('conn').textContent = ''; $('log').replaceChildren(); };
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data);
    if (m.t === 'def') { def = m; bankNow = null; build(); } else if (m.t === 's') { if (def) state(m); } else if (m.t === 'log') log(m.l); else if (m.t === 'photo') { $('last').src = '/shots/' + m.f; $('last').hidden = false; }
  };
  ws.onclose = () => { $('conn').textContent = '操作盤のプログラムとつながっていない。start.bat の窓を確かめる'; releaseAll(); setTimeout(connect, 1000); };
}
$('go').onclick = () => (st && !st.chap && st.show === 0 ? send({ t: 'jump', c: def.chapters[0].n }) : run('go'));
$('standby').onclick = () => send({ t: 'scene', n: 'standby' });
$('fly').onclick = () => send({ t: 'cmd', c: 'fc85fly' });
$('campos').onclick = () => send({ t: 'cmd', c: 'fc85campos' });
$('photo').onclick = () => send({ t: 'photo' });
$('restart').onclick = () => send({ t: 'restart' });
$('vol').oninput = (e) => send({ t: 'vol', v: e.target.value / 100 });
$('cmd').onsubmit = (e) => { e.preventDefault(); const v = $('line').value.trim(); if (v) { run(v); const o = el('option'); o.value = v; $('hist').prepend(o); $('line').value = ''; } };
connect();
