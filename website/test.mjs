// E2E test of the website, in Chrome's engine and in Safari's. Usage: node website/test.mjs [address]
// Without an address it serves build/website with Cloudflare's local server. With one it checks the live site.
//
// Ways the website can fail:
//  1. Another project is served or deployed in its place (it happened with a borrowed wrangler).
//  2. The security headers are missing, or they block a part of the page.
//  3. A file is missing, or a script stops with an error.
//  4. The page scrolls sideways on some width.
//  5. "Make a copy" does not add a window and a row, does not stop at four, or keeps the old app's windows.
//  6. A number key does not bring its window to the front, or it does so while the visitor types a name.
//  7. The search hides the app that the visitor typed, or says nothing about an unknown app.
//  8. The support list differs from README.md.
//  9. The download link leaves the site's address, opens a GitHub page, or gives another file than the packed Twin.dmg.
//     The test reads GitHub's checksum and does not download, because GitHub counts each download.
// 10. The film does not play, or it loads before the visitor asks for it. Safari needs a server that sends parts of it.
// 11. The page moves by itself although the visitor asked for less motion.
// 12. A link that is shared in a chat shows no picture.
// 13. A wrong address answers "200 OK" with the home page, so search engines find endless copies of it.
// 14. robots.txt, sitemap.xml, llms.txt or index.md is missing, is a web page, names another address, or a browser agent may not read it.
// 15. The head has no search text or the wrong address, or its data for machines is broken, old or invents ratings.
// 16. A link on the page or in the files for agents leads nowhere.
// 17. The Markdown page lacks an app from the support list.
// 18. Google asks for its ownership file and gets a redirect or another page.
// 19. The security header blocks Cloudflare's visit counter, or lets other outside scripts in.
// Artifact: build/website-test/report.json and one picture for each engine and width.
import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { chromium, webkit } from 'playwright';

const here = fileURLToPath(new URL('.', import.meta.url)), twin = fileURLToPath(new URL('..', import.meta.url));
const out = `${twin}build/website-test`, port = 4187;
const address = process.argv[2] ?? `http://127.0.0.1:${port}`;
const version = readFileSync(`${twin}Info.plist`, 'utf8').match(/CFBundleShortVersionString<\/key>\s*<string>(.*?)</)[1];
const source = readFileSync(`${here}build.py`, 'utf8').match(/^SOURCE = '(.*)'$/m)[1];
const report = { address, checks: [] };
const check = (name, got, want = true) => {
  const pass = JSON.stringify(got) === JSON.stringify(want);
  report.checks.push({ name, pass, ...(pass ? {} : { got, want }) });
  console.log(`${pass ? 'PASS' : 'FAIL'}  ${name}${pass ? '' : `: expected ${JSON.stringify(want)}, found ${JSON.stringify(got)}`}`);
};
const sha = (bytes) => createHash('sha256').update(bytes).digest('hex');
rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });

let server;
if (!process.argv[2]) {
  server = spawn(`${here}node_modules/.bin/wrangler`, ['pages', 'dev', '../build/website', '--port', port, '--ip', '127.0.0.1'],
    { cwd: here, detached: true, stdio: 'ignore', env: { ...process.env, WRANGLER_SEND_METRICS: 'false' } });
  for (let tries = 0; tries < 40; tries += 1) {
    if (await fetch(address).then((answer) => answer.ok, () => false)) break;
    await new Promise((done) => setTimeout(done, 500));
  }
}

/** A page with everything that went wrong on it. */
async function open(browser, width, height, options = {}) {
  const page = await browser.newPage({ viewport: { width, height }, ...options });
  const faults = [], asked = [];
  page.on('console', (message) => { if (['error', 'warning'].includes(message.type())) faults.push(message.text()); });
  page.on('pageerror', (error) => faults.push(error.message));
  page.on('request', (request) => asked.push(new URL(request.url()).pathname));
  page.on('response', (answer) => { if (answer.status() >= 400) faults.push(`${answer.status()} ${answer.url()}`); });
  await page.goto(address);
  return { page, faults, asked };
}
/** The first cell of each row of the support tables in README.md. */
const supportNames = () => readFileSync(`${twin}README.md`, 'utf8').split('\n## Support\n')[1].split('\n## ')[0].split('\n')
  .filter((line) => /^\| .*[✅🟡⚪❌]/u.test(line)).map((line) => line.split('|')[1].trim());
const titles = (page) => page.locator('#desk .title').allTextContents();
const rows = (page) => page.locator('#list button').evaluateAll((all) => all.map((row) => row.firstChild.textContent));

async function identity() {
  const answer = await fetch(address), text = await answer.text();
  check('1 this is the Twin page', text.match(/<title>(.*?)<\/title>/)?.[1], 'Twin: use two accounts of the same Mac app');
  check('1 no placeholder is left', /\{\{\w+\}\}/.test(text), false);
  check('2 security headers', [answer.headers.get('x-frame-options'), answer.headers.get('x-content-type-options'), answer.headers.get('content-security-policy')?.includes("default-src 'none'")], ['DENY', 'nosniff', true]);
  const film = readFileSync(`${twin}media/film.mp4`), size = film.length;
  for (const [range, status, from, to] of [['bytes=0-99', 206, 0, 99], ['bytes=1000-', 206, 1000, size - 1], ['bytes=-50', 206, size - 50, size - 1], [`bytes=${size}-`, 416]]) {
    const part = await fetch(`${address}/film.mp4`, { headers: { range } }), bytes = Buffer.from(await part.arrayBuffer());
    const wanted = status === 206 ? [206, `bytes ${from}-${to}/${size}`, true] : [416, `bytes */${size}`, true];
    check(`10 the server sends ${range}`, [part.status, part.headers.get('content-range'), bytes.equals(status === 206 ? film.subarray(from, to + 1) : Buffer.alloc(0))], wanted);
  }
  const share = await fetch(text.match(/og:image" content="https:\/\/[^/]+([^"]+)/)[1].replace(/^/, address));
  check('12 the share picture', [share.status, share.headers.get('content-type')], [200, 'image/jpeg']);
  const link = await fetch(`${address}/Twin.dmg`, { redirect: 'manual' }), file = link.headers.get('location');
  check('9 the download link goes to the file of this version', [link.status, file], [302, `${source}/releases/download/v${version}/Twin.dmg`]);
  const release = await (await fetch(`${source.replace('github.com', 'api.github.com/repos')}/releases/tags/v${version}`)).json();
  check('9 the release has the packed Twin.dmg', release.assets?.find((one) => one.browser_download_url === file)?.digest, `sha256:${sha(readFileSync(`${twin}build/Twin.dmg`))}`);
  const outside = answer.headers.get('content-security-policy').match(/https?:[^ ;]+/g);
  check('19 only the visit counter may come from outside', outside, ['https://static.cloudflareinsights.com', 'https://cloudflareinsights.com']);
}

async function discovery() {
  const site = `https://${readFileSync(`${here}wrangler.toml`, 'utf8').match(/^name = "(.*)"$/m)[1]}.pages.dev`;
  const get = async (path) => {
    const answer = await fetch(address + path);
    return { is: [answer.status, answer.headers.get('content-type')?.split(';')[0]], text: await answer.text() };
  };
  const [wrong, robots, sitemap, llms, markdown, home] = await Promise.all(['/no/such-page', '/robots.txt', '/sitemap.xml', '/llms.txt', '/index.md', '/'].map(get));
  check('13 a wrong address is "not found"', [wrong.is[0], wrong.text.includes('href="/"')], [404, true]);
  check('14 robots.txt', [robots.is, robots.text.includes(`Sitemap: ${site}/sitemap.xml`), /^Disallow: *\//m.test(robots.text)], [[200, 'text/plain'], true, false]);
  check('14 sitemap.xml', [sitemap.is, [...sitemap.text.matchAll(/<loc>(.*?)<\/loc>/g)].map((one) => one[1])], [[200, 'application/xml'], [`${site}/`]]);
  check('14 llms.txt', [llms.is, /^# Twin\n\n> \S/.test(llms.text)], [[200, 'text/plain'], true]);
  check('14 index.md', [markdown.is, markdown.text.startsWith('# Twin\n')], [[200, 'text/markdown'], true]);
  check('14 no placeholder in the files for agents', /\{\{\w+\}\}/.test(robots.text + sitemap.text + llms.text + markdown.text), false);

  const head = (pattern) => home.text.match(pattern)?.[1] ?? '';
  const description = head(/<meta name="description" content="(.*?)">/);
  check('15 title and description fit in a search result', [head(/<title>(.*?)<\/title>/).length <= 60, description.length >= 70 && description.length <= 160], [true, true]);
  check('15 the head names this address', [head(/<link rel="canonical" href="(.*?)">/), head(/<meta property="og:url" content="(.*?)">/)], [`${site}/`, `${site}/`]);
  check('15 the head names the files for agents', [head(/<link rel="alternate" type="text\/markdown" href="(.*?)">/), head(/<link rel="describedby" href="(.*?)">/)], ['/index.md', '/llms.txt']);
  let data = [];
  try { data = JSON.parse(head(/<script type="application\/ld\+json">([^]*?)<\/script>/))['@graph']; } catch { /* the check below fails */ }
  const app = data.find((one) => one['@type'] === 'SoftwareApplication') ?? {};
  check('15 the data for machines', [app.name, app.softwareVersion, app.offers?.price, app.downloadUrl, app.description === description, 'aggregateRating' in app || 'review' in app], ['Twin', version, 0, `${site}/Twin.dmg`, true, false]);

  const slug = (heading) => heading.toLowerCase().replace(/[^\w\- ]/g, '').replaceAll(' ', '-');
  const places = {  // the places that a "#…" link can lead to
    '/': [...home.text.matchAll(/ id="([^"]+)"/g)].map((one) => one[1]),
    '/index.md': [...markdown.text.matchAll(/^#+ (.+)$/gm)].map((one) => slug(one[1])),
  };
  const found = (text, pattern, base) => [...text.matchAll(pattern)].map((one) => new URL(one[1], site + base).href);
  const links = new Set([...found(home.text, /(?:href|src)="([^"]+)"/g, '/'), ...found(llms.text, /\]\(([^)\s]+)\)/g, '/'), ...found(markdown.text, /\]\(([^)\s]+)\)/g, '/index.md')]);
  const dead = await Promise.all([...links].map(async (link) => {
    const { origin, pathname, hash } = new URL(link);
    if (origin === site && hash) return places[pathname]?.includes(hash.slice(1)) ? null : link;
    if (pathname === '/Twin.dmg') return null;  // check 9 follows it without a download
    const answer = await fetch(link.replace(site, address));
    await answer.body?.cancel();
    return answer.ok ? null : `${answer.status} ${link}`;
  }));
  check(`16 all ${links.size} links work`, dead.filter(Boolean), []);
  check('17 every row of the support list is in the Markdown page', supportNames().filter((name) => !markdown.text.includes(name)), []);
  const ownershipFile = 'googlefe5e106de61cc715.html';
  const proof = await fetch(`${address}/${ownershipFile}`, { redirect: 'manual' });
  check('18 the ownership file for Google', [proof.status, await proof.text()], [200, `google-site-verification: ${ownershipFile}`]);
}

async function agentsInTheBrowser(browser, engine) {
  const { page, faults } = await open(browser, 1440, 900);
  const read = await page.evaluate(() => Promise.all(['/robots.txt', '/llms.txt', '/index.md'].map((path) => fetch(path).then((answer) => answer.ok, () => false))));
  check(`14 ${engine}: an agent on the page may read the files`, [read, faults], [[true, true, true], []]);
  await page.close();
}

async function widths(browser, engine) {
  await Promise.all([[1440, 900], [1024, 768], [820, 1100], [390, 844], [320, 640]].map(async ([width, height]) => {
    const { page, faults } = await open(browser, width, height);
    await page.waitForTimeout(2200);
    check(`4 ${engine}: no sideways scroll at ${width}`, await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    check(`2, 3 ${engine}: no fault at ${width}`, faults, []);
    await page.screenshot({ path: `${out}/${engine}-${width}.png`, fullPage: true });
    await page.close();
  }));
}

async function demo(browser, engine) {
  const { page } = await open(browser, 1440, 900);
  await page.waitForFunction(() => document.querySelectorAll('#desk .window').length === 2);
  check(`5 ${engine}: the page makes one copy by itself`, await titles(page), ['Claude', 'Claude 2']);
  await page.click('#copy'); await page.click('#copy');
  check(`5 ${engine}: a click adds a window`, await titles(page), ['Claude', 'Claude 2', 'Claude 3', 'Claude 4']);
  check(`5 ${engine}: a click adds a row`, await rows(page), ['Claude', 'Claude 2', 'Claude 3', 'Claude 4']);
  await page.click('#list button:nth-of-type(1)');
  check(`5 ${engine}: a row brings its window forward`, await page.evaluate(() => [...document.querySelectorAll('#desk .window')].map((view) => view.style.zIndex)), ['2', '1', '1', '1']);
  await page.click('#copy');
  check(`5 ${engine}: after four it starts again`, await titles(page), ['Claude']);
  await page.selectOption('#pick', 'Slack');
  check(`5 ${engine}: another app replaces the windows`, await titles(page), ['Slack']);
  await page.close();
}

async function keys(browser, engine) {
  const { page } = await open(browser, 1440, 900);
  const first = () => page.evaluate(() => [...document.querySelectorAll('#pile .window')].sort((a, b) => b.style.zIndex - a.style.zIndex)[0].querySelector('.title').textContent);
  await page.keyboard.press('1');
  check(`6 ${engine}: key 1`, await first(), 'Claude');
  await page.keyboard.press('Control+Alt+2');
  check(`6 ${engine}: Control, Option and 2`, await first(), 'Claude 2');
  await page.click('.caps button[data-window="3"]');
  check(`6 ${engine}: a click on 3`, await first(), 'ChatGPT 3');
  await page.click('#find'); await page.keyboard.type('1');
  check(`6 ${engine}: a number in the search does not switch`, await first(), 'ChatGPT 3');
  await page.click('.tools button:text-is("aws")');
  check(`6 ${engine}: a command`, await page.locator('.line').textContent(), '$ aws-2');
  await page.close();
}

async function support(browser, engine) {
  const { page } = await open(browser, 1440, 900);
  const wanted = supportNames().map((name) => name.replaceAll('`', ''));
  const listed = () => page.locator('.support li:visible b').allTextContents();
  check(`8 ${engine}: the list is the README list`, await listed(), wanted);
  await page.fill('#find', 'slack');
  check(`7 ${engine}: Slack is found`, await listed(), ['Slack, Discord, Telegram, Signal']);
  await page.fill('#find', 'zzz');
  check(`7 ${engine}: an unknown app gets an answer`, [(await page.textContent('#found')).length > 0, (await listed()).length], [true, wanted.length]);
  await page.fill('#find', '');
  check(`7 ${engine}: an empty search shows everything`, [await page.textContent('#found'), (await listed()).length], ['', wanted.length]);
  await page.close();
}

async function film(browser, engine) {
  const { page, asked } = await open(browser, 1440, 900);
  await page.waitForTimeout(600);
  check(`10 ${engine}: the film does not load by itself`, asked.includes('/film.mp4'), false);
  const seconds = await page.evaluate(async () => {
    const video = document.querySelector('video'), wait = (ms) => new Promise((done) => setTimeout(done, ms));
    video.muted = true;
    await Promise.race([video.play(), wait(8000)]);  // Safari waits without end when the server is wrong
    await wait(1500);
    return video.currentTime;
  });
  check(`10 ${engine}: the film plays`, seconds > 0.5);
  await page.close();
}

async function stillness(browser, engine) {
  const { page } = await open(browser, 1440, 900, { reducedMotion: 'reduce' });
  check(`11 ${engine}: less motion: the copy is there at once`, await titles(page), ['Claude', 'Claude 2']);
  check(`11 ${engine}: less motion: no slide`, await page.evaluate(() => getComputedStyle(document.querySelector('.window')).transitionDuration), '0s');
  await page.close();
}

try {
  await Promise.all([identity(), discovery()]);
  await Promise.all(Object.entries({ chrome: chromium, safari: webkit }).map(async ([engine, kind]) => {
    const browser = await kind.launch();
    try {
      await Promise.all([widths, demo, keys, support, film, stillness, agentsInTheBrowser].map((part) => part(browser, engine)));
    } finally {
      await browser.close();
    }
  }));
} catch (error) {
  check('the test ran to its end', String(error), 'no error');
} finally {
  if (server) process.kill(-server.pid);
}
report.pass = report.checks.every((one) => one.pass);
writeFileSync(`${out}/report.json`, JSON.stringify(report, null, 2));
console.log(`WEBSITE TEST ${report.pass ? 'PASS' : 'FAIL'} (${report.checks.filter((one) => one.pass).length} of ${report.checks.length})`);
process.exit(report.pass ? 0 : 1);
