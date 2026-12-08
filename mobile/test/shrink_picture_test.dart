import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:lyrics_studio/services.dart';

void main() {
  testWidgets('big photos are shrunk by the phone to just cover the video size, never stretched', (tester) async {
    await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('shrink');
      Future<(int, int)> sizeOf(String path) async {
        final c = await ui.instantiateImageCodec(File(path).readAsBytesSync());
        final f = await c.getNextFrame();
        return (f.image.width, f.image.height);
      }

      // A big landscape photo (6000x4000) for a 1134x2016 portrait frame: height must reach 2016.
      final rec = ui.PictureRecorder();
      ui.Canvas(rec).drawRect(const ui.Rect.fromLTWH(0, 0, 6000, 4000), ui.Paint()..color = const ui.Color(0xff3366aa));
      final big = await rec.endRecording().toImage(6000, 4000);
      final png = (await big.toByteData(format: ui.ImageByteFormat.png))!;
      File('${dir.path}/big.png').writeAsBytesSync(png.buffer.asUint8List());
      final out = await shrinkPicture('${dir.path}/big.png', 1134, 2016, '${dir.path}/a.png');
      expect(out, isNotNull);
      final (w, h) = await sizeOf(out!);
      expect(h, greaterThanOrEqualTo(2016));
      expect(w, greaterThanOrEqualTo(1134));
      expect(w / h, closeTo(6000 / 4000, 0.01), reason: 'same shape as the photo');
      expect(w * h, lessThan(8000000), reason: 'much smaller than the 24 MP original');
      expect(await shrinkPicture('${dir.path}/missing.jpg', 100, 100, '${dir.path}/b.png'), isNull);
      File('${dir.path}/bad.heic').writeAsStringSync('not a picture');
      expect(await shrinkPicture('${dir.path}/bad.heic', 100, 100, '${dir.path}/c.png'), isNull);
    });
  });
}
