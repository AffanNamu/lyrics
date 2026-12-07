// Builds the subtitle (ASS) track and FFmpeg arguments for the MP4 export. The dialogue windows are exactly the
// resolved cues from sync.dart — the same windows the live preview shows (ASS resolution: 10 ms).
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Size;
import 'compress.dart';
import 'letter_scene.dart';
import 'line_images.dart';
import 'nature.dart';
import 'project.dart';
import 'stills.dart';
import 'sync.dart';

String assTime(int ms) {
  final cs = (ms / 10).round();
  return '${cs ~/ 360000}:${(cs ~/ 6000 % 60).toString().padLeft(2, '0')}:${(cs ~/ 100 % 60).toString().padLeft(2, '0')}.${(cs % 100).toString().padLeft(2, '0')}';
}

/// ARGB int -> ASS &HAABBGGRR (ASS alpha 00 = opaque).
String assColor(int argb, {int alpha = 0}) {
  final r = (argb >> 16) & 255, g = (argb >> 8) & 255, b = argb & 255;
  String h(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
  return '&H${h(alpha)}${h(b)}${h(g)}${h(r)}';
}

int _contrast(int argb) {
  final r = (argb >> 16) & 255, g = (argb >> 8) & 255, b = argb & 255;
  return (r * .299 + g * .587 + b * .114) > 150 ? 0xFF0B0C10 : 0xFFFFFFFF;
}

String _escape(String t) => t.replaceAll(r'\', r'\\').replaceAll('{', r'\{').replaceAll('}', r'\}').replaceAll('\n', r'\N');

/// Karaoke word timing: each word gets a share of 92 % of the line, proportional to its length (as the browser).
String _karaoke(String text, int durMs) {
  final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final total = words.fold<int>(0, (s, w) => s + w.length + 1);
  final b = StringBuffer();
  var acc = 0, usedCs = 0;
  for (var i = 0; i < words.length; i++) {
    acc += words[i].length + 1;
    final endCs = (durMs * 0.092 * acc / total).round();
    b.write('{\\kf${endCs - usedCs}}${_escape(words[i])}${i + 1 < words.length ? ' ' : ''}');
    usedCs = endCs;
  }
  return b.toString();
}

const playResX = 1080, playResY = 1920;

String buildAss(Project p) {
  final st = p.style, font = fonts[st.font] ?? fonts['Poppins']!;
  final boxed = st.fx == 'boxed', karaoke = st.fx == 'karaoke', ink = st.fx == 'ink';
  final primary = boxed ? assColor(_contrast(st.accent)) : karaoke ? assColor(st.accent) : assColor(st.color);
  // Ink: unsung words are faint pencil (high alpha = transparent in ASS), sung words dark ink.
  final secondary = karaoke ? assColor(st.color, alpha: 0x60) : ink ? assColor(st.color, alpha: 0xC2) : assColor(st.color);
  final outline = boxed ? assColor(st.accent) : assColor(0xFF000000, alpha: 0x70);
  final back = boxed ? assColor(st.accent) : assColor(0xFF000000, alpha: 0x90);
  final b = StringBuffer()
    ..writeln('[Script Info]')
    ..writeln('ScriptType: v4.00+')
    ..writeln('PlayResX: $playResX')
    ..writeln('PlayResY: $playResY')
    ..writeln('WrapStyle: 0')
    ..writeln('ScaledBorderAndShadow: yes')
    ..writeln()
    ..writeln('[V4+ Styles]')
    ..writeln('Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding')
    ..writeln('Style: Lyric,${font.$2},${st.size.round()},$primary,$secondary,$outline,$back,${font.$3 ? -1 : 0},0,0,0,100,100,0,0,${boxed ? 3 : 1},${boxed ? 18 : ink ? 0 : 3},${boxed || ink ? 0 : 2},5,${ink ? 220 : 90},${ink ? 220 : 90},0,1')
    ..writeln('Style: Scene,Caveat,60,${assColor(st.color)},${assColor(st.color)},&H00000000,&H00000000,-1,0,0,0,100,100,0,0,1,0,0,7,0,0,0,1')
    ..writeln()
    ..writeln('[Events]')
    ..writeln('Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text');
  final y = (st.posY * playResY).round();
  for (final c in p.resolve().cues) {
    if (c.endMs <= c.startMs) continue;
    final text = st.upper ? c.text.toUpperCase() : c.text, d = c.endMs - c.startMs;
    final pos = '\\an5\\pos(${playResX ~/ 2},$y)';
    final String body;
    switch (st.fx) {
      case 'karaoke':
        body = '{$pos\\fad(100,150)}${_karaoke(text, d)}';
      case 'ink':
        body = '{$pos\\fad(150,200)}${_karaoke(text, d)}';
      case 'pop':
        body = '{$pos\\fad(80,150)\\fscx55\\fscy55\\t(0,170,\\fscx110\\fscy110)\\t(170,260,\\fscx100\\fscy100)}${_escape(text)}';
      case 'boxed':
        body = '{$pos\\fad(120,150)}${_escape(text)}';
      default:
        body = '{$pos\\fad(120,200)}${_escape(text)}';
    }
    b.writeln('Dialogue: 1,${assTime(c.startMs)},${assTime(c.endMs)},Lyric,,0,0,0,,$body');
  }
  if (letterScene(p)) _letterLayers(b, p);
  final nature = natureOf(p.theme);
  if (nature != null) b.writeAll(natureParticlesAss(nature, p.durationMs > 0 ? p.durationMs : 600000).map((l) => '$l\n'));
  return b.toString();
}

bool letterScene(Project p) => p.theme == 'letter' && p.backgroundImage == null && p.photos.isEmpty;

/// Nature theme without own photos: a still sky image is rendered on the phone and used as the background.
bool natureSky(Project p) => natureOf(p.theme) != null && p.backgroundImage == null && p.photos.isEmpty;

/// Heading on the paper and falling rose petals (vector drawings moved by the subtitle renderer).
void _letterLayers(StringBuffer b, Project p) {
  final dur = p.durationMs > 0 ? p.durationMs : 600000, paper = paperRect(const Size(1080, 1920));
  if (p.style.header.trim().isNotEmpty) {
    b.writeln('Dialogue: 1,${assTime(0)},${assTime(dur)},Scene,,0,0,0,,{\\an1\\pos(${(paper.left + paper.width * 0.15).round()},${(paper.top + paper.height * 0.15).round()})\\fs${(paper.width * 0.085).round()}\\fad(800,0)}${_escape(p.style.header)}');
  }
  double rnd(num n) { final x = math.sin(n * 127.1 + 311.7) * 43758.5453; return x - x.floorToDouble(); }
  for (var n = 0; n < 9; n++) {
    final fall = ((16 + 8 * rnd(n + 0.4)) * 1000).round(), r = 30 + 18 * rnd(n + 0.6);
    final x = (1080 * (0.04 + 0.92 * rnd(n + 0.8))).round(), sway = ((rnd(n + 0.2) - 0.5) * 160).round();
    final path = 'm 0 ${(-r).round()} b ${(r * 0.95).round()} ${(-r * 0.7).round()} ${(r * 0.8).round()} ${(r * 0.75).round()} 0 ${(r * 0.9).round()} b ${(-r * 0.8).round()} ${(r * 0.75).round()} ${(-r * 0.95).round()} ${(-r * 0.7).round()} 0 ${(-r).round()}';
    for (var s = -(fall * rnd(n)).round(); s < dur; s += fall) {
      final a = math.max(0, s), e = math.min(dur, s + fall);
      if (e <= a) continue;
      final y0 = -160 + (2240 * (a - s) / fall).round(), y1 = -160 + (2240 * (e - s) / fall).round();
      final spin = (360 * (e - a) / 1000 * (0.4 + 0.5 * rnd(n)) / math.pi).round();
      b.writeln('Dialogue: 0,${assTime(a)},${assTime(e)},Scene,,0,0,0,,{\\an7\\move($x,$y0,${x + sway},$y1)\\1c${assColor(0xFFB51D32)}\\bord0\\shad0\\frz${(n * 57) % 360}\\t(\\frz${(n * 57) % 360 + spin})\\p1}$path{\\p0}');
    }
  }
}

String _fx(String path) => path.replaceAll(r'\', '/').replaceAll(':', r'\:').replaceAll("'", r"\'");

/// FFmpeg arguments (no shell quoting involved) for a 1080x1920 30 fps MP4.
/// Whether a picture file can be read (overridable in tests). Missing pictures are skipped instead of failing the export.
bool Function(String path) lineImageExists = (path) => File(path).existsSync();

/// Repeats a single decoded picture as a 30 fps clip of [ms] (frames share one buffer, so memory stays flat).
String stillLoop(int ms) {
  final frames = (ms * 30 / 1000).ceil() + 1;
  return 'loop=loop=${frames - 1}:size=1:start=0,setpts=N/30/TB';
}

List<String> ffmpegArgs({String? letterBg, String? sceneBg, required Project p, required String assPath, required String fontsDir, required String output, required int durationMs, required String bgHex, required String accentHex, RenderQuality? quality}) {
  final secs = (durationMs / 1000).toStringAsFixed(2);
  final workDir = File(assPath).parent.path; // the render work folder (picture lanes are written there)
  final subs = "ass=filename='${_fx(assPath)}':fontsdir='${_fx(fontsDir)}'";
  final img = p.backgroundImage ?? letterBg;
  final dim = p.backgroundDim.clamp(0, 0.85).toStringAsFixed(2);
  final inputs = <String>[];
  String video;
  if (p.photos.isNotEmpty) {
    // Photo slideshow (crossfades + slow pan), dimmed for legibility, then particles and lyrics.
    final g = slideshowGraph(inputs, p.photos, durationMs, workDir: workDir);
    video = '${g.filter};[bg]drawbox=x=0:y=0:w=iw:h=ih:color=black@$dim:t=fill,@TAIL@';
  } else if (p.backgroundImage == null && sceneBg != null) {
    inputs.addAll(['-i', sceneBg]);
    video = "[0:v]scale=1188:2112,${stillLoop(durationMs)},crop=1080:1920:x='54+54*sin(t/9)':y='96+60*sin(t/11)',@TAIL@";
  } else if (p.backgroundImage == null && letterBg != null) {
    // Letter scene: a still paper-on-wood image; it must not drift, so the text stays on the paper.
    inputs.addAll(['-i', letterBg]);
    video = '[0:v]scale=1080:1920,format=yuv420p,${stillLoop(durationMs)},@TAIL@';
  } else if (img != null) {
    inputs.addAll(['-i', img]);
    // Slight overscan with a slow drift, then dim for legibility.
    video = "[0:v]scale=1188:2112:force_original_aspect_ratio=increase,crop=1188:2112,setsar=1,format=yuv420p,${stillLoop(durationMs)},"
        "crop=1080:1920:x='54+54*sin(t/6)':y='96+96*sin(t/8)',drawbox=x=0:y=0:w=iw:h=ih:color=black@$dim:t=fill,@TAIL@";
  } else {
    inputs.addAll(['-f', 'lavfi', '-i', 'color=c=$bgHex:s=1080x1920:r=30:d=$secs']);
    video = "[0:v]drawbox=x='mod(t*78,1080)-220':y='mod(t*34,1920)-180':w=520:h=520:color=$accentHex@0.34:t=fill,"
        "drawbox=x='mod(t*39+500,1080)-160':y='mod(t*23+800,1920)-160':w=320:h=320:color=$bgHex@0.42:t=fill,@TAIL@";
  }
  // Per-line pictures and videos go over the background and under the lyrics.
  var tail = '$subs,format=yuv420p[v]';
  final pics = lineImageWindows(p, durationMs: durationMs, exists: lineImageExists, videos: false);
  final vids = lineImageWindows(p, durationMs: durationMs, exists: lineImageExists, videos: true);
  if (pics.isNotEmpty || vids.isNotEmpty) {
    // Two lanes that take turns, so a picture can fade out while the next fades in (see stills.dart).
    // Pictures are prepared by the renderer: 1134x2016 JPEG, already dimmed.
    final lanes = [<Still>[], <Still>[]];
    for (var k = 0; k < pics.length; k++) {
      final w = pics[k];
      lanes[k % 2].add(Still(w.path, w.startMs, w.endMs, fadeInMs: lineImageFadeMs, fadeOutMs: lineImageFadeMs, panX: '54*P', panY: '96*P'));
    }
    final g = StringBuffer('format=yuv420p[li_b0]');
    var n = 0;
    for (var l = 0; l < 2; l++) {
      if (lanes[l].isEmpty) continue;
      g.write(';${addLane(inputs, lanes[l], 'li_lane$l', workDir: workDir, totalMs: durationMs, padW: 1134, padH: 2016)}');
      g.write(";[li_b$n][li_lane$l]overlay=eof_action=pass:enable='${laneEnable(lanes[l])}'[li_b${n + 1}]");
      n++;
    }
    // Line videos: prepared by the renderer as 1080x1920 dimmed clips of exactly their window's length
    // (see stills.dart), joined into two video lanes that take turns.
    final vlanes = [<Still>[], <Still>[]];
    for (var k = 0; k < vids.length; k++) {
      final w = vids[k];
      vlanes[k % 2].add(Still(w.path, w.startMs, w.endMs, fadeInMs: lineImageFadeMs, fadeOutMs: lineImageFadeMs));
    }
    for (var l = 0; l < 2; l++) {
      if (vlanes[l].isEmpty) continue;
      g.write(';${addVideoLane(inputs, vlanes[l], 'lv_lane$l', workDir: workDir, totalMs: durationMs)}');
      g.write(";[li_b$n][lv_lane$l]overlay=eof_action=pass:enable='${laneEnable(vlanes[l])}'[li_b${n + 1}]");
      n++;
    }
    g.write(';[li_b$n]$subs,format=yuv420p[v]');
    tail = g.toString();
  }
  video = video.replaceFirst('@TAIL@', tail);
  final audioIndex = inputs.where((a) => a == '-i').length;
  return [
    '-y', ...inputs, '-i', p.audioPath!, //
    '-filter_complex', video, '-map', '[v]', '-map', '$audioIndex:a:0',
    '-t', secs, '-r', '30', ...renderVideoCodecArgs(quality),
    ...renderAudioCodecArgs(quality), '-shortest', '-movflags', '+faststart', output,
  ];
}

/// Lines that will not appear in the export (not timed and not placeable), for a warning before rendering.
int hiddenLineCount(Project p) => p.resolve().unplaced.length;

List<Cue> exportCues(Project p) => p.resolve().cues;
