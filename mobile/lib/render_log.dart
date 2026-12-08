// Render diary: before each step of a render the app writes what it is about to do (and how much memory iOS still
// allows) to a small file, flushed straight to disk. If the phone closes the app in the middle (iOS does this when
// an app uses too much memory, without any crash report), the next launch finds the unfinished diary and can show
// "The last render stopped at: …" so the user can send it to us.
import 'dart:io';
import 'package:background_render/background_render.dart';
import 'package:path_provider/path_provider.dart';

class RenderLog {
  RenderLog._();
  static File? _file;
  static const _endMark = '== finished';

  static Future<File> _f() async => _file ??= File('${(await getApplicationDocumentsDirectory()).path}/render_diary.txt');

  /// Starts a new diary for a render.
  static Future<void> begin(String what) async {
    try {
      final info = await BackgroundRender.deviceInfo();
      (await _f()).writeAsStringSync('${DateTime.now().toIso8601String().substring(0, 19)}  $what\n'
          'Phone: ${info.model ?? Platform.operatingSystemVersion}\n', flush: true);
      await step('start (free memory ${info.availableMb ?? '?'} MB)');
    } catch (_) {}
  }

  /// Notes the step that is about to run.
  static Future<void> step(String what) async {
    try {
      final f = await _f();
      if (!f.existsSync()) return;
      final mb = (await BackgroundRender.deviceInfo()).availableMb;
      f.writeAsStringSync('${DateTime.now().toIso8601String().substring(11, 19)}  $what${mb != null ? '  · free $mb MB' : ''}\n', mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  /// The render ended normally (finished, failed with a message, or cancelled): nothing to report.
  static Future<void> end(String how) async {
    try {
      final f = await _f();
      if (f.existsSync()) f.writeAsStringSync('$_endMark: $how\n', mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  /// The diary of a render the phone stopped (the app was closed mid-render), or null.
  static Future<String?> unfinished() async {
    try {
      final f = await _f();
      if (!f.existsSync()) return null;
      final text = f.readAsStringSync();
      return text.contains(_endMark) ? null : text;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() async {
    try {
      final f = await _f();
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  /// The last step written, for a short message.
  static String lastStep(String diary) {
    final lines = diary.trim().split('\n').where((l) => l.trim().isNotEmpty).toList();
    return lines.isEmpty ? '' : lines.last.replaceFirst(RegExp(r'^\d\d:\d\d:\d\d\s+'), '');
  }
}
