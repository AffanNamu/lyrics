// Optional picture or short video per lyric line: while that line is on screen its picture fills the background (fade in,
// slow drift, dimmed so the words stay readable); lines without a picture keep the template background.
// The live preview and the FFmpeg export both use [lineImageWindows], so they show the same picture at the same time.
import 'dart:math' as math;
import 'project.dart';

const lineImageFadeMs = 400;
const lineImageDim = 0.3;

/// Pictures in the live preview are decoded at most this wide. Without it a 48 MP iPhone 17 photo takes ~200 MB
/// of memory each time it appears.
const previewDecodeWidth = 1080;

class LineImageWindow {
  const LineImageWindow(this.lineId, this.path, this.startMs, this.endMs, {this.clipStartMs = 0, this.clipMs = 0});
  final String lineId, path;

  /// For a line video: the part of the clip used (it loops while the line is on screen). 0 = a picture.
  final int clipStartMs, clipMs;
  bool get isVideo => clipMs > 0;

  /// Position inside the source clip at [tMs] (looping).
  int clipPositionAt(int tMs) => clipStartMs + (clipMs <= 0 ? 0 : math.max(0, tMs - startMs) % clipMs);

  /// Visible from the line's start until it ends plus one fade, so a picture on the next line fades in over it.
  final int startMs, endMs;
  int get lengthMs => endMs - startMs;

  /// Opacity at [tMs] (fade in at the start, fade out at the end).
  double opacityAt(int tMs) {
    if (tMs < startMs || tMs >= endMs) return 0;
    final a = (tMs - startMs) / lineImageFadeMs, b = (endMs - tMs) / lineImageFadeMs;
    return math.min(1.0, math.min(a, b)).clamp(0.0, 1.0);
  }

  /// 0 → 1 over the window, for the slow drift.
  double progressAt(int tMs) => lengthMs <= 0 ? 0 : ((tMs - startMs) / lengthMs).clamp(0.0, 1.0);
}

/// Pictures and videos in play order (later lines draw on top). Uses the same cue timing as the lyrics.
/// [videos]: false = pictures only, true = videos only, null = both.
List<LineImageWindow> lineImageWindows(Project p, {int? durationMs, bool Function(String path)? exists, bool? videos}) {
  final byId = {
    for (final l in p.lines)
      if (l.hasVideo && videos != false)
        l.id: l
      else if (l.image != null && l.image!.isNotEmpty && videos != true)
        l.id: l
  };
  if (byId.isEmpty) return const [];
  final end = durationMs ?? (p.durationMs > 0 ? p.durationMs : null);
  final out = <LineImageWindow>[];
  for (final c in p.resolve().cues) {
    final l = byId[c.id];
    if (l == null) continue;
    final video = l.hasVideo;
    final path = video ? l.video! : l.image!;
    if (exists != null && !exists(path)) continue;
    var e = c.endMs + lineImageFadeMs;
    if (end != null) e = math.min(e, end);
    if (e - c.startMs < 200) continue; // too short to show
    out.add(video ? LineImageWindow(c.id, path, c.startMs, e, clipStartMs: l.videoStartMs, clipMs: l.videoMs) : LineImageWindow(c.id, path, c.startMs, e));
  }
  return out;
}
