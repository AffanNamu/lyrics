// Drives the Android studio UI with a fake audio clock and fake platform services.
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyrics_studio/editor_model.dart';
import 'package:lyrics_studio/editor_screen.dart';
import 'package:lyrics_studio/export_ass.dart';
import 'package:lyrics_studio/compress.dart';
import 'package:lyrics_studio/library.dart';
import 'package:lyrics_studio/videos_screen.dart';
import 'package:lyrics_studio/main.dart';
import 'package:lyrics_studio/line_video.dart';
import 'package:lyrics_studio/nature.dart' show maxPhotos;
import 'package:lyrics_studio/playback.dart';
import 'package:lyrics_studio/project.dart';
import 'package:lyrics_studio/services.dart';
import 'package:lyrics_studio/vocal_detector.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeServices implements StudioServices {
  DetectionResult next = DetectionResult(vocalStartMs: 43000, confidence: 0.9, level: 'high', candidates: [Candidate(43000, 0.9, 'high'), Candidate(60000, 0.8, 'high')], analyzedMs: 180000);
  Project? rendered;
  String? renderedAss;
  bool renderFails = true;
  EditorProject? editorRendered;
  List<String> nextPicks = ['/fake/editor/clip1.mp4', '/fake/editor/photo1.jpg'];
  @override
  Future<String?> pickAndCopy(FileType type, String folder, String baseName, {bool fromFiles = false}) async => '/fake/$folder/$baseName.${type == FileType.image ? 'jpg' : type == FileType.video ? 'mp4' : 'mp3'}';
  @override
  Future<String?> pickTextFile() async => '[00:12.00]From file\n[00:14.50]Second';
  @override
  Future<String?> saveFile(String name, Uint8List bytes) async => '/fake/out/$name';
  @override
  Future<List<String>> pickManyAndCopy(FileType type, String folder, {int max = 20, bool fromFiles = false}) async => nextPicks.take(max).toList();
  @override
  Future<String?> saveVideo(String path, String name) async => '/fake/saved/$name';
  @override
  Future<void> share(String path, String title) async {}
  String? renderedQuality;
  @override
  Future<String> renderEditor(EditorProject p, {void Function(double)? onProgress, String quality = defaultRenderQuality}) async {
    renderedQuality = quality;
    onProgress?.call(0.5);
    editorRendered = p;
    return '/fake/exports/edit.mp4';
  }

  @override
  int probeMs = 10000;
  @override
  Future<({int durationMs, bool hasAudio})> probe(String path) async => (durationMs: probeMs, hasAudio: true);
  @override
  Future<String?> thumbnail(String path, int atMs) async => null;
  int compressCalls = 0;
  String? compressedLevel;
  bool compressNotSmaller = false;
  final deleted = <String>[];
  @override
  Future<String?> compressVideo(String input, CompressLevel level, {void Function(double)? onProgress}) async {
    compressCalls++;
    compressedLevel = level.id;
    onProgress?.call(0.5);
    return compressNotSmaller ? null : '/fake/exports/compressed_${level.id}.mp4';
  }

  @override
  int fileSize(String path) => path.contains('compressed') ? 9100000 : 48200000;
  @override
  Future<void> deleteFile(String path) async => deleted.add(path);
  @override
  Future<List<String>> copyAssets(List<String> assetPaths) async => [for (final a in assetPaths) '/fake/templates/${a.split('/').last}'];
  @override
  Future<DetectionResult> detect(Project p, {void Function(double)? onProgress, bool Function()? cancelled}) async {
    onProgress?.call(0.5);
    return next;
  }

  @override
  Future<String> render(Project p, {required int durationMs, required String bgHex, required String accentHex, void Function(String)? onStatus, void Function(double)? onProgress, String quality = defaultRenderQuality}) async {
    renderedQuality = quality;
    rendered = p;
    renderedAss = buildAss(p);
    onProgress?.call(0.4);
    if (renderFails) throw Exception('test stops before encoding');
    return '/fake/exports/lyric.mp4';
  }
}

Finder listScroll() => find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> reveal(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    try {
      await tester.scrollUntilVisible(f, -250, scrollable: listScroll(), maxScrolls: 30);
    } catch (_) {/* not above: look below */}
  }
  await tester.scrollUntilVisible(f, 250, scrollable: listScroll(), maxScrolls: 60);
  await tester.ensureVisible(f);
  await tester.pump(const Duration(milliseconds: 50));
}

Finder inPreview(String text) => find.descendant(of: find.byType(LyricPreview).first, matching: find.textContaining(text));

Future<(FakePlayback, FakeServices)> openStudio(WidgetTester tester, {String lyrics = 'First words\nSecond line\nThird line'}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  final fake = FakePlayback(), svc = FakeServices();
  await tester.pumpWidget(LyricsApp(playback: () => fake, services: svc));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.text('Lyrics'));
  await settle(tester);
  await tester.tap(find.text('Create a video project'));
  await settle(tester);
  await reveal(tester, find.byKey(const Key('importSong')));
  await tester.tap(find.byKey(const Key('importSong')));
  await settle(tester);
  await reveal(tester, find.byKey(const Key('editLyrics')));
  await tester.tap(find.byKey(const Key('editLyrics')));
  await settle(tester);
  await tester.enterText(find.byKey(const Key('lyricsText')), lyrics);
  await tester.tap(find.text('Save'));
  await settle(tester);
  return (fake, svc);
}

Future<void> seekTo(WidgetTester tester, FakePlayback fake, int ms) async {
  await fake.seek(Duration(milliseconds: ms));
  await tester.pump(const Duration(milliseconds: 50));
  if (find.byType(LyricPreview).evaluate().isEmpty) {
    await tester.scrollUntilVisible(find.byType(LyricPreview), -300, scrollable: listScroll(), maxScrolls: 40);
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppController.instance.tab = 0;
    AppController.instance.pendingEditorClip = null;
    AppController.instance.pendingLyricTemplate = null;
    Library.instance.reset();
    videoPreviewBuilder = (path) => Text('PLAYER $path');
    clipPreviewBuilder = (c, pos, playing, onPos, onEnd) => Text('CLIP ${c.kind}');
  });

  testWidgets('native studio opens', (tester) async {
    await tester.pumpWidget(LyricsApp(playback: FakePlayback.new, services: FakeServices()));
    await tester.pump(const Duration(milliseconds: 100));
    for (final t in ['Home', 'Lyrics', 'Editor', 'My Videos']) {
      expect(find.text(t), findsWidgets);
    }
    await tester.tap(find.text('Lyrics'));
    await settle(tester);
    expect(find.text('LYRICS'), findsOneWidget);
    expect(find.text('Projects'), findsOneWidget);
    expect(find.text('Studio'), findsOneWidget);
    expect(find.text('Themes'), findsOneWidget);
  });

  testWidgets('pasted lyrics stay hidden during the intro; manual vocal start + tap sync', (tester) async {
    final (fake, _) = await openStudio(tester);
    expect(find.text('Not set'), findsOneWidget);
    await seekTo(tester, fake, 5000);
    expect(inPreview('First words'), findsNothing, reason: 'nothing may show before timing exists');
    expect(inPreview('hidden until timed'), findsOneWidget);

    await reveal(tester, find.byKey(const Key('tapStart')));
    await tester.tap(find.byKey(const Key('tapStart')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('SINGER STARTS'), findsOneWidget);
    fake.advance(const Duration(milliseconds: 15200));
    await tester.tap(find.byKey(const Key('tapButton')));
    await tester.pump();
    expect(find.text('TAP'), findsOneWidget);
    fake.advance(const Duration(milliseconds: 3800));
    await tester.tap(find.byKey(const Key('tapButton')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('syncDone')));
    await settle(tester);

    expect(find.text('0:15.0'), findsWidgets, reason: 'tap at 15.2 s minus 0.15 s reaction adjustment');
    await seekTo(tester, fake, 14900);
    expect(inPreview('First words'), findsNothing, reason: 'still the intro at 15.0 s');
    expect(inPreview('Intro — lyrics start at 0:15.0'), findsOneWidget);
    await seekTo(tester, fake, 15400);
    expect(inPreview('First words'), findsOneWidget);
    await seekTo(tester, fake, 19300);
    expect(inPreview('Second line'), findsOneWidget);
    await seekTo(tester, fake, 23000);
    expect(inPreview('Third line'), findsOneWidget, reason: 'untimed last line follows at an estimated time');
    await seekTo(tester, fake, 10000);
    expect(inPreview('First words'), findsNothing, reason: 'seeking back into the intro hides lyrics again');

    await tester.tap(find.byTooltip('Undo'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Not set'), findsOneWidget, reason: 'undo restores the state before syncing');
    await tester.tap(find.byTooltip('Redo'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('0:15.0'), findsWidgets);

    await reveal(tester, find.byKey(const Key('shiftLater')));
    await tester.tap(find.byKey(const Key('shiftLater')));
    await settle(tester);
    await reveal(tester, find.text('0:15.1'));
    expect(find.text('0:15.1'), findsWidgets, reason: 'shift all +0.1 s moves the vocal start and lines');
  });

  testWidgets('automatic detection is proposed, accepted, then adjusted', (tester) async {
    final (fake, svc) = await openStudio(tester);
    await reveal(tester, find.byKey(const Key('detect')));
    await tester.tap(find.byKey(const Key('detect')));
    await settle(tester);
    expect(find.text('Detected singing at 0:43.0'), findsOneWidget);
    expect(find.text('HIGH CONFIDENCE'), findsOneWidget);
    expect(find.text('Not set'), findsOneWidget, reason: 'never applied without the user');
    await seekTo(tester, fake, 44000);
    expect(inPreview('First words'), findsNothing);

    await reveal(tester, find.text('Other guess (1:00.0)'));
    await tester.tap(find.text('Other guess (1:00.0)'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Detected singing at 1:00.0'), findsOneWidget);
    await reveal(tester, find.text('Other guess (0:43.0)'));
    await tester.tap(find.text('Other guess (0:43.0)'));
    await tester.pump(const Duration(milliseconds: 100));
    await reveal(tester, find.byKey(const Key('useDetected')));
    await tester.tap(find.byKey(const Key('useDetected')));
    await settle(tester);
    expect(find.byKey(const Key('vocalStart')), findsOneWidget);
    expect((tester.widget(find.byKey(const Key('vocalStart'))) as Text).data, '0:43.0');
    await reveal(tester, find.text('+0.1s'));
    await tester.tap(find.text('+0.1s'));
    await tester.pump(const Duration(milliseconds: 100));
    expect((tester.widget(find.byKey(const Key('vocalStart'))) as Text).data, '0:43.1');
    await seekTo(tester, fake, 43000);
    expect(inPreview('First words'), findsNothing);
    await seekTo(tester, fake, 43500);
    expect(inPreview('First words'), findsOneWidget);
    expect(svc.rendered, isNull);
  });

  testWidgets('low confidence asks the user to confirm', (tester) async {
    final (_, svc) = await openStudio(tester);
    svc.next = DetectionResult(vocalStartMs: 9000, confidence: 0.3, level: 'low', candidates: [Candidate(9000, 0.3, 'low')]);
    await reveal(tester, find.byKey(const Key('detect')));
    await tester.tap(find.byKey(const Key('detect')));
    await settle(tester);
    expect(find.text('LOW CONFIDENCE'), findsOneWidget);
    expect(find.text('Use anyway'), findsOneWidget);
    expect(find.textContaining('Not sure'), findsOneWidget);
  });

  testWidgets('export warns about untimed lines and passes the preview cues to the renderer', (tester) async {
    final (fake, svc) = await openStudio(tester);
    await reveal(tester, find.byKey(const Key('tapStart')));
    await tester.tap(find.byKey(const Key('tapStart')));
    await tester.pump(const Duration(milliseconds: 100));
    fake.advance(const Duration(seconds: 20));
    await tester.tap(find.byKey(const Key('tapButton')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('syncDone')));
    await settle(tester);
    // Remove the vocal start: lines 2-3 stay estimated from line 1, nothing is hidden.
    tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).clearSnackBars();
    await settle(tester);
    await reveal(tester, find.byKey(const Key('render')));
    await tester.tap(find.byKey(const Key('render')));
    await settle(tester);
    expect(svc.renderedAss, isNotNull);
    final starts = RegExp(r'Dialogue: 1,([0-9:.]+),[^,]+,Lyric').allMatches(svc.renderedAss!).map((m) => m.group(1)).toList();
    expect(starts, ['0:00:19.85', '0:00:23.35', '0:00:26.85']);
    expect(find.textContaining('Export failed'), findsOneWidget);
  });

  testWidgets('a picture on one lyric line shows only while that line is on screen and goes to the export', (tester) async {
    final (fake, svc) = await openStudio(tester);
    await reveal(tester, find.byKey(const Key('tapStart')));
    await tester.tap(find.byKey(const Key('tapStart')));
    await tester.pump(const Duration(milliseconds: 100));
    fake.advance(const Duration(seconds: 20));
    await tester.tap(find.byKey(const Key('tapButton')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('syncDone')));
    await settle(tester);
    tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).clearSnackBars();
    await settle(tester);
    Finder keyed(String prefix) => find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith(prefix));
    final second = find.descendant(of: find.ancestor(of: find.text('Second line'), matching: find.byType(ListTile)), matching: keyed('lineImage-'));
    await reveal(tester, second);
    expect(keyed('lineImage-'), findsWidgets, reason: 'every line offers an optional picture');
    await tester.tap(second); // "Second line" (23.35 s – 26.85 s)
    await settle(tester);
    await tester.tap(find.byKey(const Key('addLinePicture')));
    await settle(tester);
    await seekTo(tester, fake, 21000);
    expect(keyed('lineImageShown-'), findsNothing, reason: 'first line has no picture');
    await seekTo(tester, fake, 24000);
    expect(keyed('lineImageShown-'), findsOneWidget);
    expect(inPreview('Second line'), findsOneWidget, reason: 'the words stay on top of the picture');
    await seekTo(tester, fake, 28000);
    expect(keyed('lineImageShown-'), findsNothing, reason: 'third line has no picture');
    await reveal(tester, find.byKey(const Key('render')));
    await tester.tap(find.byKey(const Key('render')));
    await settle(tester);
    final lines = svc.rendered!.lines.where((l) => l.hasText).toList();
    expect(lines.map((l) => l.image), [null, startsWith('/fake/images/line_'), null]);
  });

  testWidgets('a short video on a lyric line: choose 5 seconds of a longer clip, plays in the preview, goes to the export', (tester) async {
    final shown = <String, int>{};
    lineVideoLayerBuilder = (w, t) {
      shown[w.lineId] = w.clipPositionAt(t);
      return SizedBox(key: ValueKey('lineVideoFake-${w.lineId}'));
    };
    clipPartPreviewBuilder = (path, start, len) => Text('part $start', key: const Key('clipPartFake'));
    final (fake, svc) = await openStudio(tester);
    await reveal(tester, find.byKey(const Key('tapStart')));
    await tester.tap(find.byKey(const Key('tapStart')));
    await tester.pump(const Duration(milliseconds: 100));
    fake.advance(const Duration(seconds: 20));
    await tester.tap(find.byKey(const Key('tapButton')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('syncDone')));
    await settle(tester);
    tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).clearSnackBars();
    await settle(tester);
    Finder keyed(String prefix) => find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith(prefix));
    Finder mediaOf(String text) => find.descendant(of: find.ancestor(of: find.text(text), matching: find.byType(ListTile)), matching: keyed('lineImage-'));

    // A 10-second video: the user is asked which 5 seconds to use.
    svc.probeMs = 10000;
    await reveal(tester, mediaOf('Second line'));
    await tester.tap(mediaOf('Second line'));
    await settle(tester);
    expect(find.textContaining('up to 5 seconds'), findsWidgets);
    await tester.tap(find.byKey(const Key('addLineVideo')));
    await settle(tester);
    expect(find.text('Choose 5 seconds'), findsOneWidget);
    expect(find.text('0.0 s – 5.0 s'), findsOneWidget);
    await tester.drag(find.byKey(const Key('clipSlider')), const Offset(2000, 0));
    await settle(tester);
    expect(find.text('5.0 s – 10.0 s'), findsOneWidget, reason: 'slid to the end of the clip');
    await tester.tap(find.byKey(const Key('useClipPart')));
    await settle(tester);

    // A 4-second video is used whole, without asking.
    svc.probeMs = 4000;
    await reveal(tester, mediaOf('Third line'));
    await tester.tap(mediaOf('Third line'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('addLineVideo')));
    await settle(tester);
    expect(find.text('Choose 5 seconds'), findsNothing);

    await seekTo(tester, fake, 21000);
    expect(keyed('lineVideoFake-'), findsNothing, reason: 'first line has no video');
    await seekTo(tester, fake, 24350);
    expect(keyed('lineVideoFake-'), findsOneWidget);
    expect(shown.values.last, 6000, reason: 'one second into the line = one second into the chosen part (5 s + 1 s)');
    expect(inPreview('Second line'), findsOneWidget, reason: 'the words stay on top of the video');

    await reveal(tester, find.byKey(const Key('render')));
    await tester.tap(find.byKey(const Key('render')));
    await settle(tester);
    final lines = svc.rendered!.lines.where((l) => l.hasText).toList();
    expect(lines.map((l) => l.video), [null, startsWith('/fake/videos/line_'), startsWith('/fake/videos/line_')]);
    expect(lines.map((l) => l.videoStartMs), [0, 5000, 0]);
    expect(lines.map((l) => l.videoMs), [0, 5000, 4000]);

    // Choosing a picture for a line replaces its video.
    await reveal(tester, mediaOf('Third line'));
    await tester.tap(mediaOf('Third line'));
    await settle(tester);
    expect(find.textContaining('plays behind this line'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sheetLineImage')));
    await settle(tester);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester);
    await reveal(tester, find.byKey(const Key('render')));
    await tester.tap(find.byKey(const Key('render')));
    await settle(tester);
    final after = svc.rendered!.lines.where((l) => l.hasText).toList();
    expect(after[2].video, isNull);
    expect(after[2].image, startsWith('/fake/images/line_'));
  });

  testWidgets('projects survive an app restart with their timing', (tester) async {
    final (fake, _) = await openStudio(tester);
    await reveal(tester, find.byKey(const Key('tapStart')));
    await tester.tap(find.byKey(const Key('tapStart')));
    await tester.pump(const Duration(milliseconds: 100));
    fake.advance(const Duration(milliseconds: 12345));
    await tester.tap(find.byKey(const Key('tapButton')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('syncDone')));
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(LyricsApp(playback: FakePlayback.new, services: FakeServices()));
    await settle(tester);
    await tester.tap(find.text('Lyrics'));
    await settle(tester);
    expect(find.textContaining('3 lines · 1 synced'), findsOneWidget);
    await tester.tap(find.text('Untitled project'));
    await settle(tester);
    expect((tester.widget(find.byKey(const Key('vocalStart'))) as Text).data, '0:12.1');
  });

  testWidgets('a finished render is kept in My Videos and survives a restart', (tester) async {
    final (fake, svc) = await openStudio(tester);
    svc.renderFails = false;
    await reveal(tester, find.byKey(const Key('tapStart')));
    await tester.tap(find.byKey(const Key('tapStart')));
    await tester.pump(const Duration(milliseconds: 100));
    fake.advance(const Duration(seconds: 5));
    await tester.tap(find.byKey(const Key('tapButton')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('syncDone')));
    await settle(tester);
    tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).clearSnackBars();
    await settle(tester);
    await reveal(tester, find.byKey(const Key('render')));
    await tester.tap(find.byKey(const Key('render')));
    await settle(tester);
    expect(Library.instance.videos.length, 1, reason: 'recorded the moment rendering finished');
    expect(find.text('Your video is ready'), findsOneWidget);
    expect(find.text('PLAYER /fake/exports/lyric.mp4'), findsOneWidget);
    expect(find.byKey(const Key('saveVideo')), findsOneWidget, reason: 'save to the phone right away');
    expect(find.byKey(const Key('openInEditor')), findsOneWidget, reason: 'or continue in the Video Editor');
    expect(find.text('Back to Studio'), findsOneWidget);
    await tester.tap(find.byKey(const Key('resultDone')));
    await settle(tester);
    expect(find.text('Your video is ready'), findsNothing);
    expect(find.byKey(const Key('render')), findsOneWidget, reason: 'back in the Studio with the same project');
    await tester.tap(find.text('My Videos').last);
    await settle(tester);
    expect(find.byKey(Key('video-${Library.instance.videos.single.id}')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    Library.instance.reset();
    await tester.pumpWidget(LyricsApp(playback: FakePlayback.new, services: FakeServices()));
    await settle(tester);
    expect(Library.instance.videos.single.path, '/fake/exports/lyric.mp4', reason: 'still there after restarting the app');
    // Later: reopen the project from My Videos to change it.
    await tester.tap(find.text('My Videos').last);
    await settle(tester);
    await tester.tap(find.byKey(Key('video-${Library.instance.videos.single.id}')));
    await settle(tester);
    expect(find.text('Open in Studio'), findsOneWidget);
    await tester.tap(find.byKey(const Key('openProject')));
    await settle(tester);
    await reveal(tester, find.byKey(const Key('render')));
    expect(find.byKey(const Key('render')), findsOneWidget, reason: 'the lyric project is open in the Studio again');
  });

  testWidgets('compressor: shrink a My Videos entry, delete the big original; compress any phone video from Home', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final svc = FakeServices();
    await Library.instance.add(ExportRecord(id: 'v1', path: '/fake/exports/lyric.mp4', title: 'My song', kind: 'lyrics', projectId: 'p1', createdAt: DateTime(2026), durationMs: 60000));
    await tester.pumpWidget(LyricsApp(playback: FakePlayback.new, services: svc));
    await settle(tester);
    await tester.tap(find.text('My Videos').last);
    await settle(tester);
    await tester.tap(find.byKey(const Key('video-v1')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('compressVideo')));
    await settle(tester);
    expect(find.textContaining('48.2 MB'), findsWidgets, reason: 'shows the size before compressing');
    expect(find.textContaining('recommended'), findsOneWidget);
    await tester.tap(find.byKey(const Key('level-small')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('startCompress')));
    await settle(tester);
    expect(svc.compressedLevel, 'small');
    expect(find.text('48.2 MB  →  9.1 MB'), findsOneWidget);
    expect(find.textContaining('81% smaller'), findsOneWidget);
    expect(Library.instance.videos.first.title, 'My song (compressed)');
    expect(Library.instance.videos.first.projectId, 'p1', reason: 'still opens its project in the Studio');
    await tester.tap(find.byKey(const Key('deleteOriginal')));
    await settle(tester);
    expect(Library.instance.videos.map((v) => v.id), isNot(contains('v1')));
    await tester.tap(find.byKey(const Key('compressClose')));
    await settle(tester);

    // Any video from the phone.
    await tester.pageBack(); // leave the video page
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Home').last);
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('homeCompress')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('homeCompress')));
    await settle(tester);
    svc.compressNotSmaller = true;
    await tester.tap(find.byKey(const Key('startCompress')));
    await settle(tester);
    expect(find.byKey(const Key('alreadySmall')), findsOneWidget, reason: 'never makes a video bigger');
    final count = Library.instance.videos.length;
    await tester.tap(find.byKey(const Key('compressClose')));
    await settle(tester);
    expect(Library.instance.videos.length, count);
    expect(svc.deleted, ['/fake/compress/source.mp4'], reason: 'the imported copy is removed when the sheet closes');
  });

  testWidgets('home template starts a lyric project with the nature look; photos go into the slideshow', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final svc = FakeServices()..nextPicks = ['/fake/images/a.jpg', '/fake/images/b.jpg', '/fake/images/c.jpg', '/fake/images/d.jpg'];
    await tester.pumpWidget(LyricsApp(playback: FakePlayback.new, services: svc));
    await settle(tester);
    await tester.tap(find.byKey(const Key('tpl-leaves')));
    await settle(tester);
    expect(find.text('Choose your atmosphere'), findsOneWidget, reason: 'opened the Themes tab of the new project');
    await reveal(tester, find.byKey(const Key('addPhotos')));
    await tester.tap(find.byKey(const Key('addPhotos')));
    await settle(tester);
    await reveal(tester, find.textContaining('Photo slideshow'));
    expect(find.textContaining('Photo slideshow (4/$maxPhotos)'), findsOneWidget);
  });

  testWidgets('video editor: create, split, duplicate, delete, export to My Videos', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final svc = FakeServices();
    await tester.pumpWidget(LyricsApp(playback: FakePlayback.new, services: svc));
    await settle(tester);
    await tester.tap(find.byKey(const Key('homeEditor')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('newEditorProject')));
    await settle(tester);
    expect(find.text('CLIP video'), findsOneWidget);
    final slider = tester.getRect(find.byType(Slider).first);
    await tester.tapAt(slider.center);
    await settle(tester);
    await tester.tap(find.byKey(const Key('splitClip')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('duplicateClip')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('deleteClip')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('exportEdit')));
    await settle(tester);
    expect(find.byKey(const Key('qualityPicker')), findsOneWidget, reason: 'quality is chosen before exporting');
    await tester.tap(find.byKey(const Key('quality-best')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('startExport')));
    await settle(tester);
    expect(svc.renderedQuality, 'best');
    final p = svc.editorRendered!;
    expect(p.clips.length, 3, reason: 'video split in two + photo (duplicate then delete)');
    expect(p.durationMs, 14000);
    expect(Library.instance.videos.single.kind, 'editor');
    expect(find.text('Your video is ready'), findsOneWidget);
    expect(find.text('Back to Editor'), findsOneWidget);
    await tester.tap(find.byKey(const Key('resultDone')));
    await settle(tester);
    expect(find.byKey(const Key('exportEdit')), findsOneWidget, reason: 'back in the editor, same project');
    Navigator.of(tester.element(find.byKey(const Key('exportEdit')))).pop(); // leave the editor
    await settle(tester);
    await tester.pump(const Duration(seconds: 1)); // page transition
    expect(find.byKey(const Key('exportEdit')), findsNothing);
    await tester.tap(find.text('My Videos').last);
    await settle(tester);
    await tester.tap(find.byKey(Key('video-${Library.instance.videos.single.id}')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('openProject')));
    await settle(tester);
    expect(find.byKey(const Key('exportEdit')), findsOneWidget, reason: 'My Videos reopens the editor project');
  });

  testWidgets('a lyric video can be continued in the video editor', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LyricsApp(playback: FakePlayback.new, services: FakeServices()));
    await settle(tester);
    AppController.instance.openInEditor('/fake/exports/lyric.mp4', 'My song');
    await settle(tester);
    expect(find.text('My song'), findsWidgets);
    expect(find.text('CLIP video'), findsOneWidget);
  });

  testWidgets('Madinah template comes with its two photos in the slideshow', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LyricsApp(playback: FakePlayback.new, services: FakeServices()));
    await settle(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('tpl-madinah')), 200, scrollable: find.byType(Scrollable).at(1));
    await tester.tap(find.byKey(const Key('tpl-madinah')));
    await settle(tester);
    await reveal(tester, find.textContaining('Photo slideshow'));
    expect(find.textContaining('Photo slideshow (2/$maxPhotos)'), findsOneWidget);
  });

  testWidgets('a video with only a song and photos (no lyrics) exports without problems', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final svc = FakeServices()
      ..renderFails = false
      ..nextPicks = [for (var i = 0; i < 12; i++) '/fake/images/p$i.jpg'];
    await tester.pumpWidget(LyricsApp(playback: FakePlayback.new, services: svc));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Lyrics'));
    await settle(tester);
    await tester.tap(find.text('Create a video project'));
    await settle(tester);
    await reveal(tester, find.byKey(const Key('importSong')));
    await tester.tap(find.byKey(const Key('importSong')));
    await settle(tester);
    await tester.tap(find.text('Themes'));
    await settle(tester);
    await reveal(tester, find.byKey(const Key('addPhotos')));
    await tester.tap(find.byKey(const Key('addPhotos')));
    await settle(tester);
    await reveal(tester, find.textContaining('Photo slideshow'));
    expect(find.textContaining('Photo slideshow (12/$maxPhotos)'), findsOneWidget, reason: 'more than 6 photos allowed');
    await tester.tap(find.text('Studio'));
    await settle(tester);
    await reveal(tester, find.byKey(const Key('qualityPicker')));
    expect(find.text('Recommended · sharp on any screen'), findsOneWidget);
    await reveal(tester, find.byKey(const Key('noLyricsHint')));
    expect(find.textContaining('your 12 photos with the song'), findsOneWidget);
    await reveal(tester, find.byKey(const Key('render')));
    await tester.tap(find.byKey(const Key('render')));
    await settle(tester);
    expect(svc.rendered, isNotNull, reason: 'no lyrics is not an error');
    expect(svc.renderedQuality, 'high', reason: 'High is the default quality');
    expect(svc.rendered!.photos.length, 12);
    expect(svc.renderedAss, isNot(contains('Dialogue:')), reason: 'nothing written on screen');
    expect(Library.instance.videos.length, 1);
    expect(find.text('Your video is ready'), findsOneWidget);
  });

  testWidgets('lyrics written but not timed: asks before exporting without them', (tester) async {
    final (_, svc) = await openStudio(tester);
    svc.renderFails = false;
    await reveal(tester, find.byKey(const Key('qualityPicker')));
    await tester.tap(find.byKey(const Key('quality-standard')));
    await settle(tester);
    expect(find.text('Smaller file · WhatsApp, status'), findsOneWidget);
    await reveal(tester, find.byKey(const Key('render')));
    await tester.tap(find.byKey(const Key('render')));
    await settle(tester);
    expect(find.text('Your lyrics are not timed'), findsOneWidget);
    await tester.tap(find.byKey(const Key('noLyricsBack')));
    await settle(tester);
    expect(svc.rendered, isNull, reason: 'went back to sync');
    await tester.tap(find.byKey(const Key('render')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('noLyricsExport')));
    await settle(tester);
    expect(svc.rendered, isNotNull);
    expect(svc.renderedQuality, 'standard', reason: 'the chosen quality is used');
    expect((await SharedPreferences.getInstance()).getString('renderQuality'), 'standard', reason: 'and remembered');
    expect(Library.instance.videos.length, 1);
  });
}
