import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyrics_studio/editor_model.dart';
import 'package:lyrics_studio/nature.dart';
import 'package:lyrics_studio/stills.dart';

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
    expect(a, containsAllInOrder(['-i', '/v/p.jpg']));
    expect(a, isNot(contains('-loop')), reason: 'photos are decoded once, not 30 times a second');
    final g = a[a.indexOf('-filter_complex') + 1];
    expect(g, contains('scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080'));
    expect(RegExp('aevalsrc=0').allMatches(g).length, 2, reason: 'photo and the clip without sound get silence');
    expect(g, contains('concat=n=3:v=1:a=1[v][ca]'));
    expect(g, contains('amix=inputs=2:duration=first'));
    expect(a[a.indexOf('-t', 20) + 1], '16.000');
    expect(a, containsAllInOrder(['-crf', '21', '-maxrate', '11200k']), reason: 'camera footage gets a higher ceiling than lyric videos');
  });

  test('slideshow: segments cycle through the photos with crossfades', () {
    final lists = <String, String>{};
    writeLaneList = (path, text) => lists[path] = text;
    final inputs = <String>[];
    final g = slideshowGraph(inputs, ['/a.jpg', '/b.jpg', '/c.jpg', '/d.jpg'], 30000, workDir: '/w');
    expect(slideSegMs(30000), 7000);
    expect(g.count, 5);
    expect(inputs.where((x) => x == '-i').length, 2, reason: 'two lanes, however many slides');
    List<String> files(String l) => [for (final m in RegExp(r"file '([^']+)'").allMatches(lists[l]!)) m[1]!];
    String order(String l) => files(l).fold<List<String>>([], (o, f) => o.isNotEmpty && o.last == f ? o : (o..add(f))).join(',');
    expect(order('/w/ss_even.ffconcat'), '/a.jpg,/c.jpg,/a.jpg,/w/gap_1188x2112.jpg', reason: 'slides 0, 2, 4 (filler after the end is cut)');
    expect(order('/w/ss_odd.ffconcat'), '/w/gap_1188x2112.jpg,/b.jpg,/w/gap_1188x2112.jpg,/d.jpg,/w/gap_1188x2112.jpg', reason: 'slides 1, 3 over gaps');
    expect(g.filter, contains('fade=t=in:st=7.000:d=1.000:alpha=1'));
    expect(g.filter, contains("enable='between(t,7.000,15.000)+between(t,21.000,29.000)'"));
    expect(g.filter.trim().endsWith('[bg]'), isTrue);
    expect(slideshowGraph(<String>[], ['/a.jpg'], 5000, workDir: '/w').filter, contains('[ss_even]format=yuv420p[bg]'));
    writeLaneList = (path, text) => File(path).writeAsStringSync(text);
    expect(slideSegMs(10 * 60000), 10000, reason: 'long songs use longer slides (max 60)');
    expect(slideSegMs(180000, 40), 4500, reason: 'many photos: shorter slides so every photo is shown');
    expect(slideSegMs(60000, 50), 2500, reason: 'never shorter than 2.5 s');
    expect(slideSegMs(180000, 3), 7000);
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
