// The scenes of the film, in order. Times come from cues.json, which score.py reads too.
'use strict';
const cues = require('./cues.json');
const kit = require('./kit');
const mac = require('./mac');
const { color, WIDTH, HEIGHT, clamp, mix, phase, smooth, slowDown, speedUp, spring, kick, track, at, faded, fillBox, fillAll, vertical, clipBox, shadowed, squareWipe, font, write, outline, say } = kit;

const MID = WIDTH / 2;
const passed = (t, times) => times.filter((time) => t >= time).length;
const between = (a, b, p) => a.map((v, i) => mix(v, b[i], p));

// 1. One app, one login: sign out, sign in, again and again.
const lilac = () => fillAll(vertical(0, HEIGHT, '#EFEDFD', color.lilac));
function problem(t) {
  const { app, login, swaps } = cues.problem, { start, hit } = cues.split;
  lilac();
  // The words pile up
  const lines = [['One app.', app], ['One login.', login], ...swaps.map((time, i) => [i % 2 ? 'Sign in.' : 'Sign out.', time])];
  const pushed = lines.reduce((sum, [, time]) => sum + spring(t - time, 3.4, 0.85), 0) - 1;
  const leave = speedUp(phase(t, start, start + 0.32));
  at(-1000 * leave, 0, 1, () => {
    font(136);
    lines.forEach(([text, time], i) => {
      const y = 600 + (i - pushed) * 146;
      if (t < time || y < -40) return;
      faded(mix(0.13, 1, clamp(1 - (pushed - i) * 1.1)) * phase(t, time, time + 0.07), () => write(text, 120, y, color.ink));
    });
  });
  // One window, one account at a time
  const n = passed(t, swaps), since = t - (swaps[n - 1] ?? app), isOut = n % 2 === 1;
  const slide = slowDown(phase(since, 0, 0.17)), come = spring(t - app, 1.5, 0.72), move = smooth(phase(t, start, start + 0.65));
  const jolt = n ? kick(since, 0.3) : 0, squeeze = smooth(phase(t, hit - 0.3, hit)) * 0.05;
  at(mix(1370, MID, move), mix(545, 655, move) + (1 - come) * 900 + jolt * 14, 1, () => mac.appWindow(0, 0, mix(1, 0.8, move) - squeeze, {
    app: 'ChatGPT', account: Math.floor(n / 2) % 2 ? 'home' : 'work',
    filled: isOut ? 1 : phase(since, 0, 0.8), signedOut: isOut ? slide : n ? 1 - slide : 0, signIn: isOut ? phase(since, 0.05, 0.3) : 1,
  }), jolt * (isOut ? -0.012 : 0.012));
}

// 2. The same app twice; the two windows become the two squares of the icon.
const SPLIT = { back: [770, 585], front: [1150, 725], scale: 0.8 };
const LOGO = { x: 300, y: 215, size: 640 };
const squareRect = ({ x, y, size }, [sx, sy, side, r]) => [x + (sx * size) / 1024, y + (sy * size) / 1024, (side * size) / 1024, (side * size) / 1024, (r * size) / 1024];
function split(t) {
  const { say: from, hit, gather, logo } = cues.split;
  const title = (fill) => say(t, 'Or just open it twice.', MID, 240, 158, { from, out: gather - 0.15, fill, align: 'center' });
  if (t < hit + 0.7) { problem(t); title(color.ink); }
  squareWipe(slowDown(phase(t, hit, hit + 0.75)), MID, 655, () => { fillAll(mac.tileFill(0, HEIGHT)); title(color.white); });
  if (t < hit) return;
  const apart = spring(t - hit, 1.5, 0.6), p = smooth(phase(t, gather, logo - 0.05));
  const pop = 1 + kick(t - logo, 0.45) * 0.07;
  const { w, h } = mac.WINDOW, centre = [MID, 655];
  for (const [side, account, title] of [['back', 'work', 'ChatGPT'], ['front', 'home', 'ChatGPT 2']]) {
    const [x, y] = between(centre, SPLIT[side], apart), size = SPLIT.scale;
    const rect = between([x - (w * size) / 2, y - (h * size) / 2, w * size, h * size, 24 * size], squareRect(LOGO, mac.ICON[side]), p);
    if (p > 0 && p < 1) fillBox(color.white, ...rect);
    if (p < 0.4) mac.appWindow(rect[0] + rect[2] / 2, rect[1] + rect[3] / 2, rect[2] / w, {
      app: 'ChatGPT', title, account, filled: side === 'back' ? 1 : phase(t, hit, hit + 0.9), shade: 1 - p * 2.5,
    });
    if (p > 0 && p < 1) faded(phase(p, 0.02, 0.38), () => fillBox(side === 'back' ? '#8D85F3' : mac.front(rect[1], rect[3]), ...rect));
  }
  if (p >= 1) logoSquares(LOGO, [0, HEIGHT], pop);
  say(t, 'Twin', 870, 648, 330, { from: logo, fill: color.white });
}
/** `tile` is the top and the height of the violet area behind the squares; the gap between them has its colour. */
function logoSquares({ x, y, size }, [top, height], pop = 1) {
  const scale = 1024 / size;
  at(x + size / 2, y + size / 2, pop, () => at(-size / 2, -size / 2, 1 / scale, () => mac.twinSquares(mac.tileFill((top - y) * scale, height * scale))));
}

// 3. Twin's list in the menu bar makes the copy.
const mb = cues.menuBar;
const listView = [994, 197.5, 2.05], dialogView = [566, 405, 2], fullView = [720, 405, 1], closerView = [720, 405 / 1.05, 1.05];
/** Mixes the visible width, not the zoom, so that the menu bar stays at the top edge. */
const camera = (t) => { const [x, y, span] = track(t, cameraPath); return [x, y, 1 / span]; };
const cameraPath = [[mb.land, fullView], [mb.openList + 0.15, listView], [mb.pick, listView], [mb.dialog + 0.2, dialogView],
  [mb.makeCopy + 0.04, dialogView], [mb.listAgain + 0.17, listView], [mb.openCopy + 0.05, listView], [mb.windows + 0.5, fullView], [cues.keys.start + 0.6, closerView]].map(([time, [x, y, zoom]]) => [time, [x, y, 1 / zoom]]);
const pointsToPixels = WIDTH / mac.SCREEN.w;
const toPicture = ([cx, cy, zoom], x, y) => [MID + (x - cx) * zoom * pointsToPixels, HEIGHT / 2 + (y - cy) * zoom * pointsToPixels];
const LIST_AT = [mac.TRAY.x + mac.TRAY.size / 2 - mac.LIST.w / 2, 30];
const DIALOG_AT = [(mac.SCREEN.w - mac.DIALOG.w) / 2, (mac.SCREEN.h - mac.DIALOG.h) / 2];
const DESK = { work: [385, 505], home: [1055, 505], scale: 0.73 };
/** A new copy adds two rows: Twin lists an app when it has a copy. */
function listRows(t) {
  const isNew = t >= mb.newRows - 0.01, grow = clamp(spring(t - mb.newRows, 2.2, 0.8), 0, 1), flash = 0.85 * (1 - phase(t, mb.newRows + 0.12, mb.newRows + 0.6));
  return [
    { header: 'Desktop Apps' },
    { icon: 'ChatGPT', name: 'ChatGPT', running: true, keys: '⌃⌥1' },
    { icon: 'ChatGPT', name: 'ChatGPT 2', running: true, keys: '⌃⌥2' },
    ...(isNew ? [{ icon: 'Claude', name: 'Claude', running: true, keys: '⌃⌥3', grow },
      { icon: 'Claude', name: 'Claude 2', running: t > mb.openCopy, keys: '⌃⌥4', grow, flash }] : []),
    { header: 'Terminal' },
    { tool: true, name: 'Claude Code 2', running: false },
    { header: 'Web Profiles' },
    { person: '#0A84FF', name: 'Gemini · Work' },
    { person: '#BF5AF2', name: 'Gemini · Home' },
  ];
}
function menuBar(t) {
  const view = camera(t), rows = listRows(t);
  const inList = (name, list = rows) => mac.rowPoint(list, name).map((v, i) => v + LIST_AT[i]);
  const isListOpen = (t >= mb.openList && t < mb.pick + 0.08) || (t >= mb.listAgain + 0.1 && t < mb.openCopy + 0.1);
  const plus = inList('+', listRows(mb.plus)), copyRow = inList('Claude 2', listRows(mb.openCopy));
  const menuAt = [plus[0] - 12, plus[1] + 15], makeAt = mac.DIALOG.make.map((v, i) => v + DIALOG_AT[i]);
  const tray = [mac.TRAY.x + 10, 15];

  at(MID, HEIGHT / 2, view[2] * pointsToPixels, () => {
    kit.ctx.translate(-view[0], -view[1]);
    mac.wallpaper();
    for (const [name, account, x, y, from] of [['Claude', 'work', ...DESK.work, mb.windows], ['Claude 2', 'home', ...DESK.home, mb.windows + 0.2]]) {
      const come = spring(t - from, 1.7, 0.72);
      if (come > 0) faded(come * 6, () => mac.appWindow(x, y + (1 - come) * 130, DESK.scale * mix(0.8, 1, come), { app: 'Claude', title: name, account, filled: phase(t, from + 0.1, from + 1) }));
    }
    mac.menuBar(spring(t - mb.start - 0.1, 2, 0.9), { isOpen: isListOpen, glyph: phase(t, mb.land - 0.04, mb.land + 0.06) });
    if (isListOpen) {
      const from = t < mb.pick + 0.1 ? mb.openList : mb.listAgain + 0.1;
      const pointed = t < mb.listAgain ? (t > mb.plus - 0.2 ? '+' : t > mb.openList + 0.35 && t < mb.plus - 0.42 ? 'ChatGPT 2' : '') : t > mb.openCopy - 0.35 ? 'Claude 2' : '';
      mac.list(...LIST_AT, rows, { pointed, open: slowDown(phase(t, from, from + 0.2)) });
    }
    if (t >= mb.plus && t < mb.pick + 0.08) mac.newMenu(...menuAt, t > mb.pick - 0.28 ? 0 : -1, phase(t, mb.plus, mb.plus + 0.08));
    if (t >= mb.dialog - 0.08 && t < mb.makeCopy + 0.22) {
      const gone = phase(t, mb.makeCopy + 0.08, mb.makeCopy + 0.22);
      mac.copyDialog(...DIALOG_AT, 'Claude', { open: slowDown(phase(t, mb.dialog - 0.08, mb.dialog + 0.2)) * (1 - gone), pressed: kick(t - mb.makeCopy, 0.25) });
    }
    if (t < mb.windows + 0.6) {
      const [x, y] = track(t, [[mb.land, [1010, 300]], [mb.openList - 0.04, tray], [mb.openList + 0.2, tray], [mb.openList + 0.62, inList('ChatGPT 2', listRows(mb.plus)).map((v, i) => v + (i ? 3 : 60))],
        [mb.plus - 0.42, inList('ChatGPT 2', listRows(mb.plus)).map((v, i) => v + (i ? 5 : 58))], [mb.plus - 0.06, plus], [mb.plus + 0.12, plus], [mb.pick - 0.1, [menuAt[0] + 62, menuAt[1] + 18]],
        [mb.pick + 0.05, [menuAt[0] + 62, menuAt[1] + 18]], [mb.makeCopy - 0.2, makeAt], [mb.makeCopy + 0.05, makeAt], [mb.listAgain + 0.08, tray], [mb.newRows, tray], [mb.openCopy - 0.12, copyRow]]);
      const press = Math.max(...[mb.openList, mb.plus, mb.pick, mb.makeCopy, mb.listAgain + 0.1, mb.openCopy].map((time) => kick(t - time + 0.03, 0.3)));
      faded(phase(t, mb.land, mb.land + 0.1) * (1 - phase(t, mb.windows + 0.3, mb.windows + 0.5)), () => mac.pointer(x, y, press));
    }
  });
  say(t, 'Lives in your\nmenu bar.', 110, 500, 136, { from: mb.openList, out: mb.pick - 0.4 });
  say(t, 'Pick an app.\nMake a copy.', 110, 510, 110, { from: mb.dialog, out: mb.makeCopy - 0.3 });
  say(t, 'Now there\nare two.', 110, 500, 136, { from: mb.newRows, out: mb.openCopy });
  say(t, 'Two logins. Side by side.', MID, 240, 132, { from: mb.say, align: 'center' });
  if (t < mb.land + 0.06) landInMenuBar(t, view);
}
/** The whole picture is the icon's tile. It shrinks and lands in the menu bar. */
function landInMenuBar(t, view) {
  const p = smooth(phase(t, mb.start, mb.land)), [x, y] = toPicture(view, mac.TRAY.x - 1.5, 2.5), size = 22 * view[2] * pointsToPixels;
  const icon = { x: mix(LOGO.x, x, p), y: mix(LOGO.y, y, p), size: mix(LOGO.size, size, p) };
  const tile = between([0, 0, WIDTH, HEIGHT, 0], squareRect(icon, mac.ICON.tile), slowDown(phase(p, 0, 0.9)));
  faded(1 - phase(t, mb.land - 0.02, mb.land + 0.06), () => {
    shadowed('rgba(10,8,40,0.5)', 60, 20, () => fillBox(mac.tileFill(tile[1], tile[3]), ...tile));
    logoSquares(icon, [tile[1], tile[3]]);
    faded(1 - phase(p, 0, 0.12), () => at(-500 * p, 0, 1, () => { font(330); write('Twin', 870, 648, color.white); }));
  });
}

// 4. The shortcuts bring each copy to the front.
const deck = { 1: ['ChatGPT', 'ChatGPT', 'work'], 2: ['ChatGPT', 'ChatGPT 2', 'home'], 3: ['Claude', 'Claude', 'work'], 4: ['Claude', 'Claude 2', 'home'] };
function keys(t) {
  const { start, presses } = cues.keys;
  if (t < start + 0.6) menuBar(t);
  squareWipe(slowDown(phase(t, start, start + 0.6)), DESK.home[0] * pointsToPixels, DESK.home[1] * pointsToPixels, () => {
    fillAll(vertical(0, HEIGHT, '#FFD98A', color.amber));
    // The deck of windows
    let before = [1, 2, 3, 4], after = before, last = start;
    for (const [time, digit] of presses) if (t >= time) [before, after, last] = [after, [digit, ...after.filter((d) => d !== digit)], time];
    const p = spring(t - last, 2.6, 0.75), come = spring(t - start - 0.1, 1.5, 0.75);
    const isSwapped = p > 0.45, order = isSwapped ? after : before;
    for (const digit of [...order].reverse()) {
      const rank = mix(before.indexOf(digit), after.indexOf(digit), p), [app, title, account] = deck[digit];
      const lift = digit === after[0] && before[0] !== digit ? Math.sin(Math.PI * clamp(p)) * 230 : 0;
      mac.appWindow(1350 + rank * 40, 640 - rank * 58 - lift + (1 - come) * (700 + rank * 200), 0.92 * (1 - rank * 0.055), { app, title, account, shade: 0.7 });
    }
    // The keys
    const held = smooth(phase(t, presses[0][0] - 0.3, presses[0][0] - 0.15)), n = passed(t, presses.map(([time]) => time));
    const digit = n ? presses[n - 1][1] : presses[0][1], hit = n ? kick(t - presses[n - 1][0], 0.32) : 0;
    [['⌃', held], ['⌥', held], [String(digit), hit]].forEach(([label, down], i) => key(120 + i * 232, 640 + (1 - spring(t - start - 0.35 - i * 0.08, 1.8, 0.7)) * 700, label, down));
    say(t, 'Switch with\na key.', 116, 270, 150, { from: start + 0.2, fill: color.ink });
  });
}
function key(x, y, label, down) {
  const size = 208, depth = 22, press = down * 17;
  shadowed('rgba(120,60,0,0.35)', 40, 24 - press, () => fillBox('#D9D3F2', x, y + depth, size, size, 46));
  fillBox('#FFFFFF', x, y + press, size, size, 46);
  font(104, 600);
  kit.ctx.letterSpacing = '0px';
  write(label, x + size / 2, y + press + size / 2 + (label === '⌃' ? 58 : 37), color.ink, 'center');
}

// 5. Any command gets a "-2".
const TYPE = { size: 250, x: 1425, y: 590 };
const GAP = '#15132F';  // the background, as the gap between the icon's squares
function terminal(t) {
  const { type, twin, rolls, any } = cues.terminal, { size, x, y } = TYPE, { ctx } = kit;
  fillAll(vertical(0, HEIGHT, '#1A1840', '#100E26'));
  const names = [['claude', type], ...rolls, ['yours', any]].map(([a, b]) => (typeof a === 'string' ? [a, b] : [b, a]));
  const n = passed(t, names.map(([, time]) => time)), mono = () => font(size, 700, 'Mono');
  mono();
  const cell = ctx.measureText('0').width;
  const typed = names[0][0].slice(0, clamp(Math.floor((t - type) / 0.085) + 1, 0, 6)), isTwin = t >= twin;
  const apart = spring(t - twin, 1.8, 0.55), offset = 30 * apart, p = n > 1 ? spring(t - names[n - 1][1], 2.6, 0.85) : 1;
  const name = n > 1 ? names[n - 1][0] : typed, old = n > 1 ? names[n - 2][0] : '';
  const start = mix(x - (old.length || 6) * cell, x - (n > 1 ? name.length : 6) * cell, clamp(p));
  // The prompt
  faded(0.4, () => write('$', start - cell * 1.35, y, color.white));
  const word = (draw) => clipBox(-200, y - size * 0.92, WIDTH + 400, size * 1.26, 0, () => {
    if (n > 1) { draw(old, x - old.length * cell, y - p * size * 1.3); draw(name, x - name.length * cell, y + (1 - p) * size * 1.3); } else draw(name, x - 6 * cell, y);
  });
  if (isTwin) at(-offset, -offset, 1, () => word((text, left, base) => outline(text, left, base, 'rgba(255,255,255,0.75)', 5)));
  const gold = vertical(y - size * 0.72, y, color.honey, color.amber);
  word((text, left, base) => {
    if (isTwin) outline(text, left, base, GAP, 26);
    write(text, left, base, isTwin ? gold : color.white);
  });
  if (isTwin) at(x + cell, y - size * 0.3, mix(1.7, 1, clamp(spring(t - twin, 2.6, 0.7), 0, 1.1)), () => {
    const own = vertical(-size * 0.42, size * 0.3, color.honey, color.amber);
    outline('-2', -cell, size * 0.3, GAP, 26);
    write('-2', -cell, size * 0.3, own);
  });
  // The caret does not blink while someone types
  const caret = isTwin ? x + cell * 2.1 : x - 6 * cell + typed.length * cell + 12;
  const isShown = isTwin ? t > twin + 0.4 && Math.floor((t - twin) * 3) % 2 === 1 : t < type + 0.6 || Math.floor((t - type) * 3) % 2 === 0;
  if (isShown) fillBox(isTwin ? color.gold : color.white, caret, y - size * 0.76, 18, size * 0.88, 5);
  say(t, 'Terminal tools too.', 190, 890, 104, { from: twin + 0.1, out: any - 0.12 });
  say(t, 'Any command. Its own login.', 190, 890, 104, { from: any + 0.12 });
}

// 6. Two accounts, nothing shared; then the two halves become the icon.
const END = { x: 725, y: 120, size: 470 };
function apart(t) {
  const { start, login, data, gather } = cues.apart, end = cues.end.start;
  if (t < start + 0.4) terminal(t); else lilac();
  const slam = slowDown(phase(t, start, start + 0.36)), p = smooth(phase(t, gather, end - 0.02));
  const tile = spring(t - gather - 0.45, 2, 0.75);
  if (tile > 0) {
    const [x, y, side, , r] = squareRect(END, mac.ICON.tile);
    at(x + side / 2, y + side / 2, tile, () => fillBox(mac.tileFill(-side / 2, side), -side / 2, -side / 2, side, side, r));
  }
  for (const [side, sign, account, title, on] of [['back', -1, 'work', 'Claude', color.white], ['front', 1, 'home', 'Claude 2', color.ink]]) {
    const left = side === 'back' ? 0 : MID, rect = between([left, 0, MID, HEIGHT, 0], squareRect(END, mac.ICON[side]), p);
    at(sign * (1 - slam) * MID, 0, 1, () => {
      fillBox(side === 'back' ? vertical(rect[1], rect[1] + rect[3], '#4540D2', '#23217F') : vertical(rect[1], rect[1] + rect[3], '#FFDC90', color.amber), ...rect);
      if (p > 0.02) return;
      const x = left + MID / 2, out = gather - 0.2;
      say(t, title === 'Claude' ? 'Work' : 'Home', x, 250, 170, { from: start + 0.12, out: login - 0.16, fill: on, align: 'center' });
      say(t, 'Own login.', x, 250, 150, { from: login, out: data - 0.16, fill: on, align: 'center' });
      say(t, 'Own data.', x, 250, 150, { from: data, out: out - 0.05, fill: on, align: 'center' });
      const come = spring(t - start - 0.15, 1.6, 0.75), go = speedUp(phase(t, out, gather + 0.05));
      const isAsking = t >= login - 0.1 && t < data;
      mac.appWindow(x, 690 + (1 - come) * 800 + go * 900, 0.9, {
        app: 'Claude', title, account, filled: t < login ? phase(t, start + 0.3, start + 1) : phase(t, data - 0.1, data + 0.8),
        signedOut: isAsking ? slowDown(phase(t, login - 0.1, login + 0.12)) * (1 - slowDown(phase(t, data - 0.2, data))) : 0,
        signIn: phase(t, login + 0.15, login + 0.6), pressed: kick(t - data + 0.25, 0.3),
      });
    });
  }
}
function end(t) {
  const { start, name, line } = cues.end;
  lilac();
  const pop = 1 + kick(t - start, 0.5) * 0.08, { x, y, size } = END;
  at(x + size / 2, y + size / 2, pop, () => mac.twinIcon(-size / 2, -size / 2, size));
  say(t, 'Twin', MID, 790, 230, { from: name, fill: color.ink, align: 'center' });
  say(t, 'One Mac. All your accounts.', MID, 912, 68, { from: line, fill: '#5A55A8', align: 'center' });
}

const scenes = [[cues.end.start, end], [cues.apart.start, apart], [cues.terminal.start, terminal], [cues.keys.start, keys], [cues.menuBar.start, menuBar], [cues.split.start, split], [0, problem]];
/** Draws the picture at time t, in seconds. */
const draw = (t) => scenes.find(([from]) => t >= from)[1](t);

module.exports = { draw };
