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
/// Renders come out already compressed: measured on a real 1080x1920 photo lyric video, crf 26 + preset medium is
/// 21% smaller than the old faster/crf 23 at the same measured quality (SSIM 0.991, PSNR 47 dB, which looks the same
/// as a near-lossless reference). The bitrate ceiling keeps busy scenes in check: 3.5 Mbps for lyric videos,
/// 5 Mbps for the Video Editor (camera footage).
List<String> renderVideoCodecArgs({int maxKbps = 3500}) =>
    ['-c:v', 'libx264', '-preset', 'medium', '-crf', '26', '-maxrate', '${maxKbps}k', '-bufsize', '${maxKbps * 2}k', '-pix_fmt', 'yuv420p'];

/// 128 kbps AAC: transparent for songs on phone speakers and headphones.
List<String> renderAudioCodecArgs() => ['-c:a', 'aac', '-b:a', '128k'];
