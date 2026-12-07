// Compressor: capped-quality H.264, no upscaling, at most 30 fps, predictable size ceiling.
import 'package:flutter_test/flutter_test.dart';
import 'package:lyrics_studio/compress.dart';
import 'package:lyrics_studio/export_ass.dart';
import 'package:lyrics_studio/project.dart';
import 'package:lyrics_studio/sync.dart';

void main() {
  test('levels get smaller step by step', () {
    for (var i = 1; i < compressLevels.length; i++) {
      expect(compressLevels[i].maxKbps, lessThan(compressLevels[i - 1].maxKbps));
      expect(compressLevels[i].shortSide, lessThanOrEqualTo(compressLevels[i - 1].shortSide));
    }
    expect(compressLevel('nope').id, 'balanced', reason: 'unknown id falls back to the recommended level');
  });
  test('FFmpeg arguments: scale without upscaling, cap fps and bitrate, strip metadata', () {
    final a = compressArgs('/in.mov', '/out.mp4', compressLevel('small'));
    final vf = a[a.indexOf('-vf') + 1];
    expect(vf, contains('min(720,'));
    expect(vf, contains("fps='min(30,source_fps)'"));
    expect(a, containsAllInOrder(['-c:v', 'libx264', '-crf', '28', '-maxrate', '1400k', '-bufsize', '2800k']));
    expect(a, containsAllInOrder(['-c:a', 'aac', '-b:a', '96k']));
    expect(a, containsAllInOrder(['-map_metadata', '-1', '-movflags', '+faststart', '/out.mp4']));
    final silent = compressArgs('/in.mov', '/out.mp4', compressLevel('high'), hasAudio: false);
    expect(silent, contains('-an'));
    expect(silent, isNot(contains('0:a:0')), reason: 'a video without sound must not fail');
  });
  test('size estimate is a ceiling and never above the original', () {
    final l = compressLevel('balanced');
    expect(estimateCompressedBytes(l, 60000, 0), closeTo((2500 + 128) * 1000 / 8 * 60 * 1.03, 1));
    expect(estimateCompressedBytes(l, 60000, 1000000), 1000000);
    expect(fmtBytes(48200000), '48.2 MB');
    expect(fmtBytes(912000), '912 KB');
  });
  test('renders use the smaller-file encoder settings automatically', () {
    final p = Project('p', 't', durationMs: 10000, audioPath: '/a.mp3', lines: [LyricLine(id: 'a', text: 'x', startMs: 0)]);
    final a = ffmpegArgs(p: p, assPath: '/c.ass', fontsDir: '/f', output: '/o.mp4', durationMs: 10000, bgHex: '0x000000', accentHex: '0xffffff');
    expect(a, containsAllInOrder(['-preset', 'medium', '-crf', '21', '-maxrate', '8000k']), reason: 'High is the default');
    expect(a, containsAllInOrder(['-b:a', '192k']));
    final s = ffmpegArgs(p: p, assPath: '/c.ass', fontsDir: '/f', output: '/o.mp4', durationMs: 10000, bgHex: '0x000000', accentHex: '0xffffff', quality: renderQuality('standard'));
    expect(s, containsAllInOrder(['-crf', '26', '-maxrate', '3500k', '-b:a', '128k']));
    final b = ffmpegArgs(p: p, assPath: '/c.ass', fontsDir: '/f', output: '/o.mp4', durationMs: 10000, bgHex: '0x000000', accentHex: '0xffffff', quality: renderQuality('best'));
    expect(b, containsAllInOrder(['-crf', '18', '-maxrate', '14000k', '-b:a', '256k']));
    expect(renderQuality('nonsense').id, 'high');
  });
}
