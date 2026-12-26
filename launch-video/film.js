// Draws the film. Pictures for a look:  node film.js stills 1.2 5.3     (writes work/still-<time>.png)
//                 Frames for the video: node film.js frames 0 100      (raw RGBA to standard output)
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { once } = require('node:events');
const { createCanvas, GlobalFonts } = require('@napi-rs/canvas');
const { fps } = require('./cues.json');
const kit = require('./kit');
const mac = require('./mac');
const { draw } = require('./scenes');

GlobalFonts.registerFromPath('/System/Library/Fonts/SFNS.ttf', 'SF');
GlobalFonts.registerFromPath('/System/Library/Fonts/SFNSMono.ttf', 'Mono');
const canvas = createCanvas(kit.WIDTH, kit.HEIGHT), ctx = canvas.getContext('2d');
kit.use(ctx);

/** Very light grain, so that the video does not show steps in the gradients. */
const grain = createCanvas(256, 256);
{
  const g = grain.getContext('2d'), image = g.createImageData(256, 256);
  let seed = 7;
  for (let i = 0; i < image.data.length; i += 4) {
    seed = (seed * 16807) % 2147483647;
    image.data.fill(seed & 1 ? 255 : 0, i, i + 3);
    image.data[i + 3] = (seed >> 8) % 7;
  }
  g.putImageData(image, 0, 0);
}
function paint(t) {
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.globalAlpha = 1;
  draw(t);
  ctx.fillStyle = ctx.createPattern(grain, 'repeat');
  ctx.fillRect(0, 0, kit.WIDTH, kit.HEIGHT);
}

(async () => {
  await mac.load();
  const [mode, ...values] = process.argv.slice(2);
  if (mode === 'stills') {
    fs.mkdirSync(path.join(__dirname, 'work'), { recursive: true });
    for (const t of values.map(Number)) {
      const began = performance.now();
      paint(t);
      fs.writeFileSync(path.join(__dirname, 'work', `still-${t.toFixed(2).padStart(5, '0')}.png`), canvas.toBuffer('image/png'));
      console.log(t, `${Math.round(performance.now() - began)} ms`);
    }
  } else if (mode === 'frames') {
    for (let frame = Number(values[0]); frame < Number(values[1]); frame++) {
      paint(frame / fps);
      if (!process.stdout.write(Buffer.from(ctx.getImageData(0, 0, kit.WIDTH, kit.HEIGHT).data.buffer))) await once(process.stdout, 'drain');
    }
  } else throw new Error('Use: node film.js stills <seconds…> | frames <first> <end>');
})();
