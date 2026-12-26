// Drawing helpers for a 1920 x 1080 picture. No scene and no Twin knowledge here, except the brand colours.
'use strict';
const { sin, cos, PI, exp, sqrt, min, max, hypot } = Math;

const color = {
  ink: '#14122F', night: '#1B1950', deep: '#2A2A9E', indigo: '#3B37C9', violet: '#6A5CF5',
  lilac: '#E4E1FB', amber: '#FFB45C', honey: '#FFE08A', gold: '#FFC871', white: '#FFFFFF',
};
const WIDTH = 1920, HEIGHT = 1080;

let ctx;
const use = (context) => { ctx = context; };

// Numbers and time
const clamp = (v, a = 0, b = 1) => min(b, max(a, v));
const mix = (a, b, p) => a + (b - a) * p;
const phase = (t, from, to) => clamp((t - from) / (to - from));
const smooth = (p) => p * p * p * (p * (6 * p - 15) + 10);
const slowDown = (p) => 1 - (1 - p) ** 4;
const speedUp = (p) => p ** 3;
/** 0 before the start, then to 1 with a small overshoot. `speed` is in swings per second. */
function spring(t, speed = 2, damping = 0.7) {
  if (t <= 0) return 0;
  const w = 2 * PI * speed, d = w * sqrt(1 - damping * damping);
  return 1 - exp(-damping * w * t) * (cos(d * t) + (damping * w / d) * sin(d * t));
}
/** 1 at the start, then to 0. */
const kick = (t, seconds) => (t < 0 ? 0 : exp(-t * 4 / seconds));
/** The value at time t from [time, value] pairs; values are numbers or arrays of numbers. */
function track(t, points, ease = smooth) {
  if (t <= points[0][0]) return points[0][1];
  for (let i = 1; i < points.length; i++) {
    const [end, to] = points[i], [start, from] = points[i - 1];
    if (t < end) {
      const p = ease(phase(t, start, end));
      return Array.isArray(to) ? to.map((v, k) => mix(from[k], v, p)) : mix(from, to, p);
    }
  }
  return points.at(-1)[1];
}

// Shapes
function at(x, y, scale, draw, turn = 0) {
  ctx.save();
  ctx.translate(x, y);
  if (turn) ctx.rotate(turn);
  if (scale !== 1) ctx.scale(scale, scale);
  draw();
  ctx.restore();
}
function faded(alpha, draw) {
  if (alpha <= 0.002) return;
  ctx.save();
  ctx.globalAlpha *= clamp(alpha);
  draw();
  ctx.restore();
}
function box(x, y, w, h, r = 0) {
  ctx.beginPath();
  ctx.roundRect(x, y, max(w, 0), max(h, 0), max(0, min(r, w / 2, h / 2)));  // a shape that opens starts below zero
}
function fillBox(fill, x, y, w, h, r = 0) { box(x, y, w, h, r); ctx.fillStyle = fill; ctx.fill(); }
function strokeBox(stroke, line, x, y, w, h, r = 0) { box(x, y, w, h, r); ctx.strokeStyle = stroke; ctx.lineWidth = line; ctx.stroke(); }
function clipBox(x, y, w, h, r, draw) { ctx.save(); box(x, y, w, h, r); ctx.clip(); draw(); ctx.restore(); }
function fillAll(fill) { ctx.fillStyle = fill; ctx.fillRect(0, 0, WIDTH, HEIGHT); }
function vertical(y0, y1, ...stops) {
  const g = ctx.createLinearGradient(0, y0, 0, y1);
  stops.forEach((c, i) => g.addColorStop(stops.length === 1 ? 0 : i / (stops.length - 1), c));
  return g;
}
/** Canvas shadows ignore the transform, so the size is scaled here. */
function shadowed(tint, blur, dy, draw) {
  const scale = hypot(ctx.getTransform().a, ctx.getTransform().b);
  ctx.save();
  ctx.shadowColor = tint;
  ctx.shadowBlur = blur * scale;
  ctx.shadowOffsetY = dy * scale;
  draw();
  ctx.restore();
}
/** A rounded square, the shape of the icon, grows from a point until it covers the picture. */
function squareWipe(p, x, y, draw) {
  if (p <= 0) return;
  if (p >= 1) return draw();
  const far = max(x, WIDTH - x, y, HEIGHT - y) * 2.6, side = far * p;
  clipBox(x - side / 2, y - side / 2, side, side, side * 0.25, draw);
}

// Text
function font(size, weight = 800, family = 'SF', spacing = family === 'SF' && size > 30 ? -0.036 : 0) {
  ctx.font = `${weight} ${size}px ${family}`;
  ctx.letterSpacing = `${spacing * size}px`;
}
function write(text, x, y, fill, align = 'left') {
  ctx.textAlign = align;
  ctx.fillStyle = fill;
  ctx.fillText(text, x, y);
}
function outline(text, x, y, stroke, line) {
  ctx.textAlign = 'left';
  ctx.lineJoin = 'round';
  ctx.strokeStyle = stroke;
  ctx.lineWidth = line;
  ctx.strokeText(text, x, y);
}
function wrap(text, width) {
  const lines = [''];
  for (const word of text.split(' ')) {
    const next = lines.at(-1) ? `${lines.at(-1)} ${word}` : word;
    if (ctx.measureText(next).width > width && lines.at(-1)) lines.push(word); else lines[lines.length - 1] = next;
  }
  return lines;
}
const NEVER = 1e6;  // not Infinity: the exit phase would be NaN
/** A headline. Its words rise into their lines one after the other, and leave upwards at `out`. */
function say(t, text, x, y, size, { from, out = NEVER, fill = color.white, align = 'left', gap = 0.06, leading = 1.04 }) {
  if (t < from || t > out + 0.5) return;
  font(size);
  let order = 0;
  text.split('\n').forEach((line, row) => {
    const words = line.split(' '), space = ctx.measureText(' ').width;
    const widths = words.map((word) => ctx.measureText(word).width);
    const total = widths.reduce((a, b) => a + b, 0) + space * (words.length - 1);
    const base = y + row * size * leading;
    let left = align === 'center' ? x - total / 2 : x;
    words.forEach((word, i) => {
      const come = spring(t - from - order * gap, 1.9, 0.82), go = speedUp(phase(t, out + order * 0.02, out + 0.28 + order * 0.02));
      ctx.save();
      ctx.beginPath();
      ctx.rect(left - size * 0.1, base - size * 0.98, widths[i] + size * 0.2, size * 1.26);
      ctx.clip();
      if (come > 0 && go < 1) write(word, left, base + (1 - come) * size * 1.25 - go * size * 1.25, fill);
      ctx.restore();
      left += widths[i] + space;
      order++;
    });
  });
}

module.exports = {
  color, WIDTH, HEIGHT, use, clamp, mix, phase, smooth, slowDown, speedUp, spring, kick, track,
  at, faded, box, fillBox, strokeBox, clipBox, fillAll, vertical, shadowed, squareWipe, font, write, outline, wrap, say,
  get ctx() { return ctx; },
};
