// Video Editor data model + FFmpeg export graph (pure Dart; unit-tested).
import 'app_paths.dart';
import 'dart:math' as math;
import 'compress.dart';
import 'lyrics_format.dart' show newId;

const editorAspects = <String, (int, int, String)>{'9:16': (1080, 1920, 'Vertical · Reels/TikTok'), '16:9': (1920, 1080, 'Wide · YouTube'), '1:1': (1080, 1080, 'Square · Feed')};
const minClipMs = 300;

class EditorClip {
  EditorClip({String? id, required this.path, required this.kind, this.sourceMs = 0, this.inMs = 0, required this.outMs, this.hasAudio = true, this.muted = false, this.volume = 1, this.thumb})
      : id = id ?? newId();
  final String id;
  final String path;
  final String kind; // 'video' | 'image'
  int sourceMs; // full length of the source video (0 for photos)
  int inMs, outMs;
  bool hasAudio, muted;
  double volume;
  String? thumb;
  int get durMs => outMs - inMs;
  bool get isImage => kind == 'image';

  EditorClip copy({String? id}) => EditorClip(id: id ?? newId(), path: path, kind: kind, sourceMs: sourceMs, inMs: inMs, outMs: outMs, hasAudio: hasAudio, muted: muted, volume: volume, thumb: thumb);
  Map<String, dynamic> toJson() => {'id': id, 'path': path, 'kind': kind, 'sourceMs': sourceMs, 'inMs': inMs, 'outMs': outMs, 'hasAudio': hasAudio, 'muted': muted, 'volume': volume, 'thumb': thumb};
  factory EditorClip.fromJson(Map<String, dynamic> j) => EditorClip(
        id: j['id'] as String?,
        path: fixPath(j['path'] as String),
        kind: (j['kind'] ?? 'video') as String,
        sourceMs: (j['sourceMs'] as num?)?.toInt() ?? 0,
        inMs: (j['inMs'] as num?)?.toInt() ?? 0,
        outMs: (j['outMs'] as num?)?.toInt() ?? 4000,
        hasAudio: j['hasAudio'] != false,
        muted: j['muted'] == true,
        volume: (j['volume'] as num?)?.toDouble() ?? 1,
        thumb: fixPathOrNull(j['thumb'] as String?),
      );
}

class EditorProject {
  EditorProject({String? id, this.title = 'Untitled video', this.aspect = '9:16', List<EditorClip>? clips, this.musicPath, this.musicVolume = 0.8, DateTime? updatedAt})
      : id = id ?? newId(),
        clips = clips ?? [],
        updatedAt = updatedAt ?? DateTime.now();
  final String id;
  String title, aspect;
  List<EditorClip> clips;
  String? musicPath;
  double musicVolume;
  DateTime updatedAt;

  int get durationMs => clips.fold(0, (s, c) => s + c.durMs);
  (int, int) get size {
    final a = editorAspects[aspect] ?? editorAspects['9:16']!;
    return (a.$1, a.$2);
  }

  /// Start time of clip [i] on the timeline.
  int startOf(int i) => clips.take(i).fold(0, (s, c) => s + c.durMs);

  /// Splits clip [i] at [atMs] (time inside the source). Returns false if too close to an edge.
  bool split(int i, int atMs) {
    final c = clips[i];
    if (atMs - c.inMs < minClipMs || c.outMs - atMs < minClipMs) return false;
    final b = c.copy()..inMs = atMs;
    c.outMs = atMs;
    clips.insert(i + 1, b);
    return true;
  }

  void trim(int i, int inMs, int outMs) {
    final c = clips[i];
    if (c.isImage) {
      c.inMs = 0;
      c.outMs = math.max(minClipMs, outMs - inMs);
      return;
    }
    c.inMs = inMs.clamp(0, math.max(0, c.sourceMs - minClipMs));
    c.outMs = outMs.clamp(c.inMs + minClipMs, c.sourceMs > 0 ? c.sourceMs : outMs);
  }

  void move(int from, int to) {
    final c = clips.removeAt(from);
    clips.insert(to.clamp(0, clips.length), c);
  }

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'aspect': aspect, 'clips': clips.map((c) => c.toJson()).toList(), 'musicPath': musicPath, 'musicVolume': musicVolume, 'updatedAt': updatedAt.millisecondsSinceEpoch};
  factory EditorProject.fromJson(Map<String, dynamic> j) => EditorProject(
        id: j['id'] as String?,
        title: (j['title'] ?? 'Untitled video') as String,
        aspect: editorAspects.containsKey(j['aspect']) ? j['aspect'] as String : '9:16',
        clips: ((j['clips'] as List?) ?? []).map((e) => EditorClip.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        musicPath: fixPathOrNull(j['musicPath'] as String?),
        musicVolume: (j['musicVolume'] as num?)?.toDouble() ?? 0.8,
        updatedAt: DateTime.fromMillisecondsSinceEpoch((j['updatedAt'] as num?)?.toInt() ?? 0),
      );
}

String _s(int ms) => (ms / 1000).toStringAsFixed(3);

/// FFmpeg arguments that join all clips (trimmed, fitted to the frame with black bars, 30 fps) with their sound,
/// optionally mixed with a music track, into one MP4.
List<String> editorFfmpegArgs(EditorProject p, String output, {RenderQuality? quality}) {
  if (p.clips.isEmpty) throw ArgumentError('No clips');
  final (w, h) = p.size;
  final args = <String>['-y'];
  for (final c in p.clips) {
    if (c.isImage) {
      args.addAll(['-i', c.path]); // decoded once, repeated in memory below (phone photos are large)
    } else {
      args.addAll(['-ss', _s(c.inMs), '-t', _s(c.durMs), '-i', c.path]);
    }
  }
  final music = p.musicPath != null;
  if (music) args.addAll(['-i', p.musicPath!]);
  final g = StringBuffer(), cat = StringBuffer();
  for (var i = 0; i < p.clips.length; i++) {
    final c = p.clips[i];
    final repeat = c.isImage ? 'loop=loop=${(c.durMs * 30 / 1000).ceil()}:size=1:start=0,setpts=N/30/TB' : 'fps=30';
    g.write('[$i:v]scale=$w:$h:force_original_aspect_ratio=decrease,pad=$w:$h:(ow-iw)/2:(oh-ih)/2:color=black,setsar=1,format=yuv420p,$repeat,trim=duration=${_s(c.durMs)},setpts=PTS-STARTPTS[v$i];');
    if (!c.isImage && c.hasAudio && !c.muted && c.volume > 0) {
      g.write('[$i:a]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo,volume=${c.volume.toStringAsFixed(2)},atrim=duration=${_s(c.durMs)},asetpts=PTS-STARTPTS[a$i];');
    } else {
      g.write('aevalsrc=0:c=stereo:s=48000:d=${_s(c.durMs)},aformat=sample_fmts=fltp:channel_layouts=stereo[a$i];');
    }
    cat.write('[v$i][a$i]');
  }
  g.write('${cat}concat=n=${p.clips.length}:v=1:a=1[v][ca]');
  if (music) {
    final m = p.clips.length;
    g.write(';[$m:a]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo,volume=${p.musicVolume.toStringAsFixed(2)},atrim=duration=${_s(p.durationMs)}[mu];[ca][mu]amix=inputs=2:duration=first:dropout_transition=0:normalize=0[a]');
  } else {
    g.write(';[ca]anull[a]');
  }
  return [...args, '-filter_complex', g.toString(), '-map', '[v]', '-map', '[a]', '-t', _s(p.durationMs), '-r', '30', ...renderVideoCodecArgs(quality, true), ...renderAudioCodecArgs(quality), '-movflags', '+faststart', output];
}
