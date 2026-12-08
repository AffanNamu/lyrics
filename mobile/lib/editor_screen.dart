// Video Editor: join and trim videos and photos, add music, choose the format, export. Fully offline.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'editor_model.dart';
import 'library.dart';
import 'pick_source.dart';
import 'quality_picker.dart';
import 'lyrics_format.dart' show newId;
import 'services.dart';
import 'videos_screen.dart';

const _lime = Color(0xFFC8F36B);
const _panel = Color(0xFF141B27);
const _panel2 = Color(0xFF1B2433);
const _imageExt = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'heif'};

String _fmt(int ms) => '${ms ~/ 60000}:${(ms % 60000 ~/ 1000).toString().padLeft(2, '0')}.${ms % 1000 ~/ 100}';

class EditorStore {
  static const _key = 'editor_projects';
  static Future<List<EditorProject>> load() async {
    try {
      return (jsonDecode((await SharedPreferences.getInstance()).getString(_key) ?? '[]') as List).map((e) => EditorProject.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<EditorProject> all) async => (await SharedPreferences.getInstance()).setString(_key, jsonEncode(all.map((p) => p.toJson()).toList()));
}

/// Adds picked files (or a rendered video) to a project as clips: probes length/sound, makes a thumbnail.
Future<List<EditorClip>> clipsFromFiles(List<String> paths, StudioServices svc) async {
  final out = <EditorClip>[];
  for (final path in paths) {
    final ext = path.split('.').last.toLowerCase();
    if (_imageExt.contains(ext)) {
      out.add(EditorClip(path: path, kind: 'image', outMs: 4000, hasAudio: false, thumb: path));
    } else {
      final info = await svc.probe(path);
      if (info.durationMs <= 0) continue;
      out.add(EditorClip(path: path, kind: 'video', sourceMs: info.durationMs, outMs: info.durationMs, hasAudio: info.hasAudio, thumb: await svc.thumbnail(path, math.min(1000, info.durationMs ~/ 2))));
    }
  }
  return out;
}

class EditorHome extends StatefulWidget {
  const EditorHome({super.key, required this.services});
  final StudioServices services;
  @override
  State<EditorHome> createState() => _EditorHomeState();
}

class _EditorHomeState extends State<EditorHome> {
  List<EditorProject> projects = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    EditorStore.load().then((p) {
      if (!mounted) return;
      setState(() {
        projects = p;
        loading = false;
      });
      _checkHandoff();
    });
    AppController.instance.addListener(_checkHandoff);
  }

  @override
  void dispose() {
    AppController.instance.removeListener(_checkHandoff);
    super.dispose();
  }

  Future<void> _checkHandoff() async {
    final open = AppController.instance.pendingEditorProjectId;
    if (open != null && !loading && mounted) {
      AppController.instance.pendingEditorProjectId = null;
      final p = projects.where((x) => x.id == open).firstOrNull;
      if (p == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That editor project was deleted, so it cannot be reopened.')));
        return;
      }
      await _open(p);
      return;
    }
    final h = AppController.instance.pendingEditorClip;
    if (h == null || loading || !mounted) return;
    AppController.instance.pendingEditorClip = null;
    final p = EditorProject(title: h.title, clips: await clipsFromFiles([h.path], widget.services));
    await _open(p, isNew: true);
  }

  Future<void> _open(EditorProject p, {bool isNew = false}) async {
    if (isNew) projects.insert(0, p);
    await EditorStore.save(projects);
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => EditorScreen(project: p, services: widget.services, onChanged: () => EditorStore.save(projects))));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Video Editor', style: TextStyle(fontWeight: FontWeight.w900))),
        body: loading
            ? const Center(child: CircularProgressIndicator(color: _lime))
            : ListView(padding: const EdgeInsets.all(16), children: [
                const Text('Join clips, trim, add photos and music — on this phone, offline.', style: TextStyle(color: Colors.white60)),
                const SizedBox(height: 14),
                FilledButton.icon(
                    key: const Key('newEditorProject'),
                    onPressed: () async {
                      final files = await chooseFromFiles(context, PickKind.media);
                      if (files == null || !context.mounted) return;
                      final paths = await widget.services.pickManyAndCopy(FileType.media, 'editor', fromFiles: files);
                      final p = EditorProject(clips: await clipsFromFiles(paths, widget.services));
                      await _open(p, isNew: true);
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('New video — pick videos & photos'),
                    style: FilledButton.styleFrom(backgroundColor: _lime, foregroundColor: Colors.black, minimumSize: const Size.fromHeight(52))),
                const SizedBox(height: 20),
                if (projects.isEmpty) const Text('Your edits will appear here.', style: TextStyle(color: Colors.white38)),
                for (final p in projects)
                  Card(
                      color: _panel,
                      child: ListTile(
                        leading: const Icon(Icons.movie_edit, color: _lime),
                        title: Text(p.title),
                        subtitle: Text('${p.clips.length} clips · ${_fmt(p.durationMs)} · ${p.aspect}'),
                        trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              setState(() => projects.remove(p));
                              await EditorStore.save(projects);
                            }),
                        onTap: () => _open(p),
                      )),
              ]),
      );
}

/// Preview of one clip at [posMs] (source time). Tests replace this builder.
Widget Function(EditorClip clip, int posMs, bool playing, void Function(int) onPos, VoidCallback onEnd) clipPreviewBuilder =
    (c, pos, playing, onPos, onEnd) => ClipPreview(key: ValueKey(c.id), clip: c, posMs: pos, playing: playing, onPos: onPos, onEnd: onEnd);

class ClipPreview extends StatefulWidget {
  const ClipPreview({super.key, required this.clip, required this.posMs, required this.playing, required this.onPos, required this.onEnd});
  final EditorClip clip;
  final int posMs;
  final bool playing;
  final void Function(int) onPos;
  final VoidCallback onEnd;
  @override
  State<ClipPreview> createState() => _ClipPreviewState();
}

class _ClipPreviewState extends State<ClipPreview> {
  VideoPlayerController? c;
  Timer? timer;
  bool ended = false;

  @override
  void initState() {
    super.initState();
    if (!widget.clip.isImage) {
      c = VideoPlayerController.file(File(widget.clip.path))
        ..initialize().then((_) {
          if (!mounted) return;
          c!.seekTo(Duration(milliseconds: widget.posMs));
          setState(() {});
          _apply();
        });
      c!.addListener(_tick);
    }
    _apply();
  }

  void _tick() {
    final v = c!.value;
    if (!v.isInitialized || !widget.playing) return;
    final ms = v.position.inMilliseconds;
    widget.onPos(ms);
    if (ms >= widget.clip.outMs - 40 && !ended) {
      ended = true;
      c!.pause();
      widget.onEnd();
    }
  }

  void _apply() {
    timer?.cancel();
    ended = false;
    if (widget.clip.isImage) {
      if (widget.playing) {
        var pos = widget.posMs;
        timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
          pos += 100;
          widget.onPos(pos);
          if (pos >= widget.clip.outMs) {
            timer?.cancel();
            widget.onEnd();
          }
        });
      }
      return;
    }
    final v = c;
    if (v == null || !v.value.isInitialized) return;
    v.setVolume(widget.clip.muted ? 0 : widget.clip.volume);
    if (widget.playing) {
      v.play();
    } else {
      v.pause();
      if ((v.value.position.inMilliseconds - widget.posMs).abs() > 60) v.seekTo(Duration(milliseconds: widget.posMs));
    }
  }

  @override
  void didUpdateWidget(ClipPreview old) {
    super.didUpdateWidget(old);
    if (old.playing != widget.playing || (!widget.playing && old.posMs != widget.posMs) || old.clip.muted != widget.clip.muted) _apply();
  }

  @override
  void dispose() {
    timer?.cancel();
    c?.removeListener(_tick);
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.clip.isImage) return Image.file(File(widget.clip.path), fit: BoxFit.contain, cacheWidth: 1080);
    final v = c;
    if (v == null || !v.value.isInitialized) return const Center(child: CircularProgressIndicator(color: _lime));
    return Center(child: AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v)));
  }
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.project, required this.services, required this.onChanged});
  final EditorProject project;
  final StudioServices services;
  final Future<void> Function() onChanged;
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  EditorProject get p => widget.project;
  int sel = 0, posMs = 0;
  bool playing = false;
  double? exportProgress;
  final undo = <String>[], redo = <String>[];
  late String _snap = jsonEncode(p.toJson());

  @override
  void initState() {
    super.initState();
    if (p.clips.isNotEmpty) posMs = p.clips.first.inMs;
  }

  void commit() {
    final now = jsonEncode(p.toJson());
    if (now != _snap) {
      undo.add(_snap);
      if (undo.length > 60) undo.removeAt(0);
      redo.clear();
      _snap = now;
      p.updatedAt = DateTime.now();
    }
    sel = sel.clamp(0, math.max(0, p.clips.length - 1));
    widget.onChanged();
    setState(() {});
  }

  void _restore(String json) {
    final r = EditorProject.fromJson(jsonDecode(json) as Map<String, dynamic>);
    p
      ..title = r.title
      ..aspect = r.aspect
      ..clips = r.clips
      ..musicPath = r.musicPath
      ..musicVolume = r.musicVolume;
    _snap = json;
    sel = sel.clamp(0, math.max(0, p.clips.length - 1));
    widget.onChanged();
    setState(() {});
  }

  EditorClip? get clip => p.clips.isEmpty ? null : p.clips[sel];

  void _select(int i) => setState(() {
        playing = false;
        sel = i;
        posMs = p.clips[i].inMs;
      });

  Future<void> _addMedia() async {
    final files = await chooseFromFiles(context, PickKind.media);
    if (files == null || !mounted) return;
    final paths = await widget.services.pickManyAndCopy(FileType.media, 'editor', fromFiles: files);
    final add = await clipsFromFiles(paths, widget.services);
    if (add.isEmpty) return;
    p.clips.insertAll(p.clips.isEmpty ? 0 : sel + 1, add);
    commit();
  }

  Future<void> _export() async {
    if (p.clips.isEmpty) return;
    final quality = await showExportQualitySheet(context);
    if (quality == null || !mounted) return;
    setState(() {
      playing = false;
      exportProgress = 0;
    });
    try {
      final out = await widget.services.renderEditor(p, quality: quality, onProgress: (f) => mounted ? setState(() => exportProgress = f) : null);
      final (w, h) = p.size;
      final rec = ExportRecord(id: newId(), path: out, title: p.title, kind: 'editor', projectId: p.id, createdAt: DateTime.now(), durationMs: p.durationMs, width: w, height: h);
      await Library.instance.add(rec); // recorded even if the user has left this screen
      if (mounted) {
        setState(() => exportProgress = null);
        await showVideoResult(context, rec, widget.services);
      }
    } catch (e) {
      if (mounted) {
        setState(() => exportProgress = null);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Export failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final (w, h) = p.size;
    final c = clip;
    return Scaffold(
      appBar: AppBar(
        title: Text(p.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'Undo', onPressed: undo.isEmpty ? null : () => _restore(_popTo(undo, redo)), icon: const Icon(Icons.undo)),
          IconButton(tooltip: 'Redo', onPressed: redo.isEmpty ? null : () => _restore(_popTo(redo, undo)), icon: const Icon(Icons.redo)),
          IconButton(
              tooltip: 'Rename',
              icon: const Icon(Icons.edit),
              onPressed: () async {
                final ctl = TextEditingController(text: p.title);
                final v = await showDialog<String>(
                    context: context,
                    builder: (d) => AlertDialog(title: const Text('Video name'), content: TextField(controller: ctl, autofocus: true), actions: [
                          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(d, ctl.text.trim()), child: const Text('Save')),
                        ]));
                if (v != null && v.isNotEmpty) {
                  p.title = v;
                  commit();
                }
              }),
        ],
      ),
      body: exportProgress != null
          ? Center(
              child: Padding(
                  padding: const EdgeInsets.all(30),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Exporting your video…', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 14),
                    LinearProgressIndicator(value: exportProgress, color: _lime),
                    const SizedBox(height: 8),
                    Text('${((exportProgress ?? 0) * 100).round()}% · you can leave this screen; the video will be in My Videos.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60)),
                  ])))
          : Column(children: [
              Expanded(
                  child: Container(
                      color: Colors.black,
                      width: double.infinity,
                      child: Center(
                          child: AspectRatio(
                              aspectRatio: w / h,
                              child: ColoredBox(
                                  color: Colors.black,
                                  child: c == null
                                      ? const Center(child: Text('Add videos or photos', style: TextStyle(color: Colors.white38)))
                                      : clipPreviewBuilder(c, posMs, playing, (ms) => posMs = ms, _nextClip)))))),
              if (c != null) _transport(c),
              SizedBox(height: 92, child: _timeline()),
              if (c != null) _clipTools(c),
              _projectBar(),
            ]),
    );
  }

  String _popTo(List<String> from, List<String> to) {
    to.add(_snap);
    return from.removeLast();
  }

  void _nextClip() {
    if (sel + 1 < p.clips.length) {
      setState(() {
        sel++;
        posMs = p.clips[sel].inMs;
      });
    } else {
      setState(() => playing = false);
    }
  }

  Widget _transport(EditorClip c) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Row(children: [
        IconButton.filled(
            key: const Key('editorPlay'),
            style: IconButton.styleFrom(backgroundColor: _lime, foregroundColor: Colors.black),
            onPressed: () => setState(() => playing = !playing),
            icon: Icon(playing ? Icons.pause : Icons.play_arrow)),
        Expanded(
            child: Slider(
                value: posMs.clamp(c.inMs, c.outMs).toDouble(),
                min: c.inMs.toDouble(),
                max: math.max(c.inMs + 1, c.outMs).toDouble(),
                activeColor: _lime,
                onChanged: (v) => setState(() {
                      playing = false;
                      posMs = v.round();
                    }))),
        Text('${_fmt(p.startOf(sel) + posMs - c.inMs)} / ${_fmt(p.durationMs)}', style: const TextStyle(fontSize: 11, color: Colors.white60)),
      ]));

  Widget _timeline() => p.clips.isEmpty
      ? Center(child: OutlinedButton.icon(key: const Key('addMedia'), onPressed: _addMedia, icon: const Icon(Icons.add), label: const Text('Add videos & photos')))
      : ReorderableListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          itemCount: p.clips.length,
          onReorder: (a, b) {
            p.move(a, b > a ? b - 1 : b);
            sel = p.clips.indexWhere((x) => x.id == p.clips[(b > a ? b - 1 : b).clamp(0, p.clips.length - 1)].id);
            commit();
          },
          footer: Padding(padding: const EdgeInsets.only(left: 6), child: IconButton.filledTonal(key: const Key('addMedia'), onPressed: _addMedia, icon: const Icon(Icons.add))),
          itemBuilder: (context, i) {
            final c = p.clips[i];
            final width = (60 + c.durMs / 1000 * 8).clamp(64.0, 180.0);
            return GestureDetector(
              key: ValueKey(c.id),
              onTap: () => _select(i),
              child: Container(
                width: width,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                    color: _panel2,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: i == sel ? _lime : Colors.white12, width: i == sel ? 2 : 1),
                    image: c.thumb != null && File(c.thumb!).existsSync() ? DecorationImage(image: FileImage(File(c.thumb!)), fit: BoxFit.cover, opacity: 0.7) : null),
                padding: const EdgeInsets.all(6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(c.isImage ? Icons.image : Icons.videocam, size: 14, color: Colors.white),
                  const Spacer(),
                  Text(_fmt(c.durMs), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, shadows: [Shadow(blurRadius: 4)])),
                ]),
              ),
            );
          });

  Widget _clipTools(EditorClip c) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (c.isImage)
          Row(children: [
            const Text('Show for', style: TextStyle(color: Colors.white60, fontSize: 12)),
            Expanded(
                child: Slider(
                    value: (c.durMs / 1000).clamp(1, 15),
                    min: 1,
                    max: 15,
                    divisions: 28,
                    activeColor: _lime,
                    label: '${(c.durMs / 1000).toStringAsFixed(1)} s',
                    onChanged: (v) => setState(() => c.outMs = (v * 1000).round()),
                    onChangeEnd: (_) => commit())),
            Text('${(c.durMs / 1000).toStringAsFixed(1)} s', style: const TextStyle(fontSize: 12)),
          ])
        else
          Row(children: [
            const Text('Trim', style: TextStyle(color: Colors.white60, fontSize: 12)),
            Expanded(
                child: RangeSlider(
                    key: const Key('trim'),
                    values: RangeValues(c.inMs.toDouble(), c.outMs.toDouble()),
                    min: 0,
                    max: math.max(1, c.sourceMs).toDouble(),
                    activeColor: _lime,
                    onChanged: (r) => setState(() {
                          p.trim(sel, r.start.round(), r.end.round());
                          posMs = posMs.clamp(c.inMs, c.outMs);
                        }),
                    onChangeEnd: (_) => commit())),
            Text(_fmt(c.durMs), style: const TextStyle(fontSize: 12)),
          ]),
        Wrap(spacing: 4, children: [
          if (!c.isImage)
            TextButton.icon(
                key: const Key('splitClip'),
                onPressed: () {
                  if (!p.split(sel, posMs)) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Move the playhead inside the clip to split it')));
                    return;
                  }
                  commit();
                },
                icon: const Icon(Icons.content_cut, size: 18),
                label: const Text('Split')),
          TextButton.icon(
              key: const Key('duplicateClip'),
              onPressed: () {
                p.clips.insert(sel + 1, c.copy());
                commit();
              },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Duplicate')),
          if (!c.isImage && c.hasAudio)
            TextButton.icon(
                onPressed: () {
                  c.muted = !c.muted;
                  commit();
                },
                icon: Icon(c.muted ? Icons.volume_off : Icons.volume_up, size: 18),
                label: Text(c.muted ? 'Muted' : 'Sound')),
          IconButton(tooltip: 'Move earlier', onPressed: sel == 0 ? null : () => _moveSel(-1), icon: const Icon(Icons.chevron_left)),
          IconButton(tooltip: 'Move later', onPressed: sel >= p.clips.length - 1 ? null : () => _moveSel(1), icon: const Icon(Icons.chevron_right)),
          TextButton.icon(
              key: const Key('deleteClip'),
              onPressed: () {
                p.clips.removeAt(sel);
                posMs = p.clips.isEmpty ? 0 : p.clips[sel.clamp(0, p.clips.length - 1)].inMs;
                commit();
              },
              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
              label: const Text('Delete', style: TextStyle(color: Colors.redAccent))),
        ]),
      ]));

  void _moveSel(int d) {
    p.move(sel, sel + d);
    sel += d;
    commit();
  }

  Widget _projectBar() => Container(
      color: _panel,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: SafeArea(
          top: false,
          child: Row(children: [
            DropdownButton<String>(
                value: p.aspect,
                underline: const SizedBox(),
                items: [for (final e in editorAspects.entries) DropdownMenuItem(value: e.key, child: Text(e.key))],
                onChanged: (v) {
                  p.aspect = v ?? p.aspect;
                  commit();
                }),
            const SizedBox(width: 6),
            Expanded(
                child: p.musicPath == null
                    ? TextButton.icon(
                        key: const Key('addMusic'),
                        onPressed: () async {
                          final files = await chooseFromFiles(context, PickKind.audio);
                          if (files == null || !context.mounted) return;
                          final m = await widget.services.pickAndCopy(FileType.audio, 'editor', 'music', fromFiles: files);
                          if (m != null) {
                            p.musicPath = m;
                            commit();
                          }
                        },
                        icon: const Icon(Icons.music_note),
                        label: const Text('Add music'))
                    : Row(children: [
                        const Icon(Icons.music_note, size: 18, color: _lime),
                        Expanded(
                            child: Slider(
                                value: p.musicVolume,
                                activeColor: _lime,
                                onChanged: (v) => setState(() => p.musicVolume = v),
                                onChangeEnd: (_) => commit())),
                        IconButton(
                            tooltip: 'Remove music',
                            onPressed: () {
                              p.musicPath = null;
                              commit();
                            },
                            icon: const Icon(Icons.close, size: 18)),
                      ])),
            FilledButton(
                key: const Key('exportEdit'),
                onPressed: p.clips.isEmpty ? null : _export,
                style: FilledButton.styleFrom(backgroundColor: _lime, foregroundColor: Colors.black),
                child: const Text('Export')),
          ])));
}
