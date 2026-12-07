// The MP4 subtitle track must carry exactly the resolved cue windows the preview shows.
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyrics_studio/export_ass.dart';
import 'package:lyrics_studio/line_images.dart';
import 'package:lyrics_studio/project.dart';
import 'package:lyrics_studio/stills.dart';
import 'package:lyrics_studio/sync.dart';

int parseAss(String t) {
  final p = t.split(':');
  final s = p[2].split('.');
  return int.parse(p[0]) * 3600000 + int.parse(p[1]) * 60000 + int.parse(s[0]) * 1000 + int.parse(s[1]) * 10;
}

void main() {
  Project longIntro() => Project('p', 'Long intro', durationMs: 120000, audioPath: '/a.mp3', lines: [
        LyricLine(id: 'a', text: 'First words', startMs: 43000),
        LyricLine(id: 'b', text: 'Second {line}'),
        LyricLine(id: 'c', text: 'Break before chorus', startMs: 50000, endMs: 53000),
        LyricLine(id: 'd', text: 'Chorus', startMs: 70000),
      ])
        ..vocalStartMs = 43000;

  for (final fx in lyricEffects.keys) {
    test('ASS dialogue windows equal the preview cues ($fx)', () {
      final p = longIntro()..style.fx = fx;
      final ass = buildAss(p);
      final d = RegExp(r'^Dialogue: 1,([^,]+),([^,]+),Lyric', multiLine: true).allMatches(ass).map((m) => [parseAss(m.group(1)!), parseAss(m.group(2)!)]).toList();
      expect(d, p.resolve().cues.map((c) => [c.startMs, c.endMs]).toList());
      expect(d.first.first, 43000, reason: 'nothing may appear during the 43 s intro');
      expect(d.last.last, 78000, reason: 'final line held 8 s');
    });
  }
  test('lines that cannot be placed are left out and counted', () {
    final p = Project('p', 'x', durationMs: 60000, audioPath: '/a.mp3', lines: [LyricLine(id: 'a', text: 'Untimed'), LyricLine(id: 'b', text: 'Timed', startMs: 20000)]);
    expect(hiddenLineCount(p), 1);
    expect(RegExp(r'Dialogue: 1,.*,Lyric,').allMatches(buildAss(p)).length, 1);
  });
  test('ASS escapes override braces and uses the bundled font name', () {
    final p = longIntro()..style.font = 'Inter';
    final ass = buildAss(p);
    expect(ass, contains(r'Second \{line\}'));
    expect(ass, contains('Style: Lyric,Inter SemiBold,'));
  });
  test('karaoke timing spreads words over 92 % of the line', () {
    final p = Project('p', 'x', durationMs: 60000, lines: [LyricLine(id: 'a', text: 'one two three', startMs: 1000, endMs: 4000)])..style.fx = 'karaoke';
    final ks = RegExp(r'\\kf(\d+)').allMatches(buildAss(p)).map((m) => int.parse(m.group(1)!)).toList();
    expect(ks.length, 3);
    expect(ks.reduce((a, b) => a + b), 276);
  });
  test('FFmpeg arguments: image background and subtitle filter', () {
    final p = longIntro()..backgroundImage = '/img/bg.jpg';
    final a = ffmpegArgs(p: p, assPath: '/r/c.ass', fontsDir: '/r/fonts', output: '/o.mp4', durationMs: 120000, bgHex: '0x000000', accentHex: '0xffffff');
    expect(a.sublist(0, 3), ['-y', '-i', '/img/bg.jpg']);
    expect(a[a.indexOf('-filter_complex') + 1], contains('loop=loop='), reason: 'the picture is decoded once');
    expect(a[a.indexOf('-filter_complex') + 1], contains("ass=filename='/r/c.ass':fontsdir='/r/fonts'"));
    expect(a.last, '/o.mp4');
  });
  test('Letter template: ink sweep, heading on the paper, falling petals, still background', () {
    final p = longIntro()
      ..theme = 'letter'
      ..style.fx = 'ink'
      ..style.font = 'Caveat'
      ..style.header = 'dear dunya,';
    final ass = buildAss(p);
    expect(ass, contains('Style: Lyric,Caveat,'));
    expect(ass, contains(r'\kf'));
    expect(ass, contains('dear dunya,'));
    expect(RegExp(r'\\move\(').allMatches(ass).length, greaterThan(9), reason: 'petals keep falling through the song');
    final a = ffmpegArgs(letterBg: '/r/letter_bg.png', p: p, assPath: '/r/c.ass', fontsDir: '/r/fonts', output: '/o.mp4', durationMs: 120000, bgHex: '0x000000', accentHex: '0xffffff');
    final graph = a[a.indexOf('-filter_complex') + 1];
    expect(a, contains('/r/letter_bg.png'));
    expect(graph, isNot(contains('sin(t')), reason: 'the paper must not drift away from the text');
  });

  test('line pictures: shown for their line (plus a fade), saved with the project', () {
    final p = longIntro();
    p.lines[0].image = '/img/first.jpg';
    p.lines[2].image = '/img/break.jpg';
    final w = lineImageWindows(p);
    final cues = {for (final c in p.resolve().cues) c.id: c};
    expect(w.map((x) => [x.lineId, x.startMs, x.endMs]).toList(), [
      ['a', cues['a']!.startMs, cues['a']!.endMs + lineImageFadeMs],
      ['c', 50000, 53000 + lineImageFadeMs],
    ]);
    expect(w[1].opacityAt(49999), 0);
    expect(w[1].opacityAt(50200), closeTo(0.5, 0.01));
    expect(w[1].opacityAt(51000), 1);
    expect(w[1].opacityAt(53400), 0);
    final back = Project.fromJson(p.toJson());
    expect(back.lines.map((l) => l.image).toList(), ['/img/first.jpg', null, '/img/break.jpg', null]);
    expect(p.lines[1].toJson().containsKey('image'), isFalse, reason: 'lines without a picture keep the old format');
  });
  test('FFmpeg: line pictures overlay the background under the lyrics; audio input index follows them', () {
    lineImageExists = (_) => true;
    final lists = <String, String>{};
    writeLaneList = (path, text) => lists[path] = text;
    for (final photos in [<String>[], ['/s/1.jpg', '/s/2.jpg']]) {
      final p = longIntro()..photos = photos;
      p.lines[2].image = '/img/break.jpg';
      final a = ffmpegArgs(p: p, assPath: '/r/c.ass', fontsDir: '/r/fonts', output: '/o.mp4', durationMs: 120000, bgHex: '0x000000', accentHex: '0xffffff');
      final graph = a[a.indexOf('-filter_complex') + 1];
      final inputs = [for (var i = 0; i < a.length; i++) if (a[i] == '-i') a[i + 1]];
      final pic = inputs.indexOf('/r/li_lane0.ffconcat');
      expect(pic, greaterThanOrEqualTo(0));
      expect(lists['/r/li_lane0.ffconcat'], contains("file '/img/break.jpg'\nduration 0.100"));
      expect(lists['/r/li_lane0.ffconcat']!.split('/img/break.jpg').length - 1, 34, reason: '3.4 s in 100 ms pieces (low memory)');
      expect(inputs.last, '/a.mp3');
      expect(a[a.indexOf('-map', a.indexOf('-map') + 1) + 1], '${inputs.length - 1}:a:0');
      expect(graph, contains('[$pic:v]format=yuva420p,fps=30,crop=1080:1920'));
      expect(graph, contains("overlay=eof_action=pass:enable='between(t,50.000,53.400)'"));
      expect(graph, contains('fade=t=in:st=50.000:d=0.400:alpha=1'));
      expect(graph.indexOf('overlay'), lessThan(graph.indexOf('ass=filename')), reason: 'lyrics are drawn on top of the picture');
      expect(graph, isNot(contains('@TAIL@')));
    }
    lineImageExists = (_) => false;
    final p = longIntro()..lines[2].image = '/gone.jpg';
    lists.clear();
    final a = ffmpegArgs(p: p, assPath: '/r/c.ass', fontsDir: '/r/fonts', output: '/o.mp4', durationMs: 120000, bgHex: '0x000000', accentHex: '0xffffff');
    expect(a, isNot(contains('/gone.jpg')), reason: 'a deleted picture never breaks the export');
    expect(lists, isEmpty);
  });

  test('line videos: a line has a picture or a video, saved with the project, loops in the preview timing', () {
    final p = longIntro();
    p.lines[0].image = '/img/first.jpg';
    p.lines[0].setVideo('/vid/a.mov', startMs: 2000, lengthMs: 5000, thumb: '/vid/a.jpg');
    expect(p.lines[0].image, isNull, reason: 'choosing a video replaces the picture');
    p.lines[2].image = '/img/break.jpg';
    final all = lineImageWindows(p);
    expect(all.map((w) => [w.lineId, w.isVideo]).toList(), [['a', true], ['c', false]]);
    expect(lineImageWindows(p, videos: true).map((w) => w.lineId), ['a']);
    expect(lineImageWindows(p, videos: false).map((w) => w.lineId), ['c']);
    final v = all.first;
    expect(v.clipPositionAt(v.startMs), 2000);
    expect(v.clipPositionAt(v.startMs + 1500), 3500);
    expect(v.clipPositionAt(v.startMs + 6000), 3000, reason: 'loops after its 5 seconds');
    final back = Project.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
    final l = back.lines[0];
    expect([l.video, l.videoStartMs, l.videoMs, l.videoThumb, l.image], ['/vid/a.mov', 2000, 5000, '/vid/a.jpg', null]);
    expect(back.lines[1].toJson().containsKey('video'), isFalse);
    l.clearVideo();
    expect(l.hasVideo, isFalse);
    expect(lineImageWindows(back).map((w) => w.lineId), ['c']);
  });

  test('FFmpeg: line videos join two video lanes over the pictures and under the lyrics', () {
    lineImageExists = (_) => true;
    final lists = <String, String>{};
    writeLaneList = (path, text) => lists[path] = text;
    final p = longIntro();
    // As prepared by the renderer: each clip already cut to its window's length.
    p.lines[0].setVideo('/r/vids/v0.mp4', startMs: 0, lengthMs: 7000);
    p.lines[1].image = '/img/b.jpg';
    p.lines[2].setVideo('/r/vids/v1.mp4', startMs: 0, lengthMs: 3400);
    p.lines[3].setVideo('/r/vids/v2.mp4', startMs: 0, lengthMs: 5000);
    final a = ffmpegArgs(p: p, assPath: '/r/c.ass', fontsDir: '/r/fonts', output: '/o.mp4', durationMs: 120000, bgHex: '0x000000', accentHex: '0xffffff');
    final graph = a[a.indexOf('-filter_complex') + 1];
    final inputs = [for (var i = 0; i < a.length; i++) if (a[i] == '-i') a[i + 1]];
    final v0 = inputs.indexOf('/r/lv_lane0.ffconcat'), v1 = inputs.indexOf('/r/lv_lane1.ffconcat');
    expect([v0, v1].every((i) => i > 0), isTrue);
    expect(a[a.indexOf('/r/lv_lane0.ffconcat') - 7], '-threads', reason: 'video lanes decode with few threads (memory)');
    final lane0 = lists['/r/lv_lane0.ffconcat']!;
    expect(lane0, contains("file '/r/gap_video.mp4'\ninpoint 0\noutpoint 43.000\nfile '/r/vids/v0.mp4'\ninpoint 0\noutpoint "));
    expect(lane0, contains("file '/r/vids/v2.mp4'"));
    expect(lists['/r/lv_lane1.ffconcat'], contains("outpoint 50.000\nfile '/r/vids/v1.mp4'\ninpoint 0\noutpoint 3.400\n"));
    expect(graph, contains('[$v0:v]setpts=PTS-STARTPTS,format=yuva420p,fade=t=in:st=43.000:d=0.400:alpha=1'));
    expect(graph, contains("[lv_lane1]overlay=eof_action=pass:enable='between(t,50.000,53.400)'"));
    expect(graph.indexOf('[li_lane0]overlay'), lessThan(graph.indexOf('[lv_lane0]overlay')), reason: 'pictures first, videos over them');
    expect(graph.indexOf('[lv_lane1]overlay'), lessThan(graph.indexOf('ass=filename')), reason: 'lyrics on top');
    expect(inputs.last, '/a.mp3');
    expect(a[a.indexOf('-map', a.indexOf('-map') + 1) + 1], '${inputs.length - 1}:a:0');
  });

  test('FFmpeg: preparing a line video (cut, cover 1080x1920, dim, HDR, 30 fps, no sound)', () {
    final sdr = prepareClipArgs('/in.mov', '/c.mp4', startMs: 2500, lenMs: 5000, dim: lineImageDim);
    expect(sdr.sublist(0, 9), ['-y', '-threads', '2', '-ss', '2.500', '-t', '5.000', '-i', '/in.mov']);
    final vf = sdr[sdr.indexOf('-vf') + 1];
    expect(vf, startsWith('scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920'));
    expect(vf, contains('black@0.30'));
    expect(vf, isNot(contains('zscale')));
    expect(sdr, containsAllInOrder(['-an', '/c.mp4']));
    final hdr = prepareClipArgs('/in.mov', '/c.mp4', startMs: 0, lenMs: 5000, hdr: true);
    expect(hdr[hdr.indexOf('-vf') + 1], contains('tonemap=tonemap=hable'));
    expect(isHdrTransfer('arib-std-b67'), isTrue);
    expect(isHdrTransfer('smpte2084'), isTrue);
    expect(isHdrTransfer('bt709'), isFalse);
    expect(loopClipArgs('/c.mp4', '/v.mp4', 9400), containsAllInOrder(['-stream_loop', '-1', '-i', '/c.mp4', '-t', '9.400']));
    // Every lane clip uses identical encoder settings, so the concat demuxer can join them.
    for (final args in [sdr, loopClipArgs('/c.mp4', '/v.mp4', 9400), gapVideoArgs('/g.mp4', 10000)]) {
      expect(args.join(' '), contains(laneVideoCodec.join(' ')));
    }
  });
}
