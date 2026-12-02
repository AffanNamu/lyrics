// Optional picture per lyric line (same rule as the app, mobile/lib/line_images.dart): while a line is on screen its
// picture fills the frame (fade in/out, slow drift, dimmed) under the lyrics; lines without one keep the background.
export const LINE_IMAGE_FADE_MS = 400, LINE_IMAGE_DIM = 0.3;

/** [{ lineId, image, startMs, endMs }] in play order (later lines draw on top). */
export function lineImageWindows(lyrics, cues, durMs = null) {
  const img = new Map(lyrics.filter(l => l.image).map(l => [l.id, l.image]));
  if (!img.size) return [];
  const out = [];
  for (const c of cues) {
    const image = img.get(c.id); if (!image) continue;
    let endMs = c.endMs + LINE_IMAGE_FADE_MS; if (durMs != null) endMs = Math.min(endMs, durMs);
    if (endMs - c.startMs < 200) continue;
    out.push({ lineId: c.id, image, startMs: c.startMs, endMs });
  }
  return out;
}

export function lineImageOpacity(w, tMs) {
  if (tMs < w.startMs || tMs >= w.endMs) return 0;
  return Math.max(0, Math.min(1, (tMs - w.startMs) / LINE_IMAGE_FADE_MS, (w.endMs - tMs) / LINE_IMAGE_FADE_MS));
}

/** Draws the pictures visible at t (seconds). getPhoto(id) → { img, w, h } | null. */
export function drawLineImages(ctx, W, H, t, windows, getPhoto) {
  const tMs = t * 1000;
  for (const w of windows) {
    const a = lineImageOpacity(w, tMs); if (a <= 0) continue;
    const im = getPhoto?.(w.image); if (!im?.img) continue;
    const prog = Math.max(0, Math.min(1, (tMs - w.startMs) / (w.endMs - w.startMs)));
    const s = Math.max(W / im.w, H / im.h) * 1.05, d = (0.025 - 0.05 * prog);
    ctx.save(); ctx.globalAlpha = a;
    ctx.drawImage(im.img, W / 2 - im.w * s / 2 + d * W, H / 2 - im.h * s / 2 + d * H, im.w * s, im.h * s);
    ctx.fillStyle = `rgba(0,0,0,${LINE_IMAGE_DIM})`; ctx.fillRect(0, 0, W, H);
    ctx.restore();
  }
}
