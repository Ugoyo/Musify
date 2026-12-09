import 'package:flutter_test/flutter_test.dart';
import 'package:musify/utilities/wrapped_utils.dart';

Map<String, dynamic> song(
  String id,
  String artist, {
  required int plays,
  int seconds = 180,
}) => {
  'ytid': id,
  'title': 'Song $id',
  'artist': artist,
  'playCount': plays,
  'seconds': seconds,
};

Map<String, dynamic> month(
  int totalSeconds,
  List<Map<String, dynamic>> songs,
) => {
  'totalSeconds': totalSeconds,
  'songs': {for (final s in songs) s['ytid']: s},
};

void main() {
  test('builds the yearly Wrapped from Time Machine months', () {
    final summary = buildWrappedSummary({
      '2026-01': month(3000, [
        song('a', 'Alpha', plays: 4),
        song('b', 'Beta', plays: 5, seconds: 900),
      ]),
      '2026-02': month(6000, [
        song('a', 'alpha', plays: 3),
        song('c', 'Beta', plays: 1, seconds: 100),
      ]),
    }, 2026);

    expect(summary.totalSeconds, 9000);
    expect(summary.totalMinutes, 150);
    expect(summary.topMonth, 2);
    expect(summary.topSongs.map((s) => s.song['ytid']), ['a', 'b', 'c']);
    expect(summary.topSongs.first.plays, 7);
    // Artist names are merged case-insensitively; Alpha has 7 plays to 6.
    expect(summary.topArtists.map((a) => a.name), ['Alpha', 'Beta']);
    expect(summary.topSongByMonth[1]!.song['ytid'], 'b');
    expect(summary.topSongByMonth[2]!.song['ytid'], 'a');
    expect(summary.isEmpty, isFalse);
  });

  test('is empty without ranked songs', () {
    final summary = buildWrappedSummary({'2026-03': month(30, [])}, 2026);
    expect(summary.isEmpty, isTrue);
    expect(summary.topSongByMonth, isEmpty);
  });
}
