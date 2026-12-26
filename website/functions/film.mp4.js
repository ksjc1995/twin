// Sends parts of the film. Cloudflare Pages answers a request for a part with the whole file, and Safari then does not play it.

/** The first and last byte of a "Range: bytes=…" header, or null if the file has no such part. */
function bounds(range, size) {
  const [, from, to] = range.match(/^bytes=(\d*)-(\d*)$/) ?? [];
  if (!from && !to) return null;
  const first = from ? Number(from) : Math.max(0, size - Number(to));
  const last = from && to ? Math.min(Number(to), size - 1) : size - 1;
  return first <= last ? [first, last] : null;
}

export async function onRequestGet({ request, env }) {
  const range = request.headers.get('Range');
  const answer = await env.ASSETS.fetch(range ? new Request(request.url) : request);
  const headers = new Headers(answer.headers);
  headers.set('Accept-Ranges', 'bytes');
  if (!range || !answer.ok) return new Response(answer.body, { status: answer.status, headers });

  const film = await answer.arrayBuffer();
  const part = bounds(range, film.byteLength);
  headers.delete('Content-Length');
  headers.set('Content-Range', part ? `bytes ${part[0]}-${part[1]}/${film.byteLength}` : `bytes */${film.byteLength}`);
  return part
    ? new Response(film.slice(part[0], part[1] + 1), { status: 206, headers })
    : new Response(null, { status: 416, headers });
}
