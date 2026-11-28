// "Dear Letter" scene: a lined sheet of paper on a wooden table, rose petals and dust (mirrors js/backgrounds.js).
// Used for the live preview (animated), the export background (still image) and the paper geometry for the text.
import 'dart:math' as math;
import 'dart:ui';

double _rnd(num n) {
  final x = math.sin(n * 127.1 + 311.7) * 43758.5453;
  return x - x.floorToDouble();
}

/// Paper sheet geometry, shared by the scene, the handwritten heading and the lyrics.
Rect paperRect(Size s) {
  final w = math.min(s.width * 0.78, s.height * 0.56 * 0.78), h = w / 0.78;
  final cy = math.max(s.height * 0.40, h / 2 + s.height * 0.04);
  return Rect.fromCenter(center: Offset(s.width / 2, cy), width: w, height: h);
}

const woodColor = Color(0xFF3B2416), paperColor = Color(0xFFE7DFCB), petalColor = Color(0xFFB51D32), inkColor = 0xFF29211C;

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

void paintLetterScene(Canvas c, Size s, {double t = 0, bool petals = true}) {
  final w = s.width, h = s.height, k = math.min(w, h) / 1080;
  c.drawRect(Offset.zero & s, Paint()..color = _mix(woodColor, const Color(0xFF000000), 0.25));
  final plank = math.max(24.0, h / 10);
  var i = 0;
  for (double y = 0; y < h; y += plank, i++) {
    final tone = _mix(woodColor, i.isOdd ? const Color(0xFF1A0E08) : const Color(0xFF5A3A26), 0.18 + 0.12 * _rnd(i));
    final r = Rect.fromLTWH(0, y, w, plank);
    c.drawRect(r, Paint()..shader = Gradient.linear(r.topLeft, r.bottomLeft, [_mix(tone, const Color(0xFFFFFFFF), 0.04), _mix(tone, const Color(0xFF000000), 0.18)]));
    c.drawLine(Offset(0, y), Offset(w, y), Paint()..color = const Color(0x73000000)..strokeWidth = 3 * k);
    for (var g = 0; g < 18; g++) {
      final yy = y + plank * _rnd(i * 31 + g), a = 0.04 + 0.06 * _rnd(i * 7 + g);
      final path = Path()..moveTo(0, yy);
      for (double x = 0; x <= w; x += w / 12) {
        path.lineTo(x, yy + math.sin(x / w * 6 + g + i) * plank * 0.05);
      }
      c.drawPath(path, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (0.8 + 2 * _rnd(g * 3 + i)) * k
        ..color = _rnd(g + i) > 0.5 ? Color.fromRGBO(0, 0, 0, a) : Color.fromRGBO(255, 220, 180, a * 0.6));
    }
  }
  c.drawRect(Offset.zero & s, Paint()..shader = Gradient.radial(Offset(w / 2, h * 0.42), math.sqrt(w * w + h * h) * 0.6, [const Color(0x1AFFBE78), const Color(0x8C000000)], [0.3, 1]));
  final p = paperRect(s);
  c.save();
  c.translate(p.center.dx, p.center.dy);
  c.rotate(-0.006);
  c.translate(-p.center.dx, -p.center.dy);
  c.drawRect(p.shift(Offset(0, 16 * k)), Paint()
    ..color = const Color(0x8C000000)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, 20 * k));
  c.drawRect(p, Paint()..shader = Gradient.linear(p.topLeft, p.bottomRight, [_mix(paperColor, const Color(0xFFFFFFFF), 0.25), paperColor, _mix(paperColor, const Color(0xFF8A7D62), 0.25)], [0, 0.55, 1]));
  c.drawRect(p, Paint()..shader = Gradient.radial(p.center, p.height * 0.75, [const Color(0x00FFFFFF), const Color(0x596E5A37)], [0.27, 1]));
  final gap = p.height / 13, rule = Paint()..color = const Color(0x38788296)..strokeWidth = 2 * k;
  for (var y = p.top + gap * 2; y < p.bottom - gap * 0.5; y += gap) {
    c.drawLine(Offset(p.left + p.width * 0.03, y), Offset(p.right - p.width * 0.03, y), rule);
  }
  c.drawLine(Offset(p.left + p.width * 0.11, p.top), Offset(p.left + p.width * 0.11, p.bottom), Paint()..color = const Color(0x47BE5050)..strokeWidth = 2 * k);
  c.restore();
  if (!petals) return;
  for (var d = 0; d < 70; d++) {
    final sp = 0.004 + 0.01 * _rnd(d + 0.1), y = h * (1.05 - ((_rnd(d) + t * sp) % 1) * 1.1), x = w * _rnd(d + 0.7) + math.sin(t * 0.3 + d) * 12 * k;
    final a = (0.25 + 0.5 * _rnd(d + 0.3)) * (0.5 + 0.5 * math.sin(t * 1.7 + d * 2));
    c.drawCircle(Offset(x, y), (1 + 2.2 * _rnd(d + 0.9)) * k, Paint()..color = Color.fromRGBO(255, 248, 230, a.clamp(0, 1).toDouble()));
  }
  for (var n = 0; n < 9; n++) {
    final dur = 16 + 8 * _rnd(n + 0.4), ph = ((t + dur * _rnd(n)) % dur) / dur, y = -h * 0.08 + ph * h * 1.16;
    final x = w * (0.04 + 0.92 * _rnd(n + 0.8)) + math.sin(t * 0.6 + n * 1.7) * 40 * k;
    final r = (30 + 18 * _rnd(n + 0.6)) * k;
    c.save();
    c.translate(x, y);
    c.rotate(t * (0.4 + 0.5 * _rnd(n)) + n);
    c.drawPath(petalPath(r), Paint()..shader = Gradient.radial(Offset(-r * 0.3, -r * 0.2), r * 1.2, [_mix(petalColor, const Color(0xFFFF9AA8), 0.35), petalColor, _mix(petalColor, const Color(0xFF2A0006), 0.5)], [0, 0.7, 1]));
    c.restore();
  }
}

Path petalPath(double r) => Path()
  ..moveTo(0, -r)
  ..cubicTo(r * 0.95, -r * 0.7, r * 0.8, r * 0.75, 0, r * 0.9)
  ..cubicTo(-r * 0.8, r * 0.75, -r * 0.95, -r * 0.7, 0, -r);

/// Renders the still part of the scene (no petals/dust; those are animated in the subtitle track) as PNG bytes.
Future<List<int>> letterBackgroundPng(int width, int height) async {
  final rec = PictureRecorder();
  paintLetterScene(Canvas(rec), Size(width.toDouble(), height.toDouble()), petals: false);
  final img = await rec.endRecording().toImage(width, height);
  final data = await img.toByteData(format: ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
