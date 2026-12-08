// Photo slideshow for the live preview: same timing as the export (nature.dart slideshowGraph).
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'line_images.dart' show previewDecodeWidth;
import 'nature.dart';

class SlideshowLayer extends StatefulWidget {
  const SlideshowLayer({super.key, required this.photos, required this.tMs, required this.durationMs});
  final List<String> photos;

  /// Playback position; null = run on its own clock (style preview).
  final int? tMs;
  final int durationMs;
  @override
  State<SlideshowLayer> createState() => _SlideshowLayerState();
}

class _SlideshowLayerState extends State<SlideshowLayer> with SingleTickerProviderStateMixin {
  late final Ticker _t;
  int own = 0;
  @override
  void initState() {
    super.initState();
    _t = createTicker((d) {
      if (widget.tMs == null && mounted) setState(() => own = d.inMilliseconds);
    })
      ..start();
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  Widget _photo(int k, double progress) {
    final path = widget.photos[k % widget.photos.length];
    final dx = (k.isEven ? progress : 1 - progress) * 0.1 - 0.05;
    return Transform.scale(
        scale: 1.1,
        child: FractionalTranslation(
            translation: Offset(dx, 0),
            child: File(path).existsSync() ? Image.file(File(path), fit: BoxFit.cover, width: double.infinity, height: double.infinity, gaplessPlayback: true, cacheWidth: previewDecodeWidth) : const ColoredBox(color: Colors.black)));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.photos.isEmpty) return const SizedBox();
    final t = widget.tMs ?? own, seg = slideSegMs(widget.durationMs > 0 ? widget.durationMs : 180000, widget.photos.length);
    final k = t ~/ seg, local = t - k * seg;
    final progress = (seg + slideFadeMs) == 0 ? 0.0 : (local / (seg + slideFadeMs)).clamp(0.0, 1.0);
    final fade = k > 0 && local < slideFadeMs ? local / slideFadeMs : 1.0;
    return Stack(fit: StackFit.expand, children: [
      if (fade < 1) _photo(k - 1, ((local + seg) / (seg + slideFadeMs)).clamp(0.0, 1.0)),
      Opacity(opacity: fade, child: _photo(k, progress)),
    ]);
  }
}
