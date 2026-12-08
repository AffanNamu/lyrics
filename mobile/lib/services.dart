// Platform work (files, decoding, rendering, sharing) behind one interface so the UI can be tested with fakes.
import 'dart:async';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:background_render/background_render.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'compress.dart';
import 'editor_model.dart';
import 'export_ass.dart';
import 'letter_scene.dart';
import 'nature.dart';
import 'line_images.dart' show lineImageDim, lineImageWindows;
import 'project.dart';
import 'render_log.dart';
import 'sync.dart' show maxLineVideoMs;
import 'stills.dart';
import 'vocal_detector.dart';

abstract class StudioServices {
  /// [fromFiles]: browse the Files app (by file extension) instead of the system Photos / Music library.
  Future<String?> pickAndCopy(FileType type, String folder, String baseName, {bool fromFiles = false});
  Future<List<String>> pickManyAndCopy(FileType type, String folder, {int max = 20, bool fromFiles = false});
  Future<String?> pickTextFile();
  Future<String?> saveFile(String name, Uint8List bytes);
  Future<String?> saveVideo(String path, String name);
  Future<void> share(String path, String title);
  Future<DetectionResult> detect(Project p, {void Function(double)? onProgress, bool Function()? cancelled});
  Future<String> render(Project p, {required int durationMs, required String bgHex, required String accentHex, void Function(String)? onStatus, void Function(double)? onProgress, String quality = defaultRenderQuality});
  Future<String> renderEditor(EditorProject p, {void Function(double)? onProgress, String quality = defaultRenderQuality});
  Future<({int durationMs, bool hasAudio})> probe(String path);

  /// Re-encodes [input] smaller (see compress.dart) and returns the new file, or null if it would not be smaller.
  Future<String?> compressVideo(String input, CompressLevel level, {void Function(double)? onProgress});

  /// File size in bytes (0 when unknown).
  int fileSize(String path);
  Future<void> deleteFile(String path);
  Future<String?> thumbnail(String path, int atMs);

  /// Copies bundled template photos into app storage (once) and returns their file paths.
  Future<List<String>> copyAssets(List<String> assetPaths);
}

class DeviceServices implements StudioServices {
  Future<Directory> _dir(String name) async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/$name');
    await d.create(recursive: true);
    return d;
  }

  Future<String> _copyIn(String path, String folder, String baseName, String? ext) async {
    final out = '${(await _dir(folder)).path}/${baseName}_${DateTime.now().microsecondsSinceEpoch}.${ext ?? 'bin'}';
    await File(path).copy(out);
    return out;
  }

  static const _audioExt = ['mp3', 'm4a', 'aac', 'wav', 'aif', 'aiff', 'caf', 'flac', 'ogg', 'opus'];
  static const _imageExt = ['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'heif'];
  static const _videoExt = ['mp4', 'mov', 'm4v', '3gp', 'mkv', 'webm', 'avi'];

  Future<FilePickerResult?> _pick(FileType type, {required bool many, required bool fromFiles}) {
    // iOS: FileType.audio only shows the iTunes/Music library and FileType.image only Photos,
    // so Files-app browsing picks by extension instead.
    if (!fromFiles) return FilePicker.platform.pickFiles(type: type, allowMultiple: many);
    final ext = switch (type) {
      FileType.audio => _audioExt,
      FileType.image => _imageExt,
      FileType.video => _videoExt,
      _ => [..._imageExt, ..._videoExt],
    };
    return FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ext, allowMultiple: many);
  }

  @override
  Future<String?> pickAndCopy(FileType type, String folder, String baseName, {bool fromFiles = false}) async {
    final f = await _pick(type, many: false, fromFiles: fromFiles);
    final path = f?.files.single.path;
    if (path == null) return null;
    return _copyIn(path, folder, baseName, f!.files.single.extension);
  }

  @override
  Future<List<String>> pickManyAndCopy(FileType type, String folder, {int max = 20, bool fromFiles = false}) async {
    final f = await _pick(type, many: true, fromFiles: fromFiles);
    final out = <String>[];
    for (final file in (f?.files ?? const <PlatformFile>[]).take(max)) {
      if (file.path != null) out.add(await _copyIn(file.path!, folder, 'm', file.extension));
    }
    return out;
  }

  @override
  Future<String?> pickTextFile() async {
    final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['lrc', 'srt', 'txt']);
    final path = f?.files.single.path;
    return path == null ? null : File(path).readAsString();
  }

  @override
  Future<String?> saveFile(String name, Uint8List bytes) => FilePicker.platform.saveFile(fileName: name, bytes: bytes);

  @override
  Future<String?> saveVideo(String path, String name) async => FilePicker.platform.saveFile(fileName: name, bytes: await File(path).readAsBytes());

  @override
  Future<void> share(String path, String title) async {
    await SharePlus.instance.share(ShareParams(files: [XFile(path, mimeType: 'video/mp4')], title: title));
  }

  @override
  Future<DetectionResult> detect(Project p, {void Function(double)? onProgress, bool Function()? cancelled}) async {
    final audio = p.audioPath;
    if (audio == null || !File(audio).existsSync()) throw Exception('Import a song first.');
    final tmp = '${(await _dir('render')).path}/analysis.f32';
    // Decode on the device: mono, 16 kHz, 32-bit float — the model's input format.
    final s = await FFmpegKit.executeWithArguments(['-y', '-i', audio, '-vn', '-ac', '1', '-ar', '16000', '-f', 'f32le', tmp]);
    if (!ReturnCode.isSuccess(await s.getReturnCode())) throw Exception('This audio file could not be decoded.');
    final bytes = await File(tmp).readAsBytes();
    final mono = Float32List.view(bytes.buffer, bytes.offsetInBytes, bytes.lengthInBytes ~/ 4);
    final model = (await rootBundle.load('assets/models/vocal-yamnet-int8.bin')).buffer.asUint8List();
    final workers = (Platform.numberOfProcessors - 1).clamp(1, 4);
    try {
      return await analyzeVocalStart(model, mono, workers: workers, onProgress: onProgress, cancelled: cancelled);
    } finally {
      File(tmp).delete().ignore();
    }
  }

  static const _fontFiles = [
    'poppins-latin-800-normal.ttf', 'inter-latin-600-normal.ttf', 'anton-latin-400-normal.ttf', 'bebas-neue-latin-400-normal.ttf', //
    'space-grotesk-latin-700-normal.ttf', 'playfair-display-latin-700-normal.ttf', 'pacifico-latin-400-normal.ttf', 'caveat-latin-700-normal.ttf',
  ];

  /// Runs FFmpeg asynchronously, reporting progress (0..1) from its statistics, with the screen kept awake.
  /// It keeps running if the user leaves the app (background_render plugin: iOS Live Activity, Android notification).
  Future<void> _run(List<String> args, int durationMs, void Function(double)? onProgress, {String title = 'Rendering your video', bool background = true}) async {
    final done = Completer<void>();
    await WakelockPlus.enable().catchError((_) {});
    if (background) await BackgroundRender.start(title);
    var shown = -1, ok = false;
    try {
      await FFmpegKit.executeWithArgumentsAsync(args, (session) async {
        final rc = await session.getReturnCode();
        if (ReturnCode.isSuccess(rc)) {
          done.complete();
        } else {
          final log = await session.getOutput() ?? '';
          done.completeError(Exception('Video encoding failed. ${log.length > 600 ? log.substring(log.length - 600) : log}'));
        }
      }, null, (stats) {
        if (durationMs <= 0) return;
        final f = (stats.getTime() / durationMs).clamp(0.0, 1.0);
        onProgress?.call(f);
        final pct = (f * 100).floor();
        if (pct != shown) {
          if (pct ~/ 10 != shown ~/ 10) RenderLog.step('encoding $pct%');
          shown = pct; // the system progress only needs whole percents
          BackgroundRender.update(f, subtitle: '$pct% — you can leave the app');
        }
      });
      await done.future;
      ok = true;
    } finally {
      if (background) await BackgroundRender.stop(success: ok);
      await WakelockPlus.disable().catchError((_) {});
    }
  }

  Future<String> _png(String path, void Function(ui.Canvas, ui.Size) paint) async {
    final rec = ui.PictureRecorder();
    paint(ui.Canvas(rec), const ui.Size(1188, 2112));
    final img = await rec.endRecording().toImage(1188, 2112);
    await File(path).writeAsBytes((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    return path;
  }

  /// Shrinks every slideshow photo and line picture once to video size (see stills.dart), so the render keeps only
  /// small pictures in memory. A picture that cannot be read is left out.
  Future<void> _preparePictures(Project p, String work) async {
    final dir = Directory('$work/pics');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    Future<bool> ff(List<String> args) async => ReturnCode.isSuccess(await (await FFmpegKit.executeWithArguments(args)).getReturnCode());
    final done = <String, String?>{};
    var n = 0;
    Future<String?> prep(String src, int w, int h, double dim) async {
      final key = '$src|$w|$dim';
      if (done.containsKey(key)) return done[key];
      if (!File(src).existsSync()) return done[key] = null;
      final k = n++, out = '${dir.path}/p$k.jpg';
      await RenderLog.step('picture ${k + 1}: shrink ${src.split('.').last} (${(File(src).lengthSync() / 1e6).toStringAsFixed(1)} MB)');
      // The phone shrinks the photo first (see _shrinkPicture); FFmpeg then only sees a small standard picture.
      final small = await shrinkPicture(src, w, h, '${dir.path}/s$k.png');
      if (small == null && _isHeif(src)) return done[key] = null; // never hand a raw HEIC to FFmpeg
      await RenderLog.step('picture ${k + 1}: ${small == null ? 'FFmpeg (phone could not read it)' : 'FFmpeg'}');
      final ok = await ff(prepareStillArgs(small ?? src, out, w, h, dim: dim));
      if (small != null) _deleteQuietly(small);
      return done[key] = ok ? out : null;
    }

    if (p.photos.isNotEmpty) {
      await ff(gapPictureArgs(gapPicture(work, 1188, 2112), 1188, 2112));
      final photos = <String>[];
      for (final f in p.photos) {
        final o = await prep(f, 1188, 2112, 0);
        if (o != null) photos.add(o);
      }
      p.photos = photos;
    }
    if (p.backgroundImage != null) p.backgroundImage = await prep(p.backgroundImage!, 1188, 2112, 0);
    if (p.lines.any((l) => l.image != null)) {
      await ff(gapPictureArgs(gapPicture(work, 1134, 2016), 1134, 2016));
      for (final l in p.lines) {
        if (l.image != null) l.image = await prep(l.image!, 1134, 2016, lineImageDim);
      }
    }
  }

  static bool _isHeif(String path) => RegExp(r'\.(heic|heif|hif|avif)$', caseSensitive: false).hasMatch(path);

  static void _deleteQuietly(String path) {
    try {
      File(path).deleteSync();
    } catch (_) {}
  }

  /// Is this video HDR (recent iPhones record HLG/Dolby Vision)? Those need converting to normal colours.
  Future<bool> _isHdr(String path) async {
    try {
      final info = (await FFprobeKit.getMediaInformation(path)).getMediaInformation();
      final v = (info?.getStreams() ?? const []).where((s) => s.getType() == 'video');
      return v.isNotEmpty && isHdrTransfer(v.first.getStringProperty('color_transfer'));
    } catch (_) {
      return false;
    }
  }

  /// Prepares every line video once (see stills.dart): its chosen part, cover-cropped to 1080x1920, dimmed,
  /// HDR converted, 30 fps, without sound, looped to exactly the time its line is on screen. A clip that cannot be
  /// read is left out (that line keeps the normal background).
  Future<void> _prepareVideos(Project p, String work, int durationMs, void Function(String)? onStatus) async {
    final dir = Directory('$work/vids');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    Future<bool> ff(List<String> args) async => ReturnCode.isSuccess(await (await FFmpegKit.executeWithArguments(args)).getReturnCode());
    final windows = lineImageWindows(p, durationMs: durationMs, videos: true);
    final byId = {for (final l in p.lines) l.id: l};
    final ok = <String>{};
    for (var k = 0; k < windows.length; k++) {
      final w = windows[k], l = byId[w.lineId]!;
      onStatus?.call('Preparing videos… ${k + 1}/${windows.length}');
      await BackgroundRender.update(0, subtitle: 'Preparing videos ${k + 1}/${windows.length}');
      if (!File(w.path).existsSync()) continue;
      await RenderLog.step('video ${k + 1}/${windows.length}: read ${w.path.split('.').last} (${(File(w.path).lengthSync() / 1e6).toStringAsFixed(1)} MB)');
      final clip = '${dir.path}/c$k.mp4', out = '${dir.path}/v$k.mp4';
      final len = math.min(math.min(w.clipMs, maxLineVideoMs), w.lengthMs);
      final hdr = await _isHdr(w.path);
      await RenderLog.step('video ${k + 1}: cut${hdr ? ' + HDR' : ''}');
      var good = await ff(prepareClipArgs(w.path, clip, startMs: w.clipStartMs, lenMs: len, hdr: hdr, dim: lineImageDim));
      // If the HDR conversion is not possible on this phone, colours are a little flat but the clip still shows.
      if (!good && hdr) good = await ff(prepareClipArgs(w.path, clip, startMs: w.clipStartMs, lenMs: len, dim: lineImageDim));
      if (!good || !File(clip).existsSync()) continue;
      if (w.lengthMs > len) {
        await RenderLog.step('video ${k + 1}: loop');
        if (!await ff(loopClipArgs(clip, out, w.lengthMs))) continue;
        File(clip).deleteSync();
      } else {
        File(clip).renameSync(out);
      }
      l.setVideo(out, startMs: 0, lengthMs: w.lengthMs);
      ok.add(l.id);
    }
    for (final l in p.lines) {
      if (l.hasVideo && !ok.contains(l.id)) l.clearVideo();
    }
    if (ok.isNotEmpty) await ff(gapVideoArgs(gapVideo(work), durationMs + 2000));
  }

  @override
  Future<String> render(Project p, {required int durationMs, required String bgHex, required String accentHex, void Function(String)? onStatus, void Function(double)? onProgress, String quality = defaultRenderQuality}) async {
    final pics = p.lines.where((l) => l.image != null).length, vids = p.lines.where((l) => l.hasVideo).length;
    await RenderLog.begin('Lyric video: ${p.lines.length} lines, $pics line pictures, $vids line videos, ${p.photos.length} photos, '
        '${(durationMs / 1000).round()} s, quality $quality');
    await RenderLog.step('background task');
    // Started here (while the app is on screen, as iOS requires) so leaving during "Preparing pictures…" is fine too.
    await BackgroundRender.start('Rendering ${p.title.isEmpty ? 'your lyric video' : p.title}', subtitle: 'Preparing…');
    var ok = false;
    try {
      final out = await _render(p, durationMs: durationMs, bgHex: bgHex, accentHex: accentHex, onStatus: onStatus, onProgress: onProgress, quality: quality);
      ok = true;
      await RenderLog.end('done');
      return out;
    } catch (e) {
      await RenderLog.end('failed: $e');
      rethrow;
    } finally {
      await BackgroundRender.stop(success: ok);
    }
  }

  Future<String> _render(Project p, {required int durationMs, required String bgHex, required String accentHex, void Function(String)? onStatus, void Function(double)? onProgress, required String quality}) async {
    // A picture that is really gone (deleted outside the app) is left out instead of failing the whole render.
    p = Project.fromJson(p.toJson());
    p.photos.removeWhere((f) => !File(f).existsSync());
    if (p.backgroundImage != null && !File(p.backgroundImage!).existsSync()) p.backgroundImage = null;
    final work = await _dir('render'), exports = await _dir('exports'), fontsDir = await _dir('render/fonts');
    if (p.photos.isNotEmpty || p.lines.any((l) => l.image != null) || p.backgroundImage != null) {
      onStatus?.call('Preparing pictures…');
      await _preparePictures(p, work.path);
    }
    if (p.lines.any((l) => l.hasVideo)) await _prepareVideos(p, work.path, durationMs, onStatus);
    // Bundled fonts are copied out of the APK so libass can load them — no system fonts or downloads needed.
    for (final f in _fontFiles) {
      final out = File('${fontsDir.path}/$f');
      if (!out.existsSync()) await out.writeAsBytes((await rootBundle.load('assets/fonts/$f')).buffer.asUint8List());
    }
    await FFmpegKitConfig.setFontDirectoryList([fontsDir.path, '/system/fonts']);
    final assFile = File('${work.path}/captions.ass');
    await assFile.writeAsString(buildAss(p));
    final output = '${exports.path}/${p.id}_${DateTime.now().millisecondsSinceEpoch}.mp4';
    String? letterBg, sceneBg;
    if (letterScene(p)) {
      letterBg = '${work.path}/letter_bg.png';
      await File(letterBg).writeAsBytes(await letterBackgroundPng(1080, 1920));
    } else if (natureSky(p)) {
      sceneBg = await _png('${work.path}/nature_bg.png', (c, s) => paintNatureSky(c, s, natureOf(p.theme)!));
    }
    onStatus?.call('Rendering 1080 × 1920 MP4 on this phone…');
    await RenderLog.step('encoding starts');
    await _run(ffmpegArgs(letterBg: letterBg, sceneBg: sceneBg, p: p, assPath: assFile.path, fontsDir: fontsDir.path, output: output, durationMs: durationMs, bgHex: bgHex, accentHex: accentHex, quality: renderQuality(quality)),
        durationMs, onProgress, background: false);
    if (!File(output).existsSync()) throw Exception('The video file was not created.');
    return output;
  }

  @override
  Future<String> renderEditor(EditorProject p, {void Function(double)? onProgress, String quality = defaultRenderQuality}) async {
    final out = '${(await _dir('exports')).path}/edit_${p.id}_${DateTime.now().millisecondsSinceEpoch}.mp4';
    await RenderLog.begin('Video Editor: ${p.clips.length} clips (${p.clips.where((c) => c.isImage).length} photos), ${(p.durationMs / 1000).round()} s, quality $quality');
    // Photos are shrunk by the phone first (big iPhone HEIC photos would otherwise go straight into FFmpeg).
    if (p.clips.any((c) => c.isImage)) {
      final work = await _dir('render/editor');
      final (w, h) = p.size;
      p = EditorProject.fromJson(p.toJson());
      for (var i = 0; i < p.clips.length; i++) {
        final c = p.clips[i];
        if (!c.isImage) continue;
        final small = await shrinkPicture(c.path, w, h, '${work.path}/e$i.png');
        if (small != null) p.clips[i] = EditorClip.fromJson({...c.toJson(), 'path': small});
      }
    }
    await RenderLog.step('encoding starts');
    try {
      await _run(editorFfmpegArgs(p, out, quality: renderQuality(quality)), p.durationMs, onProgress, title: 'Exporting your edit');
    } catch (e) {
      await RenderLog.end('failed: $e');
      rethrow;
    }
    await RenderLog.end('done');
    if (!File(out).existsSync()) throw Exception('The video file was not created.');
    return out;
  }

  @override
  Future<void> deleteFile(String path) async {
    try {
      await File(path).delete();
    } catch (_) {}
  }

  @override
  int fileSize(String path) {
    try {
      return File(path).lengthSync();
    } catch (_) {
      return 0;
    }
  }

  @override
  Future<String?> compressVideo(String input, CompressLevel level, {void Function(double)? onProgress}) async {
    final info = await probe(input);
    final out = '${(await _dir('exports')).path}/compressed_${level.id}_${DateTime.now().millisecondsSinceEpoch}.mp4';
    await _run(compressArgs(input, out, level, hasAudio: info.hasAudio), info.durationMs, onProgress, title: 'Compressing your video');
    if (!File(out).existsSync()) throw Exception('The compressed video was not created.');
    if (File(out).lengthSync() >= fileSize(input)) {
      await File(out).delete(); // not smaller: keep the original
      return null;
    }
    return out;
  }

  @override
  Future<({int durationMs, bool hasAudio})> probe(String path) async {
    final info = (await FFprobeKit.getMediaInformation(path)).getMediaInformation();
    final secs = double.tryParse(info?.getDuration() ?? '') ?? 0;
    final audio = (info?.getStreams() ?? const []).any((s) => s.getType() == 'audio');
    return (durationMs: (secs * 1000).round(), hasAudio: audio);
  }

  @override
  Future<List<String>> copyAssets(List<String> assetPaths) async {
    final dir = await _dir('templates'), out = <String>[];
    for (final a in assetPaths) {
      final f = File('${dir.path}/${a.split('/').last}');
      if (!f.existsSync()) await f.writeAsBytes((await rootBundle.load(a)).buffer.asUint8List());
      out.add(f.path);
    }
    return out;
  }

  @override
  Future<String?> thumbnail(String path, int atMs) async {
    final out = '${(await _dir('thumbs')).path}/t_${path.hashCode}_$atMs.jpg';
    if (File(out).existsSync()) return out;
    final s = await FFmpegKit.executeWithArguments(['-y', '-ss', (atMs / 1000).toStringAsFixed(2), '-i', path, '-frames:v', '1', '-vf', 'scale=240:-2', out]);
    return ReturnCode.isSuccess(await s.getReturnCode()) && File(out).existsSync() ? out : null;
  }
}

/// Decodes a photo with the phone's own image decoder, already shrunk to just cover [w]x[h], and saves it as PNG.
/// iPhone photos arrive as the camera's original HEIC: on an iPhone 17 that is a 24–48 MP picture made of
/// hundreds of tiles, which FFmpeg decodes with huge memory (iOS then closes the app). iOS decodes them natively,
/// straight to the small size, and applies the photo's rotation. Returns null if the picture cannot be read.
Future<String?> shrinkPicture(String src, int w, int h, String out) async {
  try {
    // (the codec takes the buffer and frees it itself)
    final buf = await ui.ImmutableBuffer.fromFilePath(src);
    final codec = await ui.instantiateImageCodecWithSize(buf, getTargetSize: (iw, ih) {
      // Same factor for both sides (so a rotated photo is never stretched), big enough to cover either way round.
      final k = math.min(1.0, math.max(math.max(w / iw, h / ih), math.max(w / ih, h / iw)));
      return ui.TargetImageSize(width: math.max(1, (iw * k).round()), height: math.max(1, (ih * k).round()));
    });
    final frame = await codec.getNextFrame();
    codec.dispose();
    final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    if (png == null) return null;
    await File(out).writeAsBytes(png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes), flush: true);
    return out;
  } catch (_) {
    return null;
  }
}
