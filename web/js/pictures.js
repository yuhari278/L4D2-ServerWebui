// Draws the game's own pictures. The server sends the raw pixels from your game files
// (l4d2kit/pictures.py), mostly in the DXT formats that graphics cards use.
const loaded = new Map();

export function show(canvas, kind, map, label) {
  const url = `/api/picture?kind=${kind}&map=${encodeURIComponent(map)}`;
  if (canvas.dataset.url === url) return;
  canvas.dataset.url = url;
  if (label) canvas.setAttribute("aria-label", label); else canvas.setAttribute("aria-hidden", "true");
  if (!loaded.has(url)) loaded.set(url, load(url));
  loaded.get(url).then(image => {
    if (canvas.dataset.url !== url) return;   // something else was chosen meanwhile
    canvas.width = image?.width || 2; canvas.height = image?.height || 1;
    if (image) canvas.getContext("2d").putImageData(image, 0, 0);
  });
}

async function load(url) {
  try {
    const r = await fetch(url);
    if (!r.ok) throw 0;
    return decode(await r.arrayBuffer());
  } catch { loaded.delete(url); return null }
}

function decode(buffer) {
  const head = new DataView(buffer), format = head.getUint16(4, true), w = head.getUint16(6, true), h = head.getUint16(8, true);
  const src = new Uint8Array(buffer, 10), out = new Uint8ClampedArray(w * h * 4);
  if (format >= 13 && format <= 15) blocks(src, w, h, format === 13 ? 8 : 16, out);
  else plain(src, format, out);
  return new ImageData(out, w, h);
}

// DXT: every 4x4 block has two colours and picks a mix of them for each pixel.
function blocks(src, w, h, size, out) {
  const mix = new Uint8Array(12), view = new DataView(src.buffer, src.byteOffset);
  let at = size - 8;   // the larger formats start with transparency, which these pictures don't need
  for (let by = 0; by < h; by += 4) for (let bx = 0; bx < w; bx += 4, at += size) {
    const a = view.getUint16(at, true), b = view.getUint16(at + 2, true), bits = view.getUint32(at + 4, true);
    [a, b].forEach((c, i) => {
      const r = c >> 11, g = c >> 5 & 63, l = c & 31;
      mix[i * 3] = r << 3 | r >> 2; mix[i * 3 + 1] = g << 2 | g >> 4; mix[i * 3 + 2] = l << 3 | l >> 2;
    });
    const three = size === 8 && a <= b;
    for (let i = 0; i < 3; i++) {
      mix[6 + i] = three ? (mix[i] + mix[3 + i]) / 2 : (2 * mix[i] + mix[3 + i]) / 3;
      mix[9 + i] = three ? 0 : (mix[i] + 2 * mix[3 + i]) / 3;
    }
    for (let p = 0; p < 16; p++) {
      const x = bx + (p & 3), y = by + (p >> 2);
      if (x >= w || y >= h) continue;
      const from = (bits >>> p * 2 & 3) * 3, to = (y * w + x) * 4;
      out[to] = mix[from]; out[to + 1] = mix[from + 1]; out[to + 2] = mix[from + 2]; out[to + 3] = 255;
    }
  }
}

// Uncompressed formats: bytes per pixel, then where red, green and blue are.
const ORDER = { 0: [4, 0, 1, 2], 2: [3, 0, 1, 2], 3: [3, 2, 1, 0], 12: [4, 2, 1, 0], 16: [4, 2, 1, 0] };
function plain(src, format, out) {
  const [step, r, g, b] = ORDER[format];
  for (let i = 0, o = 0; o < out.length; i += step, o += 4) { out[o] = src[i + r]; out[o + 1] = src[i + g]; out[o + 2] = src[i + b]; out[o + 3] = 255 }
}
