// Where to pick from. On iPhone, "audio" opens only the Apple Music/iTunes library and "image" only Photos,
// so users could not reach songs or pictures saved in the Files app (iCloud Drive, On My iPhone, Downloads…).
// iOS therefore asks first; Android's system picker already shows every location, so it goes straight there.
import 'dart:io' show Platform;
import 'package:flutter/material.dart';

enum PickKind { audio, images, media, video }

/// Returns `true` to pick from the Files app, `false` for the system library (Photos / Music), `null` if cancelled.
Future<bool?> chooseFromFiles(BuildContext context, PickKind kind) async {
  if (!Platform.isIOS) return false;
  final audio = kind == PickKind.audio;
  return showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          key: const Key('pickFromFiles'),
          leading: const Icon(Icons.folder_open),
          title: const Text('Files'),
          subtitle: Text(audio ? 'MP3, M4A, WAV… from iCloud Drive, On My iPhone, Downloads' : kind == PickKind.video ? 'Videos saved in the Files app' : 'Pictures and videos saved in the Files app'),
          onTap: () => Navigator.pop(c, true),
        ),
        ListTile(
          key: const Key('pickFromLibrary'),
          leading: Icon(audio ? Icons.library_music_outlined : Icons.photo_library_outlined),
          title: Text(audio ? 'Music library' : 'Photos'),
          subtitle: Text(audio ? 'Songs synced to the Music app (not Apple Music streaming)' : kind == PickKind.video ? 'Videos from your camera roll' : 'Your camera roll and albums'),
          onTap: () => Navigator.pop(c, false),
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
}
