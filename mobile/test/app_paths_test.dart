import 'package:flutter_test/flutter_test.dart';
import 'package:lyrics_studio/app_paths.dart';
import 'package:lyrics_studio/project.dart';

void main() {
  const oldDocs = '/var/mobile/Containers/Data/Application/F90BD924-304E-4405-9D16-58B832702401/Documents';
  const newDocs = '/var/mobile/Containers/Data/Application/11111111-2222-3333-4444-555555555555/Documents';

  test('paths saved before an iPhone app update point to the new app folder', () {
    setDocumentsDir(newDocs);
    expect(fixPath('$oldDocs/images/m_1796156736850146.png'), '$newDocs/images/m_1796156736850146.png');
    expect(fixPath('$newDocs/audio/a.mp3'), '$newDocs/audio/a.mp3');
    expect(fixPath('/data/user/0/app/app_flutter/images/x.png'), '/data/user/0/app/app_flutter/images/x.png');
    expect(fixPath('/private/var/mobile/Containers/Shared/AppGroup/X/File Provider Storage/a.mp3'), '/private/var/mobile/Containers/Shared/AppGroup/X/File Provider Storage/a.mp3');
  });

  test('a loaded project has its song, background, photos and line pictures re-pointed', () {
    setDocumentsDir(newDocs);
    final p = Project.fromJson({
      'id': 'p', 'title': 't', 'schemaVersion': 2,
      'audioPath': '$oldDocs/audio/s.mp3',
      'backgroundImage': '$oldDocs/images/bg.png',
      'photos': ['$oldDocs/images/m_1.png'],
      'lines': [{'id': 'l1', 'text': 'hi', 'startMs': 0, 'endMs': 1000, 'image': '$oldDocs/images/line_l1.jpg'}],
    });
    expect(p.audioPath, '$newDocs/audio/s.mp3');
    expect(p.backgroundImage, '$newDocs/images/bg.png');
    expect(p.photos.single, '$newDocs/images/m_1.png');
    expect(p.lines.single.image, '$newDocs/images/line_l1.jpg');
  });
}
