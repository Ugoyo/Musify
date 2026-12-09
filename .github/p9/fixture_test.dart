// Fork-only: writes a 10.6.x-style library (boxes in the documents folder)
// for the emulator scenario. Never part of the upstream PR.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';

const docs = '/data/user/0/com.gokadzev.musify.debug/app_flutter/Musify';

Map<String, dynamic> song(int i, String title, String artist) => {
  'id': i,
  'ytid': 'p9TestSong$i',
  'title': title,
  'artist': artist,
  'image': null,
  'lowResImage': null,
  'highResImage': null,
  'duration': 180 + i,
  'isLive': false,
};

void main() {
  test('write fixture', () async {
    final dir = Platform.environment['FIXTURE_DIR']!;
    Hive.init(dir);
    final liked = [
      song(1, 'Night Packets', 'Test Band'),
      song(2, 'Handshake', 'Test Band'),
      song(3, 'Old Library', 'Legacy Trio'),
      song(4, 'Still Here', 'Legacy Trio'),
      song(5, 'Documents Folder', 'Migration Choir'),
      song(6, 'Back Again', 'Migration Choir'),
    ];
    final user = await Hive.openBox('user');
    await user.putAll({
      'likedSongs': liked,
      'searchHistory': ['legacy query'],
    });
    await user.close();
    final offline = await Hive.openBox('userNoBackup');
    await offline.put('offlineSongs', [
      for (final s in liked.take(3))
        {
          ...s,
          'audioPath': '$docs/tracks/${s['ytid']}.m4a',
          'artworkPath': null,
        },
    ]);
    await offline.close();
  });
}
