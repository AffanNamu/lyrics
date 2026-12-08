// App shell: Home, Lyrics, Video Editor, My Videos.
import 'package:flutter/material.dart';
import 'editor_screen.dart';
import 'library.dart';
import 'main.dart';
import 'playback.dart';
import 'compress_screen.dart';
import 'pick_source.dart';
import 'render_log.dart';
import 'package:share_plus/share_plus.dart';
import 'services.dart';
import 'package:file_picker/file_picker.dart';
import 'videos_screen.dart';

const _lime = Color(0xFFC8F36B);
const _panel = Color(0xFF141B27);

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.playback, required this.services});
  final Playback Function() playback;
  final StudioServices services;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final app = AppController.instance;
  @override
  void initState() {
    super.initState();
    app.addListener(_changed);
    Library.instance.load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _lastRenderStopped());
  }

  /// If the phone closed the app in the middle of a render, say where it stopped and offer to send the diary.
  Future<void> _lastRenderStopped() async {
    final diary = await RenderLog.unfinished();
    if (diary == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('The last render did not finish'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('The phone closed the app while it was rendering. It stopped at:'),
            const SizedBox(height: 8),
            Text(RenderLog.lastStep(diary), key: const Key('renderStoppedAt'), style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            const Text('Please send this report to the LYRICS team so we can fix it.', style: TextStyle(color: Colors.white60)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close')),
          FilledButton.icon(
              key: const Key('shareRenderDiary'),
              onPressed: () async {
                await SharePlus.instance.share(ShareParams(text: diary, subject: 'LYRICS render report')).catchError((_) => ShareResult.unavailable);
                if (c.mounted) Navigator.pop(c);
              },
              icon: const Icon(Icons.ios_share),
              label: const Text('Send report')),
        ],
      ),
    );
    await RenderLog.clear();
  }

  @override
  void dispose() {
    app.removeListener(_changed);
    super.dispose();
  }

  void _changed() => mounted ? setState(() {}) : null;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: app.tab, children: [
          HomeScreen(services: widget.services),
          StudioHome(playback: widget.playback, services: widget.services),
          EditorHome(services: widget.services),
          VideosScreen(services: widget.services),
        ]),
        bottomNavigationBar: NavigationBar(selectedIndex: app.tab, onDestinationSelected: app.goTo, destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.lyrics_outlined), selectedIcon: Icon(Icons.lyrics), label: 'Lyrics'),
          NavigationDestination(icon: Icon(Icons.movie_edit), label: 'Editor'),
          NavigationDestination(icon: Icon(Icons.video_library_outlined), selectedIcon: Icon(Icons.video_library), label: 'My Videos'),
        ]),
      );
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.services});
  final StudioServices services;

  Future<void> _compressPhoneVideo(BuildContext context) async {
    final files = await chooseFromFiles(context, PickKind.video);
    if (files == null || !context.mounted) return;
    final path = await services.pickAndCopy(FileType.video, 'compress', 'source', fromFiles: files);
    if (path == null || !context.mounted) return;
    final name = path.split('/').last.replaceAll(RegExp(r'_\d+\.\w+$'), '');
    await showCompressSheet(context, services, path: path, title: name == 'source' ? 'Phone video' : name, tempCopy: true);
  }

  Widget _action(BuildContext c, {required Key key, required IconData icon, required String title, required String text, required VoidCallback onTap, Color color = _lime}) => Expanded(
      child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: color),
                const SizedBox(height: 10),
                Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                Text(text, style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ]))));

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(18), children: [
          const Row(children: [Icon(Icons.graphic_eq, color: _lime), SizedBox(width: 9), Text('LYRICS STUDIO', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2))]),
          const SizedBox(height: 18),
          const Text('Create something\nbeautiful today.', style: TextStyle(fontSize: 34, height: 1.05, fontWeight: FontWeight.w900, letterSpacing: -1.2)),
          const SizedBox(height: 8),
          const Text('Lyric videos and video editing on your phone — no account, no internet needed.', style: TextStyle(color: Colors.white60)),
          const SizedBox(height: 18),
          Row(children: [
            _action(context, key: const Key('homeLyrics'), icon: Icons.lyrics, title: 'Lyric video', text: 'Song + synced lyrics + animated look', onTap: () => AppController.instance.newLyricProject()),
            const SizedBox(width: 10),
            _action(context, key: const Key('homeEditor'), icon: Icons.movie_edit, title: 'Edit a video', text: 'Join, trim, photos, music', color: const Color(0xFF70E4E8), onTap: () => AppController.instance.goTo(2)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _action(context, key: const Key('homeCompress'), icon: Icons.compress, title: 'Compress a video', text: 'Make any video from your phone smaller (fewer MB) for WhatsApp, status and sharing',
                color: const Color(0xFFFFB86B), onTap: () => _compressPhoneVideo(context)),
          ]),
          const SizedBox(height: 24),
          const Text('START FROM A TEMPLATE', style: TextStyle(letterSpacing: 2, fontSize: 11, color: Colors.white60)),
          const SizedBox(height: 10),
          SizedBox(
              height: 210,
              child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: allThemes.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (c, i) {
                    final t = allThemes[i];
                    return GestureDetector(
                        key: Key('tpl-${t.id}'),
                        onTap: () => AppController.instance.newLyricProject(t.id),
                        child: SizedBox(
                            width: 120,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(width: 120, height: 160, child: ThemeMotion(theme: t))),
                              const SizedBox(height: 6),
                              Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                            ])));
                  })),
          const SizedBox(height: 18),
          ListenableBuilder(
              listenable: Library.instance,
              builder: (context, _) {
                final v = Library.instance.videos.take(3).toList();
                if (v.isEmpty) return const SizedBox();
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Text('RECENT VIDEOS', style: TextStyle(letterSpacing: 2, fontSize: 11, color: Colors.white60)),
                    const Spacer(),
                    TextButton(onPressed: () => AppController.instance.goTo(3), child: const Text('See all')),
                  ]),
                  for (final r in v)
                    Card(
                        color: _panel,
                        child: ListTile(
                            leading: const Icon(Icons.play_circle, color: _lime),
                            title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${fmtDur(r.durationMs)} · ${fmtDate(r.createdAt)}', style: const TextStyle(fontSize: 11)),
                            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VideoPage(record: r, services: services))))),
                ]);
              }),
        ])),
      );
}
