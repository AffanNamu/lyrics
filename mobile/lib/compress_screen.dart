// "Compress" sheet: pick a level, see the size before and after. Used from My Videos / the result sheet (a finished
// video) and from Home ("Compress a video" for any video on the phone). The smaller copy is added to My Videos.
import 'package:flutter/material.dart';
import 'compress.dart';
import 'library.dart';
import 'lyrics_format.dart' show newId;
import 'services.dart';

const _lime = Color(0xFFC8F36B);
const _panel = Color(0xFF141B27);

/// [source] is a My Videos entry (it can be deleted after compressing); for a picked phone video pass [path]/[title]
/// and [tempCopy] = true so the imported copy is removed afterwards.
Future<void> showCompressSheet(BuildContext context, StudioServices services, {ExportRecord? source, String? path, String? title, bool tempCopy = false}) =>
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        backgroundColor: _panel,
        builder: (c) => SafeArea(child: _CompressSheet(services: services, source: source, path: path ?? source!.path, title: title ?? source!.title, tempCopy: tempCopy)));

class _CompressSheet extends StatefulWidget {
  const _CompressSheet({required this.services, required this.source, required this.path, required this.title, required this.tempCopy});
  final StudioServices services;
  final ExportRecord? source;
  final String path, title;
  final bool tempCopy;
  @override
  State<_CompressSheet> createState() => _CompressSheetState();
}

class _CompressSheetState extends State<_CompressSheet> {
  CompressLevel level = compressLevels[1];
  int durationMs = 0, before = 0, after = 0;
  double? progress; // null = choosing
  String? error;
  ExportRecord? result;
  bool notSmaller = false;

  @override
  void initState() {
    super.initState();
    before = widget.services.fileSize(widget.path);
    durationMs = widget.source?.durationMs ?? 0;
    if (durationMs == 0) widget.services.probe(widget.path).then((i) => mounted ? setState(() => durationMs = i.durationMs) : null).catchError((_) {});
  }

  @override
  void dispose() {
    if (widget.tempCopy) widget.services.deleteFile(widget.path); // the imported copy of a phone video
    super.dispose();
  }

  Future<void> _go() async {
    setState(() {
      progress = 0;
      error = null;
    });
    try {
      final out = await widget.services.compressVideo(widget.path, level, onProgress: (f) => mounted ? setState(() => progress = f) : null);
      if (out == null) {
        notSmaller = true;
      } else {
        after = widget.services.fileSize(out);
        final s = widget.source;
        final rec = ExportRecord(
            id: newId(), path: out, title: '${widget.title} (compressed)', kind: s?.kind ?? 'compressed', projectId: s?.projectId, createdAt: DateTime.now(), durationMs: durationMs);
        await Library.instance.add(rec); // kept in My Videos even if this sheet is closed
        result = rec;
      }
    } catch (e) {
      error = '$e';
    } finally {
      if (mounted) setState(() => progress = null);
    }
  }

  void _toast(String s) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s), behavior: SnackBarBehavior.floating));

  @override
  Widget build(BuildContext context) {
    final working = progress != null;
    final children = <Widget>[
      const Text('Compress video', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
      const SizedBox(height: 4),
      Text('${widget.title}${before > 0 ? ' · ${fmtBytes(before)}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 12)),
      const SizedBox(height: 12),
    ];
    if (result != null) {
      final pct = before > 0 ? ((1 - after / before) * 100).round() : 0;
      children.addAll([
        Container(
          key: const Key('compressResult'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: _lime.withValues(alpha: .1), borderRadius: BorderRadius.circular(14), border: Border.all(color: _lime.withValues(alpha: .4))),
          child: Column(children: [
            Text('${fmtBytes(before)}  →  ${fmtBytes(after)}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text('$pct% smaller · saved in My Videos', style: const TextStyle(color: _lime)),
          ]),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          FilledButton.icon(
              key: const Key('saveCompressed'),
              style: FilledButton.styleFrom(backgroundColor: _lime, foregroundColor: Colors.black),
              onPressed: () async {
                final where = await widget.services.saveVideo(result!.path, '${result!.title}.mp4');
                if (where != null) {
                  await Library.instance.markSaved(result!, where);
                  _toast('Saved to your phone');
                }
              },
              icon: const Icon(Icons.download),
              label: const Text('Save to phone')),
          OutlinedButton.icon(onPressed: () => widget.services.share(result!.path, result!.title), icon: const Icon(Icons.share), label: const Text('Share')),
          if (widget.source != null && Library.instance.videos.contains(widget.source))
            OutlinedButton.icon(
                key: const Key('deleteOriginal'),
                onPressed: () async {
                  await Library.instance.remove(widget.source!);
                  if (mounted) setState(() {});
                  _toast('Original deleted — the compressed copy is kept');
                },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete the big original')),
        ]),
      ]);
    } else if (notSmaller) {
      children.add(const Padding(
          padding: EdgeInsets.symmetric(vertical: 10),
          child: Text('This video is already well compressed — a smaller copy would not save space, so nothing was changed. Try a smaller level.',
              key: Key('alreadySmall'), textAlign: TextAlign.center)));
    } else if (working) {
      children.addAll([
        LinearProgressIndicator(value: progress, color: _lime, minHeight: 8, borderRadius: BorderRadius.circular(4)),
        const SizedBox(height: 8),
        Text('Compressing… ${(progress! * 100).round()}% — keep the app open', style: const TextStyle(color: Colors.white60)),
      ]);
    } else {
      for (final l in compressLevels) {
        children.add(RadioListTile<CompressLevel>(
          key: Key('level-${l.id}'),
          value: l,
          groupValue: level,
          onChanged: (v) => setState(() => level = v!),
          activeColor: _lime,
          contentPadding: EdgeInsets.zero,
          title: Text(l.name + (l.id == 'balanced' ? '  ·  recommended' : ''), style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(l.note + (durationMs > 0 ? '  ·  about ${fmtBytes(estimateCompressedBytes(l, durationMs, before))} or less' : '')),
        ));
      }
      if (error != null) children.add(Padding(padding: const EdgeInsets.only(top: 6), child: Text('Compression failed: $error', style: const TextStyle(color: Colors.redAccent))));
    }
    children.addAll([
      const SizedBox(height: 12),
      // Wraps instead of overflowing on small screens / large text.
      Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 6, children: [
        if (!working)
          TextButton(key: const Key('compressClose'), onPressed: () => Navigator.pop(context), child: Text(result != null || notSmaller ? 'Done' : 'Cancel')),
        if (!working && result == null)
          FilledButton.icon(
              key: const Key('startCompress'),
              style: FilledButton.styleFrom(backgroundColor: _lime, foregroundColor: Colors.black),
              onPressed: notSmaller ? () => setState(() => notSmaller = false) : _go,
              icon: const Icon(Icons.compress),
              label: Text(notSmaller ? 'Choose another level' : 'Compress')),
      ]),
    ]);
    return Padding(padding: const EdgeInsets.all(18), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
  }
}
