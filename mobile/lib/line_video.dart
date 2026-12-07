// Short video clips on lyric lines: the "choose which 5 seconds" sheet and the muted player used by the preview.
// The render does not use these widgets — it prepares each clip with FFmpeg (see stills.dart / services.dart) —
// but both follow LineImageWindow.clipPositionAt, so the preview and the export show the same moment of the clip.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'line_images.dart';
import 'sync.dart';

String _secs(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';

/// Builds the moving clip in the preview (replaced in widget tests, which cannot play video).
Widget Function(LineImageWindow w, int tMs) lineVideoLayerBuilder =
    (w, tMs) => LineVideoLayer(key: ValueKey('lineVideo-${w.lineId}-${w.path}'), window: w, tMs: tMs);

/// Builds the looping clip in the "choose 5 seconds" sheet (replaced in widget tests).
Widget Function(String path, int startMs, int lengthMs) clipPartPreviewBuilder =
    (path, startMs, lengthMs) => _ClipPartPreview(path: path, startMs: startMs, lengthMs: lengthMs);

/// The muted clip behind a lyric line, kept in step with the song's time [tMs].
class LineVideoLayer extends StatefulWidget {
  const LineVideoLayer({super.key, required this.window, required this.tMs});
  final LineImageWindow window;
  final int tMs;
  @override
  State<LineVideoLayer> createState() => _LineVideoLayerState();
}

class _LineVideoLayerState extends State<LineVideoLayer> {
  VideoPlayerController? c;
  Timer? idle;
  int? lastT;

  @override
  void initState() {
    super.initState();
    c = VideoPlayerController.file(File(widget.window.path), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true))
      ..setVolume(0)
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() {});
        _follow();
      }).catchError((_) {});
  }

  @override
  void didUpdateWidget(LineVideoLayer old) {
    super.didUpdateWidget(old);
    _follow();
  }

  /// Plays while the song time moves, pauses when it stops, and jumps back when the clip should loop.
  void _follow() {
    final v = c;
    if (v == null || !v.value.isInitialized) return;
    final want = widget.window.clipPositionAt(widget.tMs);
    final moving = lastT != null && widget.tMs != lastT;
    lastT = widget.tMs;
    if ((v.value.position.inMilliseconds - want).abs() > 250) v.seekTo(Duration(milliseconds: want));
    if (moving) {
      if (!v.value.isPlaying) v.play();
      idle?.cancel();
      idle = Timer(const Duration(milliseconds: 300), () => c?.pause());
    }
  }

  @override
  void dispose() {
    idle?.cancel();
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = c;
    if (v == null || !v.value.isInitialized) return const SizedBox();
    return FittedBox(
        fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v)));
  }
}

class _ClipPartPreview extends StatefulWidget {
  const _ClipPartPreview({required this.path, required this.startMs, required this.lengthMs});
  final String path;
  final int startMs, lengthMs;
  @override
  State<_ClipPartPreview> createState() => _ClipPartPreviewState();
}

class _ClipPartPreviewState extends State<_ClipPartPreview> {
  VideoPlayerController? c;
  Timer? loop;

  @override
  void initState() {
    super.initState();
    c = VideoPlayerController.file(File(widget.path))
      ..setVolume(0)
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() {});
        c!.seekTo(Duration(milliseconds: widget.startMs));
        c!.play();
      }).catchError((_) {});
    // Loops the chosen part so the user sees exactly what will be used.
    loop = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final v = c;
      if (v == null || !v.value.isInitialized) return;
      final pos = v.value.position.inMilliseconds;
      if (pos >= widget.startMs + widget.lengthMs || pos < widget.startMs - 300 || !v.value.isPlaying) {
        v.seekTo(Duration(milliseconds: widget.startMs));
        v.play();
      }
    });
  }

  @override
  void didUpdateWidget(_ClipPartPreview old) {
    super.didUpdateWidget(old);
    if (old.startMs != widget.startMs) c?.seekTo(Duration(milliseconds: widget.startMs));
  }

  @override
  void dispose() {
    loop?.cancel();
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = c;
    if (v == null || !v.value.isInitialized) return const Center(child: CircularProgressIndicator());
    return FittedBox(
        fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v)));
  }
}

/// For a clip longer than [maxLineVideoMs]: lets the user slide to the 5 seconds they want.
/// Returns the start of the chosen part, or null if cancelled.
Future<int?> chooseClipPart(BuildContext context, String path, int durationMs) {
  var start = 0;
  final maxStart = (durationMs - lineVideoPickMs).clamp(0, durationMs);
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Choose 5 seconds', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('This video is ${_secs(durationMs)} long. Line videos can be up to 5 seconds — slide to pick the part you want.',
                style: const TextStyle(color: Colors.white60)),
            const SizedBox(height: 12),
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(width: 150, height: 266, child: clipPartPreviewBuilder(path, start, lineVideoPickMs)),
              ),
            ),
            Slider(
              key: const Key('clipSlider'),
              value: start.toDouble(),
              max: maxStart.toDouble(),
              onChanged: (v) => set(() => start = (v / 100).round() * 100),
            ),
            Center(
                child: Text('${_secs(start)} – ${_secs(start + lineVideoPickMs)}',
                    key: const Key('clipRange'), style: const TextStyle(fontWeight: FontWeight.bold))),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel'))),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(key: const Key('useClipPart'), onPressed: () => Navigator.pop(c, start), child: const Text('Use this part'))),
            ]),
          ]),
        ),
      ),
    ),
  );
}
