import 'package:flutter_test/flutter_test.dart';
import 'package:lyrics_studio/editor_model.dart';
import 'package:lyrics_studio/nature.dart';

EditorProject sample() => EditorProject(clips: [
      EditorClip(path: '/v/a.mp4', kind: 'video', sourceMs: 10000, outMs: 10000),
      EditorClip(path: '/v/p.jpg', kind: 'image', outMs: 4000, hasAudio: false),
      EditorClip(path: '/v/silent.mp4', kind: 'video', sourceMs: 6000, outMs: 6000, hasAudio: false),
    ]);

void main() {
  test('split, trim, move keep the timeline consistent', () {
    final p = sample();
    expect(p.durationMs, 20000);
    expect(p.split(0, 100), isFalse, reason: 'too close to the edge');
    expect(p.split(0, 4000), isTrue);
    expect(p.clips.map((c) => [c.inMs, c.outMs]).take(2).toList(), [[0, 4000], [4000, 10000]]);
    expect(p.durationMs, 20000);
    p.trim(1, 5000, 9000);
    expect([p.clips[1].inMs, p.clips[1].outMs], [5000, 9000]);
    p.trim(1, 9900, 9950);
    expect(p.clips[1].durMs, greaterThanOrEqualTo(minClipMs));
    p.move(0, 2);
    expect(p.clips[2].outMs, 4000);
    expect(p.startOf(3), p.durationMs - p.clips[3].durMs);
  });

  test('save/reopen keeps the edit', () {
    final p = sample()..musicPath = '/m/song.mp3';
    final back = EditorProject.fromJson(p.toJson());
    expect(back.toJson(), p.toJson());
  });

  test('ffmpeg graph: trims, fits the frame, silent audio where needed, music mix', () {
    final p = sample()
      ..aspect = '16:9'
      ..musicPath = '/m/song.mp3';
    p.trim(0, 1000, 7000);
    final a = editorFfmpegArgs(p, '/o.mp4');
    expect(a.sublist(0, 7), ['-y', '-ss', '1.000', '-t', '6.000', '-i', '/v/a.mp4']);
    expect(a, containsAllInOrder(['-loop', '1', '-framerate', '30', '-t', '4.000', '-i', '/v/p.jpg']));
    final g = a[a.indexOf('-filter_complex') + 1];
    expect(g, contains('scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080'));
    expect(RegExp('aevalsrc=0').allMatches(g).length, 2, reason: 'photo and the clip without sound get silence');
    expect(g, contains('concat=n=3:v=1:a=1[v][ca]'));
    expect(g, contains('amix=inputs=2:duration=first'));
    expect(a[a.indexOf('-t', 20) + 1], '16.000');
  });

  test('slideshow: segments cycle through the photos with crossfades', () {
    final g = slideshowGraph(['/a.jpg', '/b.jpg', '/c.jpg', '/d.jpg'], 30000);
    expect(slideSegMs(30000), 7000);
    expect(g.count, 5);
    expect(g.inputs.where((x) => x.endsWith('.jpg')).toList(), ['/a.jpg', '/b.jpg', '/c.jpg', '/d.jpg', '/a.jpg']);
    expect(RegExp('xfade').allMatches(g.filter).length, 4);
    expect(g.filter, contains('offset=7.000'));
    expect(g.filter.trim().endsWith('[bg]'), isTrue);
    expect(slideshowGraph(['/a.jpg'], 5000).filter, contains('[s0]null[bg]'));
    expect(slideSegMs(10 * 60000), 10000, reason: 'long songs use longer slides (max 60)');
  });

  test('every nature theme produces particles for the whole song', () {
    for (final n in natureThemes) {
      final lines = natureParticlesAss(n, 60000);
      expect(lines, isNotEmpty, reason: n.id);
      expect(lines.every((l) => l.startsWith('Dialogue: 0,') && l.contains(r'\p1')), isTrue, reason: n.id);
      expect(lines.any((l) => l.contains('0:00:5')), isTrue, reason: '${n.id} still animating near the end');
    }
  });

  test('Madinah template ships two photos and golden light particles', () {
    final m = natureOf('madinah')!;
    expect(m.builtInPhotos, ['assets/templates/madinah_dusk.jpg', 'assets/templates/madinah_day.jpg']);
    final lines = natureParticlesAss(m, 60000);
    expect(lines.length, greaterThan(26));
    expect(lines.first, contains(r'\blur5'));
  });
}
