// Optional picture per lyric line: while that line is on screen its picture fills the background (fade in,
// slow drift, dimmed so the words stay readable); lines without a picture keep the template background.
// The live preview and the FFmpeg export both use [lineImageWindows], so they show the same picture at the same time.
import 'dart:math' as math;
import 'project.dart';

const lineImageFadeMs = 400;
const lineImageDim = 0.3;

class LineImageWindow {
  const LineImageWindow(this.lineId, this.path, this.startMs, this.endMs);
  final String lineId, path;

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

/// Pictures in play order (later lines draw on top). Uses the same cue timing as the lyrics.
List<LineImageWindow> lineImageWindows(Project p, {int? durationMs, bool Function(String path)? exists}) {
  final image = {for (final l in p.lines) if (l.image != null && l.image!.isNotEmpty) l.id: l.image!};
  if (image.isEmpty) return const [];
  final end = durationMs ?? (p.durationMs > 0 ? p.durationMs : null);
  final out = <LineImageWindow>[];
  for (final c in p.resolve().cues) {
    final path = image[c.id];
    if (path == null || (exists != null && !exists(path))) continue;
    var e = c.endMs + lineImageFadeMs;
    if (end != null) e = math.min(e, end);
    if (e - c.startMs < 200) continue; // too short to show
    out.add(LineImageWindow(c.id, path, c.startMs, e));
  }
  return out;
}
