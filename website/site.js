// The live parts of the page: the desk in the hero, the pile of windows, the commands and the app search.
'use strict';
const byId = (id) => document.getElementById(id);
const PLACES = [
  { place: 'Work', tint: '#6a5cf5', on: '#fff' },
  { place: 'Home', tint: '#ffb45c', on: '#14122f' },
  { place: 'Client', tint: '#ee7f72', on: '#14122f' },
  { place: 'Side project', tint: '#1b1950', on: '#fff' },
];
const copyName = (app, number) => (number === 1 ? app : `${app} ${number}`);

/** One window of an app. The hero and the pile both show it. */
function appWindow(app, number) {
  const { place, tint, on } = PLACES[number - 1];
  const view = document.createElement('div');
  view.className = 'window';
  view.setAttribute('aria-hidden', 'true');
  view.style.setProperty('--tint', tint);
  view.style.setProperty('--on', on);
  view.innerHTML = `<div class="side"><div class="lights"><i></i><i></i><i></i></div><s></s><s></s><s></s><div class="place">${place}</div></div>
    <div class="body"><div class="title">${copyName(app, number)}</div><s class="me"></s><s></s><s class="short"></s><s class="me"></s><div class="field"></div></div>`;
  return view;
}
function put(view, [left, top, width]) {
  Object.assign(view.style, { left: `${left}%`, top: `${top}%`, width: `${width}%` });
}

// ---- The desk: "Make a copy" slides a new window out of the last one.
const DESKS = {  // left, top and width of each window in percent, by the number of windows
  1: [[14, 14, 72]],
  2: [[0, 4, 62], [38, 34, 62]],
  3: [[0, 0, 52], [48, 18, 52], [14, 48, 52]],
  4: [[0, 2, 49], [51, 2, 49], [0, 52, 49], [51, 52, 49]],
};
const desk = byId('desk'), list = byId('list'), pick = byId('pick'), copy = byId('copy'), said = byId('said');
let windows = [], touched = false;

function arrange() {
  windows.forEach((view, index) => put(view, DESKS[windows.length][index]));
  copy.textContent = windows.length === PLACES.length ? 'Start again' : 'Make a copy';
}
function bringForward(view) {
  windows.forEach((other) => { other.style.zIndex = other === view ? 2 : 1; });
  [...list.querySelectorAll('button')].forEach((row, index) => row.toggleAttribute('aria-current', windows[index] === view));
}
function showList() {
  list.replaceChildren(Object.assign(document.createElement('p'), { textContent: 'Desktop apps' }), ...windows.map((view, index) => {
    const row = Object.assign(document.createElement('button'), { type: 'button', textContent: copyName(pick.value, index + 1) });
    row.append(Object.assign(document.createElement('span'), { textContent: `⌃⌥${index + 1}` }));
    row.addEventListener('click', () => { touched = true; bringForward(view); });
    return row;
  }));
}
function open(view, from) {
  put(view, from);
  desk.append(view);
  windows.push(view);
  view.getBoundingClientRect();  // the browser must place it before it can slide
  arrange();
  showList();
  bringForward(view);
}
function startAgain() {
  windows = [];
  desk.replaceChildren();
  open(appWindow(pick.value, 1), DESKS[1][0]);
}
function makeCopy() {
  if (windows.length === PLACES.length) return startAgain();
  const number = windows.length + 1;
  open(appWindow(pick.value, number), DESKS[windows.length].at(-1));
  said.textContent = `${copyName(pick.value, number)} is open, with its own login.`;
}
pick.addEventListener('change', () => { touched = true; startAgain(); });
copy.addEventListener('click', () => { touched = true; makeCopy(); });
startAgain();
if (matchMedia('(prefers-reduced-motion: reduce)').matches) makeCopy();
else setTimeout(() => { if (!touched) makeCopy(); }, 1100);  // the page shows its one idea once

// ---- The pile: a number brings its window to the front.
const pile = byId('pile'), caps = [...document.querySelectorAll('.caps button')];
const piled = [['Claude', 1], ['Claude', 2], ['ChatGPT', 3]].map(([app, number]) => appWindow(app, number));
pile.append(...piled);
function front(number) {
  const order = [...piled.filter((_, index) => index !== number - 1), piled[number - 1]];
  order.forEach((view, depth) => { put(view, [18 - depth * 9, depth * 11, 82]); view.style.zIndex = depth; });
}
front(3);
caps.forEach((cap) => cap.addEventListener('click', () => front(Number(cap.dataset.window))));
addEventListener('keydown', (event) => {
  const cap = caps.find((one) => event.code === `Digit${one.dataset.window}`);
  if (!cap || event.metaKey || event.target.matches('input, select')) return;
  front(Number(cap.dataset.window));
  cap.classList.add('down');
  setTimeout(() => cap.classList.remove('down'), 160);
});

// ---- The commands
const tools = [...document.querySelectorAll('.tools button')];
tools.forEach((tool) => tool.addEventListener('click', () => {
  byId('command').textContent = tool.textContent;
  tools.forEach((other) => other.setAttribute('aria-pressed', other === tool));
}));

// ---- The app search
const rows = [...document.querySelectorAll('.support li')];
byId('find').addEventListener('input', (event) => {
  const word = event.target.value.trim().toLowerCase();
  const hits = rows.filter((row) => row.querySelector('b').textContent.toLowerCase().includes(word));
  rows.forEach((row) => { row.hidden = word !== '' && hits.length > 0 && !hits.includes(row); });
  byId('found').textContent = word && !hits.length
    ? 'We have not tested it. Most apps from outside the App Store should work.' : '';
});
