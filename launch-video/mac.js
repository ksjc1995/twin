// The Mac in the film: app windows, the menu bar, Twin's list and dialog, the pointer.
// Sizes and words of the list and the dialog come from ../Sources (TrayList, TrayRow, NewCopyForm), in points.
'use strict';
const path = require('node:path');
const { loadImage, createCanvas } = require('@napi-rs/canvas');
const kit = require('./kit');
const { color, mix, clamp, spring, at, faded, fillBox, strokeBox, clipBox, vertical, shadowed, font, write, wrap } = kit;

const pictures = {};
async function load() {
  const names = ['ChatGPT', 'Claude', 'terminal', 'plus', 'gearshape', 'person.fill', 'apple.logo', 'wifi', 'battery.100', 'switch.2', 'magnifyingglass', 'chevron.up.chevron.down'];
  for (const name of names) pictures[name] = await loadImage(path.join(__dirname, 'icons', `${name}.png`));
}
const tints = new Map();
/** A system symbol in one colour. The files are white. */
function symbol(name, x, y, size, tint = color.white) {
  const key = name + tint;
  if (!tints.has(key)) {
    const c = createCanvas(512, 512), g = c.getContext('2d');
    g.drawImage(pictures[name], 0, 0, 512, 512);
    g.globalCompositeOperation = 'source-in';
    g.fillStyle = tint;
    g.fillRect(0, 0, 512, 512);
    tints.set(key, c);
  }
  picture(tints.get(key), x, y, size);
}
function picture(image, x, y, size) {
  kit.ctx.imageSmoothingQuality = 'high';
  kit.ctx.drawImage(typeof image === 'string' ? pictures[image] : image, x, y, size, size);
}

// The two squares of Twin's icon, in the icon's own 1024 space (../make-icon.swift, y turned down).
const ICON = { tile: [100, 100, 824, 185], back: [254, 254, 368, 92], front: [402, 402, 368, 92], gap: [366, 366, 440, 128], line: 36 };
const front = (y, h) => vertical(y, y + h, color.honey, color.amber);
const tileFill = (y, h) => vertical(y, y + h, color.violet, color.deep);
function twinIcon(x, y, size) {
  at(x, y, size / 1024, () => {
    const [tx, ty, side, r] = ICON.tile;
    shadowed('rgba(20,18,47,0.35)', 60, 26, () => fillBox(tileFill(ty, side), tx, ty, side, side, r));
    twinSquares(tileFill(ty, side));
  });
}
/** The outline square behind the solid one. `gap` is the colour between them. */
function twinSquares(gap) {
  const [bx, by, side, r] = ICON.back, [fx, fy] = ICON.front, [gx, gy, gapSide, gapR] = ICON.gap;
  fillBox('rgba(255,255,255,0.22)', bx, by, side, side, r);
  strokeBox('rgba(255,255,255,0.92)', ICON.line, bx, by, side, side, r);
  fillBox(gap, gx, gy, gapSide, gapSide, gapR);
  fillBox(front(fy, side), fx, fy, side, side, r);
}
/** The menu bar icon (../Sources/TrayIcon.swift): one colour, 18 points. */
function trayGlyph(x, y, size, tint = color.white) {
  const { ctx } = kit;
  at(x, y, size / 18, () => {
    ctx.save();
    ctx.beginPath();
    ctx.rect(-2, -2, 22, 22);
    ctx.roundRect(5, 4.5, 12.5, 12.5, 4);
    ctx.clip('evenodd');
    strokeBox(tint, 1.5, 2.25, 2.25, 9, 9, 2.5);
    ctx.restore();
    fillBox(tint, 6.5, 6, 9.5, 9.5, 2.5);
  });
}

// App windows. The account is the colour: Work is violet, Home is amber.
const accounts = {
  work: { name: 'Work', main: color.violet, on: color.white, soft: '#ECEAFE', lines: [0.62, 0.8, 0.46, 0.7, 0.54], talk: [0.44, 0.78, 0.6, 0.34, 0.7, 0.5] },
  home: { name: 'Home', main: color.gold, on: color.ink, soft: '#FFF3DC', lines: [0.74, 0.5, 0.66, 0.42, 0.78], talk: [0.3, 0.66, 0.74, 0.52, 0.42, 0.62] },
};
const WINDOW = { w: 860, h: 580 };
/**
 * One app window, 860 x 580, drawn from its centre. `filled` (0 to 1) grows its content.
 * `signedOut` (0 to 1) covers it with the sign-in page.
 */
function appWindow(x, y, scale, { app, title = app, account, filled = 1, signedOut = 0, pressed = 0, signIn = 0, shade = 1 }) {
  const { w, h } = WINDOW, who = accounts[account], { ctx } = kit;
  at(x, y, scale, () => {
    ctx.translate(-w / 2, -h / 2);
    shadowed(`rgba(20,18,47,${0.34 * shade})`, 70, 30, () => fillBox('#FFFFFF', 0, 0, w, h, 24));
    clipBox(0, 0, w, h, 24, () => {
      // Side bar in the colour of the account
      fillBox(who.main, 0, 0, 238, h);
      who.lines.forEach((part, i) => {
        const grow = spring(filled * 1.6 - i * 0.1, 1.4, 0.8);
        faded(i === 0 ? 0.95 : 0.42, () => fillBox(who.on, 28, 170 + i * 44, 180 * part * clamp(grow, 0, 1.1), 14, 7));
      });
      fillBox(who.on, 28, h - 72, 40, 40, 20);
      symbol('person.fill', 37, h - 63, 22, who.main);
      font(23, 700);
      write(who.name, 82, h - 44, who.on);
      // Title
      picture(app, 274, 24, 50);
      font(27, 700);
      write(title, 336, 58, color.ink);
      // Talk
      who.talk.forEach((part, i) => {
        const grow = clamp(spring(filled * 1.8 - 0.1 - i * 0.12, 1.6, 0.85), 0, 1.05);
        if (grow <= 0.01) return;
        const mine = i % 3 === 0, width = 420 * part * grow + 40;
        fillBox(mine ? who.main : who.soft, mine ? w - 36 - width : 274, 112 + i * 60, width, 44, 22);
      });
      strokeBox('#DAD7EE', 2.5, 274, h - 88, w - 310, 54, 27);
      fillBox(who.main, w - 82, h - 81, 40, 40, 20);
      if (signedOut > 0) signInPage(signedOut, { app, pressed, signIn });
      ['#FF5F57', '#FEBC2E', '#28C840'].forEach((c, i) => fillBox(c, 26 + i * 30, 26, 18, 18, 9));
    });
    strokeBox('rgba(20,18,47,0.12)', 1.5, 0, 0, w, h, 24);
  });
}
function signInPage(p, { app, pressed, signIn }) {
  const { w, h } = WINDOW, y = (1 - p) * h;
  fillBox('#F6F5FC', 0, y, w, h);
  picture(app, w / 2 - 55, y + 116, 110);
  strokeBox('#CFCBEA', 2.5, w / 2 - 170, y + 270, 340, 58, 16);
  for (let i = 0; i < Math.floor(signIn * 9); i++) fillBox(color.ink, w / 2 - 144 + i * 24, y + 293, 12, 12, 6);
  at(w / 2, y + 379, 1 - pressed * 0.06, () => {
    fillBox(color.ink, -170, -29, 340, 58, 16);
    font(25, 700);
    write('Sign in', 0, 9, color.white, 'center');
  });
}

// The desktop, 1440 x 810 points
const SCREEN = { w: 1440, h: 810, bar: 26 };
const TRAY = { x: 1146, size: 18 };  // left edge of Twin's icon in the menu bar
function wallpaper() {
  const { w, h } = SCREEN;
  fillBox(vertical(0, h, '#4A45DB', '#211F78'), 0, 0, w, h);
  // The icon's two squares, very large
  fillBox('rgba(255,255,255,0.07)', 250, 60, 620, 620, 150);
  strokeBox('rgba(255,255,255,0.10)', 3, 250, 60, 620, 620, 150);
  const glow = kit.ctx.createLinearGradient(560, 330, 1240, 1000);
  glow.addColorStop(0, '#FFB45C');
  glow.addColorStop(1, '#E9688E');
  faded(0.9, () => fillBox(glow, 560, 330, 700, 700, 168));
}
function menuBar(p, { isOpen = false, glyph = 1 } = {}) {
  const { w, bar } = SCREEN, y = (p - 1) * (bar + 4);
  fillBox('rgba(18,16,52,0.42)', 0, y, w, bar);
  symbol('apple.logo', 14, y + 5, 15);
  font(13, 700);
  write('Finder', 44, y + 17.5, color.white);
  font(13, 500);
  let x = 98;
  for (const word of ['File', 'Edit', 'View', 'Go', 'Window', 'Help']) {
    write(word, x, y + 17.5, color.white);
    x += kit.ctx.measureText(word).width + 20;
  }
  write('Sat 26 Dec  9:41', w - 14, y + 17.5, color.white, 'right');
  ['battery.100', 'wifi', 'magnifyingglass', 'switch.2'].forEach((name, i) => symbol(name, 1186 + i * 32, y + 5.5, 15));
  if (isOpen) fillBox('rgba(255,255,255,0.24)', TRAY.x - 7, y + 2, TRAY.size + 14, bar - 4, 6);
  faded(glyph, () => trayGlyph(TRAY.x, y + 4, TRAY.size));
}

// Twin's list
const LIST = { w: 228, margin: 6, header: 34, first: 22, row: 28, footer: 33 };
const secondary = 'rgba(235,235,245,0.6)', tertiary = 'rgba(235,235,245,0.32)';
/** `rows` are { header } or { icon | person | tool, name, running, keys, grow, flash }. `grow` opens a new row. */
function rowHeight(row, i) { return (row.header ? (i === 0 ? LIST.first : LIST.header) : LIST.row) * (row.grow ?? 1); }
function listSize(rows) {
  return { w: LIST.w, h: rows.reduce((sum, row, i) => sum + rowHeight(row, i), 0) + LIST.margin * 2 + LIST.footer };
}
/** The middle of a row, or of the "+" button, in list points. */
function rowPoint(rows, name) {
  let y = LIST.margin;
  for (let i = 0; i < rows.length; i++) {
    const h = rowHeight(rows[i], i);
    if (rows[i].name === name) return [92, y + h / 2];
    y += h;
  }
  return [23, listSize(rows).h - 16];
}
function list(x, y, rows, { pointed, open = 1 }) {
  const size = listSize(rows);
  faded(clamp(open * 1.6), () => at(x + size.w / 2, y, mix(0.94, 1, open), () => {
    kit.ctx.translate(-size.w / 2, 0);
    panel(size.w, size.h, 10);
    let top = LIST.margin;
    rows.forEach((row, i) => {
      const h = rowHeight(row, i);
      if (h > 0.5) clipBox(0, top, size.w, h, 0, () => (row.header ? header(row.header, top, h, i > 0) : listRow(row, top, h, row.name === pointed)));
      top += h;
    });
    const foot = size.h - LIST.footer;
    fillBox('rgba(255,255,255,0.14)', 13, foot, size.w - 26, 1);
    if (pointed === '+') fillBox('rgba(255,255,255,0.14)', 11, foot + 5, 24, 24, 6);
    symbol('plus', 16.5, foot + 10.5, 13, secondary);
    symbol('gearshape', size.w - 30, foot + 9.5, 15, secondary);
  }));
}
function panel(w, h, r) {
  shadowed('rgba(8,6,32,0.55)', 34, 14, () => fillBox('#3A3756', 0, 0, w, h, r));
  strokeBox('rgba(255,255,255,0.16)', 0.75, 0.4, 0.4, w - 0.8, h - 0.8, r);
}
function header(title, top, h, hasLine) {
  if (hasLine) fillBox('rgba(255,255,255,0.14)', 13, top + 6, LIST.w - 26, 1);
  font(11, 600);
  write(title, 13, top + h - 7.5, secondary);
}
function listRow(row, top, h, isPointed) {
  const y = top + h / 2;
  if (row.flash > 0) faded(row.flash, () => fillBox(color.gold, 6, top + 1, LIST.w - 12, h - 2, 6));
  if (isPointed) fillBox('rgba(255,255,255,0.13)', 6, top, LIST.w - 12, h, 6);
  if (row.running === true) fillBox('#32D74B', 13, y - 3.5, 7, 7, 3.5);
  if (row.running === false) strokeBox(tertiary, 1, 13.5, y - 3, 6, 6, 3);
  if (row.icon) picture(row.icon, 27, y - 10, 20);
  if (row.tool) symbol('terminal', 28, y - 9, 18, secondary);
  if (row.person) {
    fillBox(row.person, 28.5, y - 8.5, 17, 17, 8.5);
    symbol('person.fill', 32, y - 5.5, 10, '#3A3756');
  }
  font(13, 500);
  write(row.name, 53, y + 4.6, 'rgba(255,255,255,0.92)');
  font(11, 500);
  if (row.keys) write(row.keys, LIST.w - 15, y + 4, tertiary, 'right');
}
/** The menu below "+" (TrayList.showNewMenu). */
const NEW_MENU = ['Desktop Copy…', 'Terminal Copy…', 'Web Profile…'];
function newMenu(x, y, pointed, open) {
  faded(open, () => at(x, y, 1, () => {
    panel(150, NEW_MENU.length * 24 + 10, 9);
    NEW_MENU.forEach((name, i) => {
      if (i === pointed) fillBox('#3478F6', 5, 5 + i * 24, 140, 24, 5);
      font(13, 500);
      write(name, 15, 21.5 + i * 24, color.white);
    });
  }));
}
/** The dialog of NewCopyForm. */
const DIALOG = { w: 392, h: 330, make: [272, 296] };
function copyDialog(x, y, app, { open = 1, pressed = 0 }) {
  const { w, h } = DIALOG;
  faded(clamp(open * 1.5), () => at(x + w / 2, y + h / 2, mix(0.86, 1, open), () => {
    kit.ctx.translate(-w / 2, -h / 2);
    shadowed('rgba(8,6,32,0.55)', 50, 22, () => fillBox('#232232', 0, 0, w, h, 26));
    strokeBox('rgba(255,255,255,0.2)', 0.75, 0.4, 0.4, w - 0.8, h - 0.8, 26);
    twinIcon(16, 16, 64);
    font(13, 700);
    write('New Desktop Copy', 22, 108, color.white);
    font(13, 450);
    wrap('Makes a second copy of an app with its own login. It appears in your Applications folder as “<App> 2”.', w - 44)
      .forEach((line, i) => write(line, 22, 132 + i * 16, 'rgba(255,255,255,0.88)'));
    fillBox('#454459', 18, 178, w - 36, 28, 8);
    picture(app, 25, 183, 18);
    write(app, 49, 196.6, color.white);
    fillBox('#3478F6', w - 42, 182, 20, 20, 6);
    symbol('chevron.up.chevron.down', w - 38.5, 185.5, 13);
    font(11, 450);
    wrap('Own data folder, so the copy starts signed out. If it opens signed in as your normal account, this app keeps its login somewhere else.', w - 44)
      .slice(0, 3).forEach((line, i) => write(line, 22, 226 + i * 14, secondary));
    [['Cancel', '#3D3C50', 58], ['Make Copy', '#3478F6', 204]].forEach(([name, fill, left], i) => {
      at(left + 68, 296, 1 - (i ? pressed * 0.06 : 0), () => {
        fillBox(fill, -65, -14, 130, 28, 14);
        font(13, 500);
        write(name, 0, 4.6, color.white, 'center');
      });
    });
  }));
}

function pointer(x, y, pressed = 0, size = 1) {
  const { ctx } = kit;
  at(x, y, size * (1 - pressed * 0.14), () => {
    ctx.beginPath();
    [[0, 0], [0, 16.6], [3.9, 12.9], [6.5, 19], [9.2, 17.8], [6.6, 11.9], [11.9, 11.6]].forEach(([px, py], i) => (i ? ctx.lineTo(px, py) : ctx.moveTo(px, py)));
    ctx.closePath();
    ctx.lineJoin = 'round';
    shadowed('rgba(0,0,0,0.4)', 4, 1.5, () => { ctx.strokeStyle = color.white; ctx.lineWidth = 2.6; ctx.stroke(); });
    ctx.fillStyle = '#0B0A1C';
    ctx.fill();
  });
}

module.exports = {
  load, picture, ICON, twinIcon, twinSquares, tileFill, front, trayGlyph, accounts, WINDOW, appWindow,
  SCREEN, TRAY, wallpaper, menuBar, LIST, listSize, rowPoint, list, newMenu, DIALOG, copyDialog, pointer,
};
