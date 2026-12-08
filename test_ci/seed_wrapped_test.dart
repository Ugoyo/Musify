// Fork-only CI helper (never part of the upstream PR): writes demo listening
// data (listeningLog + Time Machine stats) for the screenshot job.
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/listening_log_service.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/utilities/listening_stats_utils.dart';
import 'package:musify/utilities/wrapped_utils.dart';

const songs = [
  ['4NRXx6U8ABQ', 'Blinding Lights', 'The Weeknd'],
  ['JGwWNGJdvx8', 'Shape of You', 'Ed Sheeran'],
  ['fJ9rUzIMcZQ', 'Bohemian Rhapsody', 'Queen'],
  ['2Vv-BfVoq4g', 'Perfect', 'Ed Sheeran'],
  ['OPf0YbXqDm0', 'Uptown Funk', 'Mark Ronson'],
  ['hT_nvWreIhg', 'Counting Stars', 'OneRepublic'],
  ['60ItHLz5WEA', 'Faded', 'Alan Walker'],
  ['lp-EO5I60KA', 'Thinking Out Loud', 'Ed Sheeran'],
  ['YQHsXMglC9A', 'Hello', 'Adele'],
  ['kXYiU_JCYtU', 'Numb', 'Linkin Park'],
  ['nfWlot6h_JM', 'Shake It Off', 'Taylor Swift'],
  ['dQw4w9WgXcQ', 'Never Gonna Give You Up', 'Rick Astley'],
  ['kJQP7kiw5Fk', 'Despacito', 'Luis Fonsi'],
  ['CevxZvSJLk8', 'Roar', 'Katy Perry'],
  ['RgKAFK5djSk', 'See You Again', 'Wiz Khalifa'],
];

void main() {
  test('seed', () async {
    Hive.init(Platform.environment['SEED_OUT']!);
    final log = await Hive.openLazyBox(ListeningLogService.boxName);
    final user = await Hive.openBox('user');
    final now = DateTime.now();
    final random = Random(now.year);
    final byDay = <String, List<Map<String, dynamic>>>{};
    var stats = normalizeListeningStats(null, now);

    for (var month = 1; month <= now.month; month++) {
      // Each month favours a different song.
      final favourite = songs[(month * 7) % songs.length];
      final days = month == now.month ? now.day - 1 : 28;
      for (var day = 1; day <= days; day++) {
        final count = 4 + random.nextInt(8);
        for (var i = 0; i < count; i++) {
          final song = random.nextInt(4) == 0
              ? favourite
              : songs[min(
                  random.nextInt(songs.length),
                  random.nextInt(songs.length),
                )];
          final event = ListeningEvent(
            songId: song[0],
            title: song[1],
            artist: song[2],
            playedAt: DateTime(
              now.year,
              month,
              day,
              7 + random.nextInt(16),
              random.nextInt(60),
            ),
            seconds: 150 + random.nextInt(120),
            image: 'https://i.ytimg.com/vi/${song[0]}/hqdefault.jpg',
          );
          byDay.putIfAbsent(event.dayKey, () => []).add(event.toMap());
          final listened = Duration(seconds: event.seconds);
          stats = applyListeningTimeDelta(
            stats,
            listenedDuration: listened,
            listenedAt: event.playedAt,
          );
          stats = applyListeningStatsDelta(
            stats,
            song: event.toSong(),
            listenedDuration: listened,
            listenedAt: event.playedAt,
            incrementPlayCount: true,
            countTotalSeconds: false,
          );
        }
      }
    }

    for (final entry in byDay.entries) {
      await log.put(entry.key, mergeListeningLogBucket(null, entry.value));
    }
    await user.put(
      ListeningStatsService.storageKey,
      normalizeListeningStats(stats, now),
    );
    await Hive.close();
  });
}
