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
