import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/listening_log_service.dart';
import 'package:musify/utilities/wrapped_utils.dart';

ListeningEvent play(
  String id,
  DateTime at, {
  int seconds = 180,
  String artist = 'Artist',
}) => ListeningEvent(
  songId: id,
  title: 'Song $id',
  artist: artist,
  playedAt: at,
  seconds: seconds,
);

void main() {
  group('buildWrappedSummary', () {
    test('ranks songs and artists by plays, then listening time', () {
      final summary = buildWrappedSummary([
        play('a', DateTime(2026, 1, 3), artist: 'Alpha'),
        play('b', DateTime(2026, 1, 4), seconds: 300, artist: 'Beta'),
        play('a', DateTime(2026, 2, 5), artist: 'alpha'),
        play('c', DateTime(2026, 2, 6), seconds: 100, artist: 'Beta'),
        play('c', DateTime(2025, 12, 31), artist: 'Old'),
      ], 2026);

      expect(summary.plays, 4);
      expect(summary.totalSeconds, 180 + 300 + 180 + 100);
      expect(summary.uniqueSongs, 3);
      expect(summary.uniqueArtists, 2);
      expect(summary.topSongs.map((s) => s.song['ytid']), ['a', 'b', 'c']);
      expect(summary.topSongs.first.plays, 2);
      // Same play count: Beta wins on listening time, case is merged.
      expect(summary.topArtists.map((a) => a.name), ['Beta', 'Alpha']);
      expect(summary.topSongByMonth[1]!.song['ytid'], 'b');
      expect(summary.topSongByMonth[2]!.song['ytid'], 'a');
      expect(summary.topMonth, 1);
    });

    test('is empty without plays in the year', () {
      final summary = buildWrappedSummary([play('a', DateTime(2025, 6))], 2026);
      expect(summary.isEmpty, isTrue);
      expect(summary.topMonth, isNull);
    });
  });

  group('ListeningEvent', () {
    test('round-trips through its stored map and keeps the source', () {
      final event = ListeningEvent(
        songId: 'spotify:track:1',
        title: 'T',
        artist: 'A',
        playedAt: DateTime(2026, 3, 4, 5, 6),
        seconds: 42,
        source: 'spotify',
      );
      final restored = ListeningEvent.fromMap(event.toMap())!;
      expect(restored.key, event.key);
      expect(restored.source, 'spotify');
      expect(restored.seconds, 42);
      expect(ListeningEvent.fromMap({'id': 'x'}), isNull);
    });

    test('merging a bucket replaces a play written before it ended', () {
      final event = play('a', DateTime(2026, 3, 4), seconds: 30);
      final first = mergeListeningLogBucket(null, [event.toMap()]);
      event.seconds = 200;
      final merged = mergeListeningLogBucket(first, [
        event.toMap(),
        play('b', DateTime(2026, 3, 4, 1)).toMap(),
      ]);
      expect(merged, hasLength(2));
      expect(merged.first['s'], 200);
    });
  });

  group('ListeningLogService', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('musify_listening_log');
      Hive.init(dir.path);
      await Hive.openLazyBox(ListeningLogService.boxName);
    });

    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('logs plays per day and keeps a growing play up to date', () async {
      final service = ListeningLogService();
      final song = {'ytid': 'a', 'title': 'Song', 'artist': 'Artist'};
      final now = DateTime(2026, 12, 8, 10);

      service.startPlay(song, now: now, listened: const Duration(seconds: 30));
      await service.flush();
      service.addListenedTime(const Duration(seconds: 90));
      await service.flush();
      service
        ..endPlay()
        ..addListenedTime(const Duration(seconds: 999));

      final box = Hive.lazyBox(ListeningLogService.boxName);
      expect(box.keys, ['2026-12-08']);
      final plays = await service.playsIn(2026);
      expect(plays, hasLength(1));
      expect(plays.single.seconds, 120);
      expect(plays.single.playedAt, DateTime(2026, 12, 8, 9, 59, 30));
      expect(service.hasPlaysIn(2026), isTrue);
      expect(service.hasPlaysIn(2025), isFalse);

      await service.clear();
      expect(service.hasPlaysIn(2026), isFalse);
    });
  });
}
