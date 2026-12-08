/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

const wrappedTopLimit = 5;

/// Where a logged play comes from. Plays recorded by Musify use
/// [ListeningEvent.musifySource]; plays imported from other services can be
/// stored in the same log with their own source.
class ListeningEvent {
  ListeningEvent({
    required this.songId,
    required this.title,
    required this.artist,
    required this.playedAt,
    required this.seconds,
    this.image,
    this.source = musifySource,
  });

  static const musifySource = 'musify';

  /// Rebuilds an event from its stored map, or returns null if it is invalid.
  static ListeningEvent? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final songId = raw['id']?.toString() ?? '';
    final playedAt = raw['at'];
    if (songId.isEmpty || playedAt is! int) return null;

    final image = raw['img']?.toString();
    return ListeningEvent(
      songId: songId,
      title: raw['t']?.toString() ?? '',
      artist: raw['a']?.toString() ?? '',
      playedAt: DateTime.fromMillisecondsSinceEpoch(playedAt),
      seconds: raw['s'] is int ? raw['s'] as int : 0,
      image: image == null || image.isEmpty ? null : image,
      source: raw['src']?.toString() ?? musifySource,
    );
  }

  final String songId;
  final String title;
  final String artist;
  final DateTime playedAt;
  final String? image;
  final String source;

  /// Seconds listened during this play. Grows while the play goes on.
  int seconds;

  /// Identifies one play, so a play written before it ended is replaced
  /// instead of duplicated when it is written again.
  String get key => '${playedAt.millisecondsSinceEpoch}|$source|$songId';

  /// The log bucket (local day) this play is stored in.
  String get dayKey => listeningLogDayKey(playedAt);

  Map<String, dynamic> toMap() => {
    'id': songId,
    't': title,
    'a': artist,
    'at': playedAt.millisecondsSinceEpoch,
    's': seconds,
    if (image != null) 'img': image,
    if (source != musifySource) 'src': source,
  };

  /// A song map that the rest of the app (song bars, artwork, playback) can use.
  Map<String, dynamic> toSong() => {
    'ytid': songId,
    'title': title,
    'artist': artist,
    if (image != null) ...{
      'image': image,
      'lowResImage': image,
      'highResImage': image,
    },
  };
}

String listeningLogDayKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// Merges stored [plays] into [bucket], replacing plays with the same key.
List<Map<String, dynamic>> mergeListeningLogBucket(
  dynamic bucket,
  Iterable<Map<String, dynamic>> plays,
) {
  final merged = <String, Map<String, dynamic>>{};
  for (final raw in [if (bucket is List) ...bucket, ...plays]) {
    final event = ListeningEvent.fromMap(raw);
    if (event != null) merged[event.key] = event.toMap();
  }

  final list = merged.values.toList()
    ..sort((a, b) => (a['at'] as int).compareTo(b['at'] as int));
  return list;
}

class WrappedSongStat {
  WrappedSongStat(this.song);

  final Map<String, dynamic> song;
  int plays = 0;
  int seconds = 0;
}

class WrappedArtistStat {
  WrappedArtistStat(this.name);

  final String name;
  int plays = 0;
  int seconds = 0;
}

class WrappedSummary {
  const WrappedSummary({
    required this.year,
    required this.totalSeconds,
    required this.plays,
    required this.uniqueSongs,
    required this.uniqueArtists,
    required this.topSongs,
    required this.topArtists,
    required this.topSongByMonth,
    required this.topMonth,
  });

  final int year;
  final int totalSeconds;
  final int plays;
  final int uniqueSongs;
  final int uniqueArtists;
  final List<WrappedSongStat> topSongs;
  final List<WrappedArtistStat> topArtists;

  /// Month number (1-12) to that month's most played song.
  final Map<int, WrappedSongStat> topSongByMonth;

  /// Month number (1-12) with the most listening time, or null.
  final int? topMonth;

  int get totalMinutes => totalSeconds ~/ Duration.secondsPerMinute;

  bool get isEmpty => plays == 0;
}

/// Builds the yearly Wrapped from logged plays. Songs and artists are ranked
/// by play count, then listening time, as Spotify Wrapped does.
WrappedSummary buildWrappedSummary(
  Iterable<ListeningEvent> events,
  int year, {
  int limit = wrappedTopLimit,
}) {
  final songs = <String, WrappedSongStat>{};
  final artists = <String, WrappedArtistStat>{};
  final monthSongs = <int, Map<String, WrappedSongStat>>{};
  final monthSeconds = <int, int>{};
  var totalSeconds = 0;
  var plays = 0;

  void count(WrappedSongStat stat, ListeningEvent event) {
    stat
      ..plays += 1
      ..seconds += event.seconds;
  }

  for (final event in events) {
    if (event.playedAt.year != year) continue;
    plays++;
    totalSeconds += event.seconds;
    final month = event.playedAt.month;
    monthSeconds[month] = (monthSeconds[month] ?? 0) + event.seconds;

    count(
      songs.putIfAbsent(event.songId, () => WrappedSongStat(event.toSong())),
      event,
    );
    count(
      monthSongs
          .putIfAbsent(month, () => {})
          .putIfAbsent(event.songId, () => WrappedSongStat(event.toSong())),
      event,
    );

    final artist = event.artist.trim();
    if (artist.isNotEmpty) {
      artists.putIfAbsent(artist.toLowerCase(), () => WrappedArtistStat(artist))
        ..plays += 1
        ..seconds += event.seconds;
    }
  }

  int compare(int playsA, int secondsA, int playsB, int secondsB) {
    final byPlays = playsB.compareTo(playsA);
    return byPlays != 0 ? byPlays : secondsB.compareTo(secondsA);
  }

  List<WrappedSongStat> rankSongs(Iterable<WrappedSongStat> stats) =>
      stats.toList()
        ..sort((a, b) => compare(a.plays, a.seconds, b.plays, b.seconds));

  int? topMonth;
  for (final entry in monthSeconds.entries) {
    if (topMonth == null || entry.value > monthSeconds[topMonth]!) {
      topMonth = entry.key;
    }
  }

  return WrappedSummary(
    year: year,
    totalSeconds: totalSeconds,
    plays: plays,
    uniqueSongs: songs.length,
    uniqueArtists: artists.length,
    topSongs: rankSongs(songs.values).take(limit).toList(),
    topArtists:
        (artists.values.toList()
              ..sort((a, b) => compare(a.plays, a.seconds, b.plays, b.seconds)))
            .take(limit)
            .toList(),
    topSongByMonth: {
      for (final entry in monthSongs.entries)
        entry.key: rankSongs(entry.value.values).first,
    },
    topMonth: topMonth,
  );
}
