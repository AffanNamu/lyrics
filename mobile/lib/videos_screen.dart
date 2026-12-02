// My Videos: every rendered video stays here (app storage) until deleted. Play in the app, save to the phone,
// share, or continue in the Video Editor.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'compress_screen.dart';
import 'library.dart';
import 'services.dart';

const _lime = Color(0xFFC8F36B);
const _panel = Color(0xFF141B27);

/// Builds the in-app player. Tests replace it (platform video views are unavailable there).
Widget Function(String path) videoPreviewBuilder = (path) => InlineVideoPlayer(path: path);

String fmtDate(DateTime d) => '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String fmtDur(int ms) => '${ms ~/ 60000}:${(ms % 60000 ~/ 1000).toString().padLeft(2, '0')}';

class InlineVideoPlayer extends StatefulWidget {
  const InlineVideoPlayer({super.key, required this.path, this.autoplay = true});
  final String path;
  final bool autoplay;
  @override
  State<InlineVideoPlayer> createState() => _InlineVideoPlayerState();
}

class _InlineVideoPlayerState extends State<InlineVideoPlayer> {
  late final VideoPlayerController c = VideoPlayerController.file(File(widget.path));
  bool ready = false;
  @override
  void initState() {
    super.initState();
    c.initialize().then((_) {
      if (!mounted) return;
      setState(() => ready = true);
      c.setLooping(true);
      if (widget.autoplay) c.play();
    });
    c.addListener(() => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const ColoredBox(color: Colors.black, child: Center(child: CircularProgressIndicator(color: _lime)));
    return GestureDetector(
      onTap: () => c.value.isPlaying ? c.pause() : c.play(),
      child: Stack(alignment: Alignment.center, children: [
        Center(child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))),
        if (!c.value.isPlaying) const Icon(Icons.play_circle_fill, size: 64, color: Colors.white70),
        Positioned(left: 0, right: 0, bottom: 0, child: VideoProgressIndicator(c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: _lime))),
      ]),
    );
  }
}

/// Actions shared by the result sheet and the player page.
class VideoActions extends StatelessWidget {
  const VideoActions({super.key, required this.record, required this.services, this.onDone, this.showOpenProject = false});
  final ExportRecord record;
  final StudioServices services;
  final VoidCallback? onDone;

  /// My Videos: offer to reopen the lyric/editor project this video came from.
  final bool showOpenProject;
  @override
  Widget build(BuildContext context) {
    void toast(String s) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s), behavior: SnackBarBehavior.floating));
    return Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
      FilledButton.icon(
          key: const Key('saveVideo'),
          style: FilledButton.styleFrom(backgroundColor: _lime, foregroundColor: Colors.black),
          onPressed: () async {
            final where = await services.saveVideo(record.path, '${record.title}.mp4');
            if (where != null) {
              await Library.instance.markSaved(record, where);
              toast('Saved to your phone');
            }
          },
          icon: const Icon(Icons.download),
          label: Text(record.savedTo == null ? 'Save to phone' : 'Save again')),
      OutlinedButton.icon(key: const Key('shareVideo'), onPressed: () => services.share(record.path, record.title), icon: const Icon(Icons.share), label: const Text('Share')),
      OutlinedButton.icon(
          key: const Key('compressVideo'),
          onPressed: () => showCompressSheet(context, services, source: record),
          icon: const Icon(Icons.compress),
          label: const Text('Compress')),
      OutlinedButton.icon(
          key: const Key('openInEditor'),
          onPressed: () {
            onDone?.call();
            AppController.instance.openInEditor(record.path, record.title);
          },
          icon: const Icon(Icons.movie_edit),
          label: const Text('Edit in Video Editor')),
      if (showOpenProject && record.projectId != null)
        OutlinedButton.icon(
            key: const Key('openProject'),
            onPressed: () {
              onDone?.call();
              AppController.instance.openProject(record);
            },
            icon: Icon(record.kind == 'editor' ? Icons.video_settings : Icons.lyrics),
            label: Text(record.kind == 'editor' ? 'Open in Editor' : 'Open in Studio')),
    ]);
  }
}

/// Shown when a render finishes. It cannot be swiped or tapped away by accident; the video is already in My Videos.
Future<void> showVideoResult(BuildContext context, ExportRecord r, StudioServices services) => showModalBottomSheet(
    context: context,
    isDismissible: false,
    enableDrag: false,
    isScrollControlled: true,
    backgroundColor: _panel,
    builder: (c) => SafeArea(
        child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Your video is ready', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              const Text('It is kept in My Videos — save or share it any time.', style: TextStyle(color: Colors.white60, fontSize: 12)),
              const SizedBox(height: 12),
              ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(height: MediaQuery.of(c).size.height * 0.42, child: videoPreviewBuilder(r.path))),
              const SizedBox(height: 14),
              VideoActions(record: r, services: services, onDone: () => Navigator.pop(c)),
              const SizedBox(height: 6),
              TextButton.icon(
                  key: const Key('resultDone'),
                  onPressed: () => Navigator.pop(c),
                  icon: const Icon(Icons.arrow_back),
                  label: Text(r.kind == 'editor' ? 'Back to Editor' : 'Back to Studio')),
            ]))));

class VideosScreen extends StatelessWidget {
  const VideosScreen({super.key, required this.services});
  final StudioServices services;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('My Videos', style: TextStyle(fontWeight: FontWeight.w900))),
        body: ListenableBuilder(
            listenable: Library.instance,
            builder: (context, _) {
              final vids = Library.instance.videos;
              if (vids.isEmpty) {
                return const Center(
                    child: Padding(
                        padding: EdgeInsets.all(30),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.video_library_outlined, size: 48, color: _lime),
                          SizedBox(height: 10),
                          Text('No videos yet', style: TextStyle(fontWeight: FontWeight.bold)),
                          Text('Everything you render appears here, ready to play, save or share.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)),
                        ])));
              }
              return ListView.separated(
                padding: const EdgeInsets.all(14),
                itemCount: vids.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final v = vids[i];
                  return Card(
                      color: _panel,
                      child: ListTile(
                        key: Key('video-${v.id}'),
                        leading: _Thumb(path: v.path, services: services),
                        title: Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${v.kind == 'editor' ? 'Video Editor' : 'Lyric video'} · ${fmtDur(v.durationMs)} · ${fmtDate(v.createdAt)}${v.savedTo != null ? ' · saved' : ''}',
                            style: const TextStyle(fontSize: 11)),
                        trailing: IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(title: const Text('Delete this video?'), content: const Text('It will be removed from the app. Copies you saved to the phone stay.'), actions: [
                                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
                                      ]));
                              if (ok == true) await Library.instance.remove(v);
                            }),
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VideoPage(record: v, services: services))),
                      ));
                },
              );
            }),
      );
}

class _Thumb extends StatefulWidget {
  const _Thumb({required this.path, required this.services});
  final String path;
  final StudioServices services;
  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  String? thumb;
  @override
  void initState() {
    super.initState();
    widget.services.thumbnail(widget.path, 1500).then((t) => mounted ? setState(() => thumb = t) : null).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
          width: 48,
          height: 64,
          child: thumb != null && File(thumb!).existsSync() ? Image.file(File(thumb!), fit: BoxFit.cover) : const ColoredBox(color: Colors.black26, child: Icon(Icons.movie, color: _lime))));
}

class VideoPage extends StatelessWidget {
  const VideoPage({super.key, required this.record, required this.services});
  final ExportRecord record;
  final StudioServices services;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(record.title)),
        body: SafeArea(
            child: Column(children: [
          Expanded(child: videoPreviewBuilder(record.path)),
          Padding(padding: const EdgeInsets.all(14), child: VideoActions(record: record, services: services, showOpenProject: true, onDone: () => Navigator.pop(context))),
        ])),
      );
}
