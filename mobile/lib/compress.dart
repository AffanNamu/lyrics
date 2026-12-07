// Video compressor (like dedicated compressor apps): re-encodes with H.264 at a capped quality level, optionally
// scaling down. Each level has a bitrate ceiling, so the result size is predictable; if the result is not smaller
// than the original, the original is kept. Fully offline (FFmpeg on the device).
import 'dart:math' as math;

class CompressLevel {
  const CompressLevel(this.id, this.name, this.note, {required this.shortSide, required this.crf, required this.maxKbps, required this.audioKbps, required this.preset});
  final String id, name, note;

  /// Shorter side of the frame (1080 = Full HD). Never upscaled.
  final int shortSide;
  final int crf, maxKbps, audioKbps;
  final String preset;
}

const compressLevels = <CompressLevel>[
  CompressLevel('high', 'High quality', 'Full HD · looks like the original', shortSide: 1080, crf: 23, maxKbps: 5000, audioKbps: 160, preset: 'faster'),
  CompressLevel('balanced', 'Balanced', '720p · best for most videos', shortSide: 720, crf: 25, maxKbps: 2500, audioKbps: 128, preset: 'medium'),
  CompressLevel('small', 'Small', '720p · WhatsApp, Telegram', shortSide: 720, crf: 28, maxKbps: 1400, audioKbps: 96, preset: 'medium'),
  CompressLevel('smallest', 'Smallest', '480p · status, slow internet', shortSide: 480, crf: 30, maxKbps: 700, audioKbps: 64, preset: 'medium'),
];

CompressLevel compressLevel(String id) => compressLevels.firstWhere((l) => l.id == id, orElse: () => compressLevels[1]);

/// FFmpeg arguments: fit the shorter side, at most 30 fps, capped-CRF H.264 + AAC, fast-start MP4.
List<String> compressArgs(String input, String output, CompressLevel l, {bool hasAudio = true}) {
  final s = l.shortSide;
  // Even dimensions (yuv420p) and no upscaling; works for portrait and landscape.
  final scale = "scale='if(gte(iw,ih),-2,min($s,trunc(iw/2)*2))':'if(gte(iw,ih),min($s,trunc(ih/2)*2),-2)'";
  return [
    '-y', '-i', input,
    '-map', '0:v:0', if (hasAudio) ...['-map', '0:a:0'],
    '-vf', "$scale,fps='min(30,source_fps)'",
    '-c:v', 'libx264', '-preset', l.preset, '-crf', '${l.crf}',
    '-maxrate', '${l.maxKbps}k', '-bufsize', '${l.maxKbps * 2}k', '-pix_fmt', 'yuv420p',
    if (hasAudio) ...['-c:a', 'aac', '-b:a', '${l.audioKbps}k', '-ac', '2'] else '-an',
    '-map_metadata', '-1', '-movflags', '+faststart', output,
  ];
}

/// Upper estimate of the result size in bytes (bitrate ceiling × length), never more than the original.
int estimateCompressedBytes(CompressLevel l, int durationMs, int originalBytes) {
  final est = ((l.maxKbps + l.audioKbps) * 1000 / 8 * durationMs / 1000 * 1.03).round();
  return originalBytes > 0 ? math.min(est, originalBytes) : est;
}

String fmtBytes(int b) => b >= 1000000000 ? '${(b / 1e9).toStringAsFixed(2)} GB' : b >= 1000000 ? '${(b / 1e6).toStringAsFixed(b >= 1e8 ? 0 : 1)} MB' : '${(b / 1e3).round()} KB';

/// Encoder settings for every render (lyric videos and the Video Editor): good quality, smaller files.
/// Render quality the user picks before exporting (remembered). All are H.264 "capped quality": the file is only as
/// big as the picture needs, never above the ceiling. Measured on a real 1080x1920 photo lyric video (per minute):
/// Standard 8.1 MB (SSIM 0.991), High 12.7 MB (0.995), Best 17 MB (0.996); the old single setting was 10.3 MB (0.992).
class RenderQuality {
  const RenderQuality(this.id, this.name, this.note, {required this.crf, required this.maxKbps, required this.audioKbps});
  final String id, name, note;
  final int crf, maxKbps, audioKbps;
}

const renderQualities = <RenderQuality>[
  RenderQuality('standard', 'Standard', 'Smaller file · WhatsApp, status', crf: 26, maxKbps: 3500, audioKbps: 128),
  RenderQuality('high', 'High', 'Recommended · sharp on any screen', crf: 21, maxKbps: 8000, audioKbps: 192),
  RenderQuality('best', 'Best', 'Maximum quality · biggest file', crf: 18, maxKbps: 14000, audioKbps: 256),
];
const defaultRenderQuality = 'high';
RenderQuality renderQuality(String? id) => renderQualities.firstWhere((q) => q.id == id, orElse: () => renderQualities[1]);

/// Encoder settings for renders (lyric videos and the Video Editor). Camera footage ([camera]) gets a 40% higher
/// ceiling because real video has more detail and motion than lyrics over photos.
List<String> renderVideoCodecArgs([RenderQuality? quality, bool camera = false]) {
  final q = quality ?? renderQuality(defaultRenderQuality), max = camera ? (q.maxKbps * 1.4).round() : q.maxKbps;
  return ['-c:v', 'libx264', '-preset', 'medium', '-crf', '${q.crf}', '-maxrate', '${max}k', '-bufsize', '${max * 2}k', '-pix_fmt', 'yuv420p'];
}

List<String> renderAudioCodecArgs([RenderQuality? quality]) => ['-c:a', 'aac', '-b:a', '${(quality ?? renderQuality(defaultRenderQuality)).audioKbps}k'];
