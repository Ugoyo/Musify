// Fork-only CI helper (never part of the upstream PR): writes demo Musify
// plays for this year (Time Machine stats) and demo Spotify / Google Takeout
// / Deezer exports with made-up plays, for the screenshot job.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/utilities/data_export_archive.dart';
import 'package:musify/utilities/listening_history_import.dart';
import 'package:musify/utilities/listening_stats_utils.dart';

const songs = [
  ['4NRXx6U8ABQ', 'Blinding Lights', 'The Weeknd'],
  ['JGwWNGJdvx8', 'Shape of You', 'Ed Sheeran'],
  ['fJ9rUzIMcZQ', 'Bohemian Rhapsody', 'Queen'],
  ['2Vv-BfVoq4g', 'Perfect', 'Ed Sheeran'],
  ['OPf0YbXqDm0', 'Uptown Funk', 'Mark Ronson'],
  ['hT_nvWreIhg', 'Counting Stars', 'OneRepublic'],
  ['60ItHLz5WEA', 'Faded', 'Alan Walker'],
  ['YQHsXMglC9A', 'Hello', 'Adele'],
  ['kXYiU_JCYtU', 'Numb', 'Linkin Park'],
  ['nfWlot6h_JM', 'Shake It Off', 'Taylor Swift'],
];

/// Songs only played on other services in the demo exports.
const otherSongs = [
  ['Levitating', 'Dua Lipa'],
  ['As It Was', 'Harry Styles'],
  ['bad guy', 'Billie Eilish'],
  ['Get Lucky (Radio Edit)', 'Daft Punk'],
  ['Dance Monkey', 'Tones And I'],
];

void main() {
  test('seed', () async {
    final out = Platform.environment['SEED_OUT']!;
    final now = DateTime.now();
    final random = Random(now.year);
    DateTime randomDay(int year) => DateTime(
      year,
      1 + random.nextInt(now.month),
      1 + random.nextInt(min(28, now.day)),
      7 + random.nextInt(15),
      random.nextInt(60),
    );

    // Musify plays of this year, as Time Machine stores them.
    Directory('$out/app').createSync(recursive: true);
    Hive.init('$out/app');
    await Hive.openBox('settings');
    final user = await Hive.openBox('user');
    var stats = normalizeListeningStats(null, now);
    final musifyPlays = [
      for (var i = 0; i < 600; i++)
        (
          song:
              songs[min(
                random.nextInt(songs.length),
                random.nextInt(songs.length),
              )],
          at: randomDay(now.year),
          seconds: 150 + random.nextInt(120),
        ),
    ]..sort((a, b) => a.at.compareTo(b.at));
    for (final play in musifyPlays) {
      final listened = Duration(seconds: play.seconds);
      stats = applyListeningStatsDelta(
        stats,
        song: {
          'ytid': play.song[0],
          'title': play.song[1],
          'artist': play.song[2],
          'image': 'https://i.ytimg.com/vi/${play.song[0]}/hqdefault.jpg',
        },
        listenedDuration: listened,
        listenedAt: play.at,
        incrementPlayCount: true,
      );
    }
    await user.put(
      ListeningStatsService.storageKey,
      normalizeListeningStats(stats, now),
    );
    await Hive.close();

    // Demo exports: Spotify extended history over two years, YouTube Music
    // from Takeout and Deezer, zipped together.
    final spotify = [
      for (var i = 0; i < 700; i++)
        () {
          final song = random.nextBool()
              ? otherSongs[random.nextInt(otherSongs.length)]
              : songs[random.nextInt(songs.length)].sublist(1);
          final end = randomDay(now.year - random.nextInt(2)).toUtc();
          return {
            'ts': '${end.toIso8601String().split('.').first}Z',
            'platform': 'android',
            'ms_played': random.nextInt(8) == 0
                ? 5000
                : 120000 + random.nextInt(120000),
            'conn_country': 'ZZ',
            'ip_addr': '0.0.0.0',
            'master_metadata_track_name': song[0],
            'master_metadata_album_artist_name': song[1],
            'master_metadata_album_album_name': 'Album',
            'spotify_track_uri': 'spotify:track:demo$i',
          };
        }(),
    ];
    final takeout = [
      for (var i = 0; i < 150; i++)
        () {
          final song = songs[random.nextInt(songs.length)];
          return {
            'header': 'YouTube Music',
            'title': 'Watched ${song[1]}',
            'titleUrl': 'https://music.youtube.com/watch?v=${song[0]}',
            'subtitles': [
              {'name': '${song[2]} - Topic', 'url': 'https://example.com'},
            ],
            'time': randomDay(now.year).toUtc().toIso8601String(),
            'products': ['YouTube'],
          };
        }(),
    ];
    final deezer = StringBuffer(
      'Song Title,Artist,ISRC,Album Title,IP Address,Listening Time,'
      'Platform Name,Platform Model,Date\n',
    );
    for (var i = 0; i < 120; i++) {
      final song = otherSongs[random.nextInt(otherSongs.length)];
      final at = randomDay(now.year);
      deezer.writeln(
        '"${song[0]}",${song[1]},ZZ0000000000,Album,0.0.0.0,'
        '${60 + random.nextInt(180)},web,Browser,'
        '${at.toIso8601String().replaceFirst('T', ' ').split('.').first}',
      );
    }
    final files = {
      'Spotify Extended Streaming History/Streaming_History_Audio_0.json':
          jsonEncode(spotify),
      'Takeout/YouTube and YouTube Music/history/watch-history.json':
          jsonEncode(takeout),
      'deezer/listening_history.csv': deezer.toString(),
    };
    final archive = Archive();
    for (final entry in files.entries) {
      archive.add(ArchiveFile.string(entry.key, entry.value));
    }
    File('$out/musify-demo-exports.zip')
        .writeAsBytesSync(ZipEncoder().encodeBytes(archive));

    // The same exports already imported, in case the system file picker
    // can't be driven.
    final imported = Directory('$out/imported')..createSync();
    for (final file in Directory('$out/app').listSync().whereType<File>()) {
      file.copySync('${imported.path}/${file.uri.pathSegments.last}');
    }
    Hive.init(imported.path);
    await Hive.openBox('settings');
    await Hive.openBox('user');
    final found = readListeningHistory(
      DataExportArchive.fromBytes({
        for (final entry in files.entries) entry.key: utf8.encode(entry.value),
      }),
    );
    final service = ListeningStatsService();
    for (final MapEntry(key: source, value: plays)
        in found.playsBySource.entries) {
      await service.saveImportedMonths(
        source,
        importedListeningMonths(plays, service.year),
      );
    }
    await Hive.close();
  });
}
