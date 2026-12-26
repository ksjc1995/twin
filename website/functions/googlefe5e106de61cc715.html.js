// Proves to Google Search Console who owns the site. A plain file does not work: Cloudflare Pages redirects every ".html" address.
export const onRequestGet = () => new Response('google-site-verification: googlefe5e106de61cc715.html', { headers: { 'Content-Type': 'text/html' } });
