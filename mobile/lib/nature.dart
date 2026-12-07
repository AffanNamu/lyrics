// Nature templates (Green Leaves, Cherry Blossom, Forest Fireflies, Golden Fields, Gentle Rain) and the photo
// slideshow shared by every non-letter theme. The same timing rules drive the live preview and the MP4 export:
// - slideshow: photo k is shown from k*seg to (k+1)*seg (cycling), with a 1 s crossfade and a slow pan;
// - particles: animated in the preview by a painter, and in the export as vector drawings in the subtitle track.
import 'dart:math' as math;
import 'dart:ui';
import 'stills.dart';

class NatureTheme {
  const NatureTheme(this.id, this.name, this.description, this.sky, this.particle, this.style, {this.builtInPhotos = const []});
  final String id, name, description, particle;

  /// Photos bundled with the template (asset paths); copied into the project when the template is chosen.
  final List<String> builtInPhotos;
  final List<Color> sky; // top, middle, bottom
  final ({String fx, String font, int color, int accent, double posY, double size}) style;
}

const natureThemes = [
  NatureTheme('madinah', 'Madinah', 'Masjid an-Nabawi photos with golden light', [Color(0xFF0B1E4A), Color(0xFF2A4B8C), Color(0xFF6B4A2A)], 'glow',
      (fx: 'fade', font: 'Playfair Display', color: 0xFFFFFFFF, accent: 0xFFFFD27A, posY: 0.8, size: 64),
      builtInPhotos: ['assets/templates/madinah_dusk.jpg', 'assets/templates/madinah_day.jpg']),
  NatureTheme('leaves', 'Green Leaves', 'Fresh leaves drifting down', [Color(0xFF0F3D22), Color(0xFF2E7D32), Color(0xFF0A2614)], 'leaf',
      (fx: 'fade', font: 'Poppins', color: 0xFFFFFFFF, accent: 0xFFB9F6CA, posY: 0.74, size: 70)),
  NatureTheme('blossom', 'Cherry Blossom', 'Soft pink petals in spring light', [Color(0xFFFCE4EC), Color(0xFFF2A7C3), Color(0xFF8E5A7E)], 'blossom',
      (fx: 'karaoke', font: 'Playfair Display', color: 0xFFFFFFFF, accent: 0xFFFFE0EC, posY: 0.72, size: 68)),
  NatureTheme('fireflies', 'Forest Fireflies', 'Glowing fireflies in a dark forest', [Color(0xFF07170F), Color(0xFF14402A), Color(0xFF020805)], 'firefly',
      (fx: 'fade', font: 'Inter', color: 0xFFFFF6C8, accent: 0xFFE8FF8A, posY: 0.5, size: 66)),
  NatureTheme('fields', 'Golden Fields', 'Warm sunset with floating seeds', [Color(0xFFFFD08A), Color(0xFFE08A3C), Color(0xFF5B3A1A)], 'seed',
      (fx: 'pop', font: 'Space Grotesk', color: 0xFFFFFFFF, accent: 0xFFFFE6B0, posY: 0.7, size: 72)),
  NatureTheme('rain', 'Gentle Rain', 'Calm rain on a blue evening', [Color(0xFF22313F), Color(0xFF3A5269), Color(0xFF0E161F)], 'rain',
      (fx: 'fade', font: 'Inter', color: 0xFFFFFFFF, accent: 0xFFB3E5FC, posY: 0.6, size: 64)),
];

NatureTheme? natureOf(String id) => natureThemes.where((n) => n.id == id).firstOrNull;

/// Up to 50 photos: a picture-only video (song + photos, no lyrics) is a common use. Memory does not grow with the
/// number of photos (stills.dart).
const maxPhotos = 50, slideFadeMs = 1000;

/// Length of one slide: 7 s normally, shorter (down to 2.5 s) when there are many photos so every photo is shown,
/// and never more than 60 slides.
int slideSegMs(int durationMs, [int photos = 1]) {
  final fit = photos > 1 ? (durationMs / photos).floor() : 7000;
  return math.max((durationMs / 60).ceil(), fit.clamp(2500, 7000));
}

double _rnd(num n) {
  final x = math.sin(n * 127.1 + 311.7) * 43758.5453;
  return x - x.floorToDouble();
}

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

/// Sky gradient + soft light (used when there are no photos, and as a still export background).
void paintNatureSky(Canvas c, Size s, NatureTheme n) {
  final r = Offset.zero & s;
  c.drawRect(r, Paint()..shader = Gradient.linear(r.topCenter, r.bottomCenter, n.sky, [0, 0.55, 1]));
  final glow = n.particle == 'seed' ? const Color(0x99FFF1C1) : n.particle == 'firefly' ? const Color(0x2296FFB0) : const Color(0x33FFFFFF);
  c.drawRect(r, Paint()..shader = Gradient.radial(Offset(s.width * 0.7, s.height * 0.18), s.height * 0.6, [glow, const Color(0x00FFFFFF)]));
  if (n.particle == 'leaf' || n.particle == 'fireflies') {
    for (var i = 0; i < 5; i++) {
      final x = s.width * (0.1 + 0.2 * i);
      c.drawPath(
          Path()
            ..moveTo(x - s.width * 0.03, 0)
            ..lineTo(x + s.width * 0.05, 0)
            ..lineTo(x + s.width * 0.35, s.height)
            ..lineTo(x + s.width * 0.18, s.height)
            ..close(),
          Paint()..color = const Color(0x0DFFFFFF));
    }
  }
  c.drawRect(r, Paint()..shader = Gradient.radial(r.center, s.longestSide * 0.75, [const Color(0x00000000), const Color(0x73000000)], [0.45, 1]));
}

Path leafPath(double r) => Path()
  ..moveTo(0, -r)
  ..cubicTo(r * 0.62, -r * 0.6, r * 0.62, r * 0.6, 0, r * 1.05)
  ..cubicTo(-r * 0.62, r * 0.6, -r * 0.62, -r * 0.6, 0, -r);

const _leafColors = [Color(0xFF66BB6A), Color(0xFF9CCC65), Color(0xFF2E7D32), Color(0xFFC5E1A5), Color(0xFF43A047)];
const _blossomColors = [Color(0xFFF8BBD0), Color(0xFFF48FB1), Color(0xFFFCE4EC)];

/// Animated particles for the live preview, t in seconds.
void paintNatureParticles(Canvas c, Size s, NatureTheme n, double t) {
  final w = s.width, h = s.height, k = math.min(w, h) / 1080;
  switch (n.particle) {
    case 'leaf':
    case 'blossom':
      final leaf = n.particle == 'leaf', count = leaf ? 12 : 18;
      for (var i = 0; i < count; i++) {
        final dur = (leaf ? 10 : 12) + 6 * _rnd(i + 0.4), ph = ((t + dur * _rnd(i)) % dur) / dur;
        final y = -h * 0.08 + ph * h * 1.16, x = w * _rnd(i + 0.8) + math.sin(t * 0.8 + i * 1.3) * 60 * k;
        final r = (leaf ? 26 + 16 * _rnd(i + 0.6) : 14 + 9 * _rnd(i + 0.6)) * k;
        c.save();
        c.translate(x, y);
        c.rotate(t * (0.6 + 0.6 * _rnd(i)) + i);
        c.scale(1, 0.55 + 0.45 * math.cos(t * 1.4 + i)); // flutter / tumble
        final col = leaf ? _leafColors[i % _leafColors.length] : _blossomColors[i % _blossomColors.length];
        c.drawPath(leafPath(r), Paint()..color = col.withValues(alpha: 0.92));
        if (leaf) c.drawLine(Offset(0, -r * 0.8), Offset(0, r * 0.9), Paint()..color = _mix(col, const Color(0xFF1B5E20), 0.5)..strokeWidth = 1.6 * k);
        c.restore();
      }
    case 'firefly':
      for (var i = 0; i < 16; i++) {
        final x = w * (0.08 + 0.84 * _rnd(i)) + math.sin(t * 0.35 + i * 2.1) * 70 * k;
        final y = h * (0.15 + 0.75 * _rnd(i + 0.5)) + math.cos(t * 0.28 + i) * 90 * k;
        final a = (0.5 + 0.5 * math.sin(t * (1.2 + _rnd(i)) + i * 3)).clamp(0.0, 1.0);
        c.drawCircle(Offset(x, y), 22 * k, Paint()..color = Color.fromRGBO(220, 255, 140, 0.25 * a)..maskFilter = MaskFilter.blur(BlurStyle.normal, 14 * k));
        c.drawCircle(Offset(x, y), 4.5 * k, Paint()..color = Color.fromRGBO(240, 255, 190, a));
      }
    case 'seed':
      for (var i = 0; i < 22; i++) {
        final dur = 14 + 8 * _rnd(i + 0.4), ph = ((t + dur * _rnd(i)) % dur) / dur;
        final x = w * (_rnd(i + 0.8) - 0.1) + ph * w * 0.35, y = h * (1.05 - ph * 1.1) + math.sin(t + i) * 30 * k;
        c.drawCircle(Offset(x, y), (3 + 3 * _rnd(i)) * k, Paint()..color = const Color(0xE6FFFFFF)..maskFilter = MaskFilter.blur(BlurStyle.normal, 2.5 * k));
      }
    case 'glow':
      // Warm light motes rising slowly, like lantern light.
      for (var i = 0; i < 26; i++) {
        final dur = 12 + 8 * _rnd(i + 0.4), ph = ((t + dur * _rnd(i)) % dur) / dur;
        final x = w * _rnd(i + 0.8) + math.sin(t * 0.5 + i) * 30 * k, y = h * (1.05 - ph * 1.1);
        final a = (math.sin(ph * math.pi) * (0.55 + 0.45 * math.sin(t * 2 + i))).clamp(0.0, 1.0);
        c.drawCircle(Offset(x, y), (10 + 8 * _rnd(i)) * k, Paint()..color = Color.fromRGBO(255, 214, 130, 0.35 * a)..maskFilter = MaskFilter.blur(BlurStyle.normal, 9 * k));
        c.drawCircle(Offset(x, y), (2 + 2 * _rnd(i + 0.2)) * k, Paint()..color = Color.fromRGBO(255, 240, 200, a));
      }
    case 'rain':
      final p = Paint()
        ..color = const Color(0x66E3F2FD)
        ..strokeWidth = 2 * k;
      for (var i = 0; i < 80; i++) {
        final sp = 0.9 + 0.5 * _rnd(i), ph = ((t / sp + _rnd(i)) % 1);
        final x = w * _rnd(i + 0.3) - ph * 60 * k, y = -h * 0.05 + ph * h * 1.1;
        c.drawLine(Offset(x, y), Offset(x - 8 * k, y + 60 * k), p);
      }
  }
}

// ---- export: particles as ASS vector drawings (1080 x 1920 coordinates) ----------------------------------------
String _assTime(int ms) {
  final cs = (ms / 10).round();
  return '${cs ~/ 360000}:${(cs ~/ 6000 % 60).toString().padLeft(2, '0')}:${(cs ~/ 100 % 60).toString().padLeft(2, '0')}.${(cs % 100).toString().padLeft(2, '0')}';
}

String _bgr(Color c) {
  String h(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0').toUpperCase();
  return '&H${h(c.b)}${h(c.g)}${h(c.r)}&';
}

String _leafDrawing(double r) {
  int v(double x) => x.round();
  return 'm 0 ${v(-r)} b ${v(r * 0.62)} ${v(-r * 0.6)} ${v(r * 0.62)} ${v(r * 0.6)} 0 ${v(r * 1.05)} b ${v(-r * 0.62)} ${v(r * 0.6)} ${v(-r * 0.62)} ${v(-r * 0.6)} 0 ${v(-r)}';
}

/// Dialogue lines (style "Scene", layer 0) for the theme's particles over [durMs].
List<String> natureParticlesAss(NatureTheme n, int durMs) {
  final out = <String>[];
  void ev(int a, int e, String tags, String drawing) {
    if (e > a) out.add('Dialogue: 0,${_assTime(a)},${_assTime(e)},Scene,,0,0,0,,{\\bord0\\shad0$tags\\p1}$drawing{\\p0}');
  }

  switch (n.particle) {
    case 'leaf':
    case 'blossom':
      final leaf = n.particle == 'leaf', count = leaf ? 12 : 18;
      for (var i = 0; i < count; i++) {
        final fall = (((leaf ? 10 : 12) + 6 * _rnd(i + 0.4)) * 1000).round();
        final r = leaf ? 26 + 16 * _rnd(i + 0.6) : 14 + 9 * _rnd(i + 0.6);
        final x = (1080 * _rnd(i + 0.8)).round(), sway = ((_rnd(i + 0.2) - 0.5) * 240).round();
        final col = leaf ? _leafColors[i % _leafColors.length] : _blossomColors[i % _blossomColors.length];
        for (var s = -(fall * _rnd(i)).round(); s < durMs; s += fall) {
          final a = math.max(0, s), e = math.min(durMs, s + fall);
          final y0 = -160 + (2240 * (a - s) / fall).round(), y1 = -160 + (2240 * (e - s) / fall).round();
          final rot = (i * 47) % 360, spin = (220 * (e - a) / 1000 * (0.6 + 0.6 * _rnd(i))).round();
          ev(a, e, '\\an7\\move($x,$y0,${x + sway},$y1)\\1c${_bgr(col)}\\alpha&H10&\\frz$rot\\t(\\frz${rot + spin})\\fscy60\\t(0,${(e - a) ~/ 2},\\fscy100)\\t(${(e - a) ~/ 2},${e - a},\\fscy55)', _leafDrawing(r));
        }
      }
    case 'firefly':
      for (var i = 0; i < 16; i++) {
        const life = 7000;
        for (var s = -(life * _rnd(i)).round(), j = 0; s < durMs; s += life, j++) {
          final a = math.max(0, s), e = math.min(durMs, s + life);
          final x0 = (1080 * (0.08 + 0.84 * _rnd(i * 13 + j))).round(), y0 = (1920 * (0.15 + 0.75 * _rnd(i * 7 + j + 0.5))).round();
          final x1 = x0 + ((_rnd(i + j + 0.3) - 0.5) * 220).round(), y1 = y0 + ((_rnd(i + j + 0.9) - 0.5) * 260).round();
          ev(a, e, '\\an5\\move($x0,$y0,$x1,$y1)\\1c&HB4FFE6&\\blur6\\fad(1500,1500)', 'm -9 0 b -9 -12 9 -12 9 0 b 9 12 -9 12 -9 0');
        }
      }
    case 'glow':
      for (var i = 0; i < 26; i++) {
        final life = ((12 + 8 * _rnd(i + 0.4)) * 1000).round();
        for (var s = -(life * _rnd(i)).round(); s < durMs; s += life) {
          final a = math.max(0, s), e = math.min(durMs, s + life);
          final x0 = (1080 * _rnd(i + 0.8)).round(), x1 = x0 + ((_rnd(i + 0.1) - 0.5) * 120).round();
          final y0 = (1920 * (1.05 - 1.1 * (a - s) / life)).round(), y1 = (1920 * (1.05 - 1.1 * (e - s) / life)).round();
          final r = (6 + 5 * _rnd(i)).round();
          ev(a, e, '\\an5\\move($x0,$y0,$x1,$y1)\\1c&H82D6FF&\\blur5\\fad(${(e - a) ~/ 3},${(e - a) ~/ 3})', 'm -$r 0 b -$r -$r $r -$r $r 0 b $r $r -$r $r -$r 0');
        }
      }
    case 'seed':
      for (var i = 0; i < 22; i++) {
        final life = ((14 + 8 * _rnd(i + 0.4)) * 1000).round();
        for (var s = -(life * _rnd(i)).round(); s < durMs; s += life) {
          final a = math.max(0, s), e = math.min(durMs, s + life);
          final x0 = (1080 * (_rnd(i + 0.8) - 0.1) + 378 * (a - s) / life).round(), x1 = (1080 * (_rnd(i + 0.8) - 0.1) + 378 * (e - s) / life).round();
          final y0 = (1920 * (1.05 - 1.1 * (a - s) / life)).round(), y1 = (1920 * (1.05 - 1.1 * (e - s) / life)).round();
          final r = (3 + 3 * _rnd(i)).round() + 2;
          ev(a, e, '\\an5\\move($x0,$y0,$x1,$y1)\\1c&HFFFFFF&\\alpha&H20&\\blur2', 'm -$r 0 b -$r -$r $r -$r $r 0 b $r $r -$r $r -$r 0');
        }
      }
    case 'rain':
      // Two staggered "sheets" of streaks falling one screen height every 0.9 s.
      String sheet(int seed) {
        final b = StringBuffer();
        for (var i = 0; i < 40; i++) {
          final x = (1140 * _rnd(seed * 100 + i)).round() - 30, y = (1920 * _rnd(seed * 100 + i + 0.5)).round();
          b.write('m $x $y l ${x + 2} $y l ${x - 6} ${y + 60} l ${x - 8} ${y + 60} ');
        }
        return b.toString().trim();
      }
      for (var sh = 0; sh < 2; sh++) {
        const period = 900;
        for (var s = -sh * 450; s < durMs; s += period) {
          final a = math.max(0, s), e = math.min(durMs, s + period);
          final y0 = -1920 + (1920 * (a - s) / period).round(), y1 = -1920 + (1920 * (e - s) / period).round();
          for (final off in [0, 1920]) {
            ev(a, e, '\\an7\\move(0,${y0 + off},-40,${y1 + off})\\1c&HFDF2E3&\\alpha&HA0&', sheet(sh));
          }
        }
      }
  }
  return out;
}

// ---- export: photo slideshow ------------------------------------------------------------------------------------
String _fx(String path) => path.replaceAll(r'\', '/').replaceAll(':', r'\:').replaceAll("'", r"\'");

/// FFmpeg inputs (added to [inputs]) and filter for the slideshow, ending in the label [bg]. Slide k shows
/// photos[k % n] from k*seg with a [slideFadeMs] crossfade and a slow pan (alternating direction), 1080x1920 30 fps.
/// Photos must be prepared as 1188x2112 JPEG. Two lanes (stills.dart): even slides form an always-opaque base
/// (each held until the next even slide), odd slides fade in and out on top of it — one photo per lane in memory.
({String filter, int count}) slideshowGraph(List<String> inputs, List<String> photos, int durMs, {required String workDir}) {
  final seg = slideSegMs(durMs, photos.length), n = math.max(1, (durMs / seg).ceil());
  final len = seg + slideFadeMs;
  final even = <Still>[], odd = <Still>[];
  for (var k = 0; k < n; k++) {
    final pan = k.isEven ? '108*P' : '108-108*P';
    // Progress over the slide's own length (seg + fade), as before; the even base may be held longer.
    final x = pan.replaceAll('P', 'min(1,(t-${(k * seg / 1000).toStringAsFixed(3)})/${(len / 1000).toStringAsFixed(3)})');
    const y = '96+48*sin(t/3)';
    final start = k * seg;
    if (k.isEven) {
      even.add(Still(photos[k % photos.length], start, k + 2 < n ? (k + 2) * seg : durMs, panX: x, panY: y));
    } else {
      final end = math.min(durMs, (k + 1) * seg + slideFadeMs);
      odd.add(Still(photos[k % photos.length], start, end, fadeInMs: slideFadeMs, fadeOutMs: end < durMs ? slideFadeMs : 0, panX: x, panY: y));
    }
  }
  final f = StringBuffer(addLane(inputs, even, 'ss_even', workDir: workDir, totalMs: durMs, padW: 1188, padH: 2112));
  if (odd.isEmpty) {
    f.write(';[ss_even]format=yuv420p[bg]');
  } else {
    f.write(';${addLane(inputs, odd, 'ss_odd', workDir: workDir, totalMs: durMs, padW: 1188, padH: 2112)}');
    f.write(";[ss_even][ss_odd]overlay=eof_action=pass:enable='${laneEnable(odd)}',format=yuv420p[bg]");
  }
  return (filter: f.toString(), count: n);
}

String escapeFilterPath(String p) => _fx(p);
