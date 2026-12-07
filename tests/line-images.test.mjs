import test from 'node:test';
import assert from 'node:assert/strict';
import { lineImageWindows, lineImageOpacity, LINE_IMAGE_FADE_MS } from '../js/line-images.js';

test('line pictures: only lines that have one, from the line start to its end plus a fade', () => {
  const lyrics = [{ id: 'a', text: 'one' }, { id: 'b', text: 'two', image: 'm1' }, { id: 'c', text: 'three', image: 'm2' }];
  const cues = [{ id: 'a', startMs: 1000, endMs: 3000 }, { id: 'b', startMs: 4000, endMs: 7000 }, { id: 'c', startMs: 7000, endMs: 10000 }];
  const w = lineImageWindows(lyrics, cues, 10200);
  assert.deepEqual(w.map(x => [x.lineId, x.image, x.startMs, x.endMs]), [['b', 'm1', 4000, 7000 + LINE_IMAGE_FADE_MS], ['c', 'm2', 7000, 10200]]);
  assert.equal(lineImageOpacity(w[0], 3999), 0);
  assert.equal(lineImageOpacity(w[0], 4200), 0.5);
  assert.equal(lineImageOpacity(w[0], 5500), 1);
  assert.equal(lineImageOpacity(w[0], 7400), 0);
  assert.deepEqual(lineImageWindows([{ id: 'a', text: 'x' }], cues), [], 'no pictures → nothing drawn');
});

test('line videos: a line has a picture or a video; the clip part loops while the line is on screen', async () => {
  const { setLineVideo, clearLineVideo, hasLineVideo, clipPositionAt, MAX_LINE_VIDEO_MS, LINE_VIDEO_PICK_MS } = await import('../js/line-images.js');
  assert.equal(MAX_LINE_VIDEO_MS, 6000);
  assert.equal(LINE_VIDEO_PICK_MS, 5000);
  const lyrics = [{ id: 'a', text: 'one', image: 'pic' }, { id: 'b', text: 'two', image: 'm1' }, { id: 'c', text: 'three' }];
  setLineVideo(lyrics[0], 'vid', 2000, 5000);
  assert.equal(lyrics[0].image, undefined, 'a video replaces the picture');
  const cues = [{ id: 'a', startMs: 1000, endMs: 9000 }, { id: 'b', startMs: 9000, endMs: 12000 }, { id: 'c', startMs: 12000, endMs: 14000 }];
  const w = lineImageWindows(lyrics, cues);
  assert.deepEqual(w.map(x => [x.lineId, x.video ?? null, x.image ?? null]), [['a', 'vid', null], ['b', null, 'm1']]);
  assert.equal(clipPositionAt(w[0], 1000), 2000);
  assert.equal(clipPositionAt(w[0], 2500), 3500);
  assert.equal(clipPositionAt(w[0], 7000), 3000, 'loops after its 5 seconds');
  assert.equal(lineImageOpacity(w[0], 1200), 0.5, 'same fades as pictures');
  const saved = JSON.parse(JSON.stringify(lyrics));
  assert.ok(hasLineVideo(saved[0]));
  clearLineVideo(saved[0]);
  assert.ok(!hasLineVideo(saved[0]));
  assert.deepEqual(lineImageWindows(saved, cues).map(x => x.lineId), ['b']);
});
