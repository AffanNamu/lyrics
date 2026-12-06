// "My Videos": every finished render is recorded here immediately, whether or not the user is still looking at the
// screen. Files live in the app's private storage until the user deletes them; saving/sharing copies them out.
import 'app_paths.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ExportRecord {
  ExportRecord({required this.id, required this.path, required this.title, required this.kind, required this.createdAt, this.projectId, this.durationMs = 0, this.width = 1080, this.height = 1920, this.savedTo});
  final String id, path, title, kind; // kind: 'lyrics' | 'editor'
  final String? projectId;
  final DateTime createdAt;
  final int durationMs, width, height;
  String? savedTo;
  bool get exists => path.startsWith('/fake') || File(path).existsSync();
  Map<String, dynamic> toJson() => {'id': id, 'path': path, 'title': title, 'kind': kind, 'projectId': projectId, 'createdAt': createdAt.millisecondsSinceEpoch, 'durationMs': durationMs, 'width': width, 'height': height, 'savedTo': savedTo};
  factory ExportRecord.fromJson(Map<String, dynamic> j) => ExportRecord(
        id: j['id'] as String,
        path: fixPath(j['path'] as String),
        title: (j['title'] ?? 'Video') as String,
        kind: (j['kind'] ?? 'lyrics') as String,
        projectId: j['projectId'] as String?,
        createdAt: DateTime.fromMillisecondsSinceEpoch((j['createdAt'] as num?)?.toInt() ?? 0),
        durationMs: (j['durationMs'] as num?)?.toInt() ?? 0,
        width: (j['width'] as num?)?.toInt() ?? 1080,
        height: (j['height'] as num?)?.toInt() ?? 1920,
        savedTo: j['savedTo'] as String?,
      );
}

class Library extends ChangeNotifier {
  Library._();
  static final Library instance = Library._();
  static const _key = 'my_videos';
  List<ExportRecord> videos = [];
  bool loaded = false;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      videos = (jsonDecode(prefs.getString(_key) ?? '[]') as List).map((e) => ExportRecord.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      videos = [];
    }
    videos.removeWhere((v) => !v.exists); // files removed by the system or by "clear storage"
    loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async => (await SharedPreferences.getInstance()).setString(_key, jsonEncode(videos.map((v) => v.toJson()).toList()));

  Future<void> add(ExportRecord r) async {
    videos.insert(0, r);
    notifyListeners();
    await _persist();
  }

  Future<void> markSaved(ExportRecord r, String where) async {
    r.savedTo = where;
    notifyListeners();
    await _persist();
  }

  Future<void> remove(ExportRecord r) async {
    videos.remove(r);
    if (!r.path.startsWith('/fake')) {
      try {
        await File(r.path).delete();
      } catch (_) {}
    }
    notifyListeners();
    await _persist();
  }

  @visibleForTesting
  void reset() {
    videos = [];
    loaded = false;
  }
}

/// Cross-feature navigation (e.g. "open this lyric video in the Video Editor").
class AppController extends ChangeNotifier {
  AppController._();
  static final AppController instance = AppController._();
  int tab = 0;
  ({String path, String title})? pendingEditorClip;

  /// Set by Home: '' = new blank lyric project, otherwise a template/theme id.
  String? pendingLyricTemplate;
  void newLyricProject([String template = '']) {
    pendingLyricTemplate = template;
    goTo(1);
  }
  void goTo(int t) {
    tab = t;
    notifyListeners();
  }

  /// Reopen the project a video was made from (My Videos → "Open in Studio" / "Open in Editor").
  String? pendingLyricProjectId, pendingEditorProjectId;
  void openProject(ExportRecord r) {
    if (r.projectId == null) return;
    if (r.kind == 'editor') {
      pendingEditorProjectId = r.projectId;
      goTo(2);
    } else {
      pendingLyricProjectId = r.projectId;
      goTo(1);
    }
  }

  void openInEditor(String path, String title) {
    pendingEditorClip = (path: path, title: title);
    goTo(2);
  }
}
