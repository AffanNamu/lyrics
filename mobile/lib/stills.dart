// Pictures in an export (line pictures, photo slideshow) are played as "lanes": one FFmpeg input per lane built
// from a concat list (picture, picture, transparent gap, …), so only ONE picture per lane is in memory at a time.
// The old way opened every picture as its own input and decoded it 30 times a second: with ~15 line pictures the
// render used over 1 GB and iOS closed the app halfway. With lanes memory stays the same for 1 or 60 pictures.
//
// Pictures must be prepared first (services.dart): same size per lane, JPEG, so the decoder never changes format
// mid-stream. Gaps use a black JPEG of the same size (`gap_<w>x<h>.jpg` in the work folder); the overlay is
// switched off there with [laneEnable].
import 'dart:io';

class Still {
  const Still(this.path, this.startMs, this.endMs, {this.fadeInMs = 0, this.fadeOutMs = 0, this.panX = '0', this.panY = '0'});
  final String path;
  final int startMs, endMs, fadeInMs, fadeOutMs;

  /// Crop offset expressions in terms of `P` = progress 0→1 through this picture (and `t` = video time).
  final String panX, panY;
}

const laneChunkMs = 100;

String gapPicture(String workDir, int w, int h) => '$workDir/gap_${w}x$h.jpg';

String _s(int ms) => (ms / 1000).toStringAsFixed(3);
String _q(String path) => "'${path.replaceAll("'", r"'\''")}'";

/// ffconcat text: gaps (black, hidden by [laneEnable]) and pictures back to back from 0 to [totalMs]. Overlaps are cut.
String laneConcat(List<Still> lane, String gap, int totalMs) {
  final b = StringBuffer('ffconcat version 1.0\n');
  var at = 0;
  String last = gap;
  void add(String path, int ms) {
    // Short pieces: FFmpeg turns each piece into all its 30 fps frames at once, and the fades copy every one of
    // them — a 14 s photo held as one piece queued ~400 full frames (GBs). 100 ms pieces keep that to 3 frames;
    // JPEG decodes fast enough to re-read the picture 10 times a second.
    for (var left = ms; left > 0; left -= laneChunkMs) {
      b.write('file ${_q(path)}\nduration ${_s(left < laneChunkMs ? left : laneChunkMs)}\n');
    }
    if (ms > 0) last = path;
  }

  for (final s in lane) {
    final start = s.startMs.clamp(at, totalMs), end = s.endMs.clamp(start, totalMs);
    add(gap, start - at);
    add(s.path, end - start);
    at = end;
  }
  add(gap, totalMs - at + 1000); // run a little past the end; the output is cut with -t
  b.write('file ${_q(last)}\n'); // concat needs the last picture repeated to honour its duration
  return b.toString();
}

/// Filter for lane input [index]: 30 fps, crop [w]x[h] with each picture's pan, fades, ending in [label].
String laneFilter(int index, List<Still> lane, String label, {int w = 1080, int h = 1920}) {
  String piecewise(String Function(Still) expr) {
    var e = '0';
    for (final s in lane.reversed) {
      final len = (s.endMs - s.startMs) <= 0 ? '1' : _s(s.endMs - s.startMs);
      final p = 'min(1,max(0,(t-${_s(s.startMs)})/$len))';
      e = 'if(between(t,${_s(s.startMs)},${_s(s.endMs)}),${expr(s).replaceAll('P', p)},$e)';
    }
    return e;
  }

  final f = StringBuffer("[$index:v]format=yuva420p,fps=30,crop=$w:$h:x='${piecewise((s) => s.panX)}':y='${piecewise((s) => s.panY)}'");
  for (final s in lane) {
    if (s.fadeInMs > 0) {
      final a = _s(s.startMs), d = _s(s.fadeInMs);
      f.write(",fade=t=in:st=$a:d=$d:alpha=1:enable='between(t,$a,${_s(s.startMs + s.fadeInMs)})'");
    }
    if (s.fadeOutMs > 0) {
      final a = _s(s.endMs - s.fadeOutMs), d = _s(s.fadeOutMs);
      f.write(",fade=t=out:st=$a:d=$d:alpha=1:enable='between(t,$a,${_s(s.endMs)})'");
    }
  }
  f.write('[$label]');
  return f.toString();
}

/// Writes a lane's concat list; overridable in tests.
void Function(String path, String text) writeLaneList = (path, text) => File(path).writeAsStringSync(text);

/// Adds the lane's input to [inputs] and returns its filter.
String addLane(List<String> inputs, List<Still> lane, String label, {required String workDir, required int totalMs, required int padW, required int padH}) {
  final index = inputs.where((a) => a == '-i').length;
  final list = '$workDir/$label.ffconcat';
  writeLaneList(list, laneConcat(lane, gapPicture(workDir, padW, padH), totalMs));
  inputs.addAll(['-f', 'concat', '-safe', '0', '-i', list]);
  return laneFilter(index, lane, label);
}

/// One-off FFmpeg run that shrinks a phone photo (often 12+ MP) to a lane picture: cover-crop to [w]x[h],
/// optionally dimmed, JPEG. Done once per picture before the render.
List<String> prepareStillArgs(String src, String out, int w, int h, {double dim = 0}) => [
      '-y', '-i', src, '-frames:v', '1',
      '-vf', 'scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h,setsar=1'
          '${dim > 0 ? ',drawbox=x=0:y=0:w=iw:h=ih:color=black@${dim.toStringAsFixed(2)}:t=fill' : ''},format=yuvj420p',
      '-q:v', '2', out, // high JPEG quality: these pictures fill the screen
    ];

/// The filler picture for the gaps in a lane (never shown).
List<String> gapPictureArgs(String out, int w, int h) => ['-y', '-f', 'lavfi', '-i', 'color=c=black:s=${w}x$h,format=yuvj420p', '-frames:v', '1', '-q:v', '5', out];

/// Overlay `enable` expression: on only while one of the lane's pictures is showing.
String laneEnable(List<Still> lane) => lane.map((s) => 'between(t,${_s(s.startMs)},${_s(s.endMs)})').join('+');

// ---- Line videos -------------------------------------------------------------------------------------------------
// A lyric line can have a short video clip (≤ 6 s) instead of a picture. Before the render each clip is prepared
// ONCE: cut to the chosen part, cover-cropped to 1080x1920, dimmed, HDR iPhone footage converted to normal colours,
// 30 fps, no sound, then looped to exactly the line's on-screen time. All prepared clips (and the gap filler) use
// identical encoder settings so they can be joined by FFmpeg's concat demuxer into two "video lanes", which keeps
// memory flat however many lines have videos.

/// Encoder settings shared by every prepared lane clip (must be identical for concat). High quality: these are
/// intermediate files, re-encoded once more by the final render.
const laneVideoCodec = ['-r', '30', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '16', '-g', '30', '-bf', '0', '-pix_fmt', 'yuv420p', '-video_track_timescale', '30000', '-an'];

/// HDR (HLG / PQ, as recorded by recent iPhones) → normal video colours.
const hdrToSdr = 'zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p';

bool isHdrTransfer(String? colorTransfer) => colorTransfer == 'smpte2084' || colorTransfer == 'arib-std-b67';

/// Step 1: the chosen part of the clip, as a 1080x1920 dimmed lane clip of [lenMs] (its own length).
List<String> prepareClipArgs(String src, String out, {required int startMs, required int lenMs, bool hdr = false, double dim = 0}) => [
      // Two threads: a 4K HEVC iPhone clip otherwise needs ~750 MB to decode; with two it stays near 500 MB.
      '-y', '-threads', '2', '-ss', _s(startMs), '-t', _s(lenMs), '-i', src,
      '-map', '0:v:0', '-filter_threads', '1', '-threads', '2',
      // Resize first (cheap), then convert HDR colours on the small picture.
      '-vf', 'scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1${hdr ? ',$hdrToSdr' : ''},fps=30'
          '${dim > 0 ? ',drawbox=x=0:y=0:w=iw:h=ih:color=black@${dim.toStringAsFixed(2)}:t=fill' : ''},format=yuv420p',
      ...laneVideoCodec, out,
    ];

/// Step 2 (only when the line is longer than the clip): loop the prepared clip to [lenMs].
List<String> loopClipArgs(String src, String out, int lenMs) => ['-y', '-stream_loop', '-1', '-i', src, '-t', _s(lenMs), '-map', '0:v:0', ...laneVideoCodec, out];

/// Black filler for the gaps between line videos (hidden by the overlay's enable expression).
List<String> gapVideoArgs(String out, int lenMs) => ['-y', '-f', 'lavfi', '-i', 'color=c=black:s=1080x1920:r=30', '-t', _s(lenMs), ...laneVideoCodec, out];

String gapVideo(String workDir) => '$workDir/gap_video.mp4';

/// ffconcat for a video lane: gap filler cut to each gap, then each prepared clip cut to its window.
String videoLaneConcat(List<Still> lane, String gap, int totalMs) {
  final b = StringBuffer('ffconcat version 1.0\n');
  var at = 0;
  void add(String path, int ms) {
    if (ms <= 0) return;
    b.write('file ${_q(path)}\ninpoint 0\noutpoint ${_s(ms)}\n');
  }

  for (final s in lane) {
    final start = s.startMs.clamp(at, totalMs), end = s.endMs.clamp(start, totalMs);
    add(gap, start - at);
    add(s.path, end - start);
    at = end;
  }
  add(gap, totalMs - at + 1000);
  return b.toString();
}

/// Adds a video lane's input and returns its filter (fades only; the clips are already sized and dimmed).
String addVideoLane(List<String> inputs, List<Still> lane, String label, {required String workDir, required int totalMs}) {
  final index = inputs.where((a) => a == '-i').length;
  final list = '$workDir/$label.ffconcat';
  writeLaneList(list, videoLaneConcat(lane, gapVideo(workDir), totalMs));
  // Two decoder threads per lane keep memory down (each decoder thread holds its own frames).
  inputs.addAll(['-threads', '2', '-f', 'concat', '-safe', '0', '-i', list]);
  final f = StringBuffer('[$index:v]setpts=PTS-STARTPTS,format=yuva420p');
  for (final s in lane) {
    if (s.fadeInMs > 0) {
      final a = _s(s.startMs);
      f.write(",fade=t=in:st=$a:d=${_s(s.fadeInMs)}:alpha=1:enable='between(t,$a,${_s(s.startMs + s.fadeInMs)})'");
    }
    if (s.fadeOutMs > 0) {
      final a = _s(s.endMs - s.fadeOutMs);
      f.write(",fade=t=out:st=$a:d=${_s(s.fadeOutMs)}:alpha=1:enable='between(t,$a,${_s(s.endMs)})'");
    }
  }
  f.write('[$label]');
  return f.toString();
}
