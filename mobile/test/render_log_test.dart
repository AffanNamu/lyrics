import 'package:flutter_test/flutter_test.dart';
import 'package:lyrics_studio/render_log.dart';

void main() {
  test('the report names the last step the render reached', () {
    const diary = '2026-12-08T12:00:00  Lyric video: 40 lines, 38 line pictures\nPhone: iPhone18,4 iOS 26.1\n'
        '12:00:00  start (free memory 5200 MB)  · free 5200 MB\n12:00:01  background task  · free 5190 MB\n'
        '12:00:02  picture 3: shrink heic (6.1 MB)  · free 4100 MB\n';
    expect(RenderLog.lastStep(diary), 'picture 3: shrink heic (6.1 MB)  · free 4100 MB');
    expect(RenderLog.lastStep(''), '');
  });
}
