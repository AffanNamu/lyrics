// "Video quality" choice before rendering (Standard / High / Best), remembered for next time.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'compress.dart';

const _lime = Color(0xFFC8F36B);
const _prefKey = 'renderQuality';

Future<String> loadRenderQuality() async {
  try {
    return renderQuality((await SharedPreferences.getInstance()).getString(_prefKey)).id;
  } catch (_) {
    return defaultRenderQuality;
  }
}

Future<void> saveRenderQuality(String id) async {
  try {
    await (await SharedPreferences.getInstance()).setString(_prefKey, id);
  } catch (_) {}
}

/// Three buttons with the chosen level's note underneath.
class QualityPicker extends StatelessWidget {
  const QualityPicker({super.key, required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final q = renderQuality(value);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Video quality', style: TextStyle(color: Colors.white60, fontSize: 12)),
      const SizedBox(height: 6),
      SegmentedButton<String>(
        key: const Key('qualityPicker'),
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(selectedBackgroundColor: _lime, selectedForegroundColor: Colors.black),
        segments: [for (final r in renderQualities) ButtonSegment(value: r.id, label: Text(r.name, key: Key('quality-${r.id}')))],
        selected: {q.id},
        onSelectionChanged: (s) {
          onChanged(s.first);
          saveRenderQuality(s.first);
        },
      ),
      const SizedBox(height: 4),
      Text(q.note, key: const Key('qualityNote'), style: const TextStyle(color: Colors.white54, fontSize: 11)),
    ]);
  }
}

/// Bottom sheet for the Video Editor: choose the quality, then export. Returns the chosen id, or null if cancelled.
Future<String?> showExportQualitySheet(BuildContext context) async {
  var value = await loadRenderQuality();
  if (!context.mounted) return null;
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Export video', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            QualityPicker(value: value, onChanged: (v) => set(() => value = v)),
            const SizedBox(height: 16),
            FilledButton.icon(
                key: const Key('startExport'),
                style: FilledButton.styleFrom(backgroundColor: _lime, foregroundColor: Colors.black, minimumSize: const Size.fromHeight(50)),
                onPressed: () => Navigator.pop(c, value),
                icon: const Icon(Icons.movie_creation),
                label: const Text('Export')),
          ]),
        ),
      ),
    ),
  );
}
