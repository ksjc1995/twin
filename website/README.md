# Twin's website

One static page on Cloudflare Pages. The support list comes from the tables in `../README.md`, so change it there.

```sh
npm install            # once, in website/; also: npx playwright install chromium webkit
../package.sh          # Twin.dmg for Apple silicon and Intel
gh release create v1.0 ../build/Twin.dmg -R ksjc1995/twin   # for each new version in ../Info.plist
python3 build.py       # build/website
node test.mjs          # checks in Chrome's and Safari's engine; pictures in build/website-test
./publish.sh           # tests, puts it live, tests the live site
```

- `llms.txt`, `robots.txt`, `sitemap.xml` and `404.html` are for search engines and agents. `index.md` is made from `../README.md`.
- `functions/googlefe5e106de61cc715.html.js` proves to Google Search Console who owns the site. Keep it. It is a function because Pages redirects every `.html` address.
- `_redirects` sends `/Twin.dmg` to the GitHub release of this version, and GitHub counts the downloads: `gh release view v1.0 -R ksjc1995/twin --json assets`.
- `_headers` lets one outside script in: Cloudflare Web Analytics, which counts the visits. It is turned on in the Cloudflare dashboard, and starts with the next publish.
- `functions/film.mp4.js` sends parts of the film. Without it Pages sends the whole file and Safari does not play it.
- `film.jpg` and `share.jpg` are the picture at 14.6 seconds of `../media/film.mp4`. Make them again when the film changes.
- Use only the wrangler in this folder. The one of another project took that project's settings.
