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

import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/utilities/wrapped_utils.dart';

final listeningLogService = ListeningLogService();

/// Keeps one entry per qualified play, which the yearly Wrapped is built from.
///
/// Plays live in their own lazy box, one key per local day, so a write only
/// touches that day's plays and nothing is held in memory between Wrapped
/// views. Like the listening stats, plays are kept in memory and written at
/// playback checkpoints through [flush].
class ListeningLogService {
  static const boxName = 'listeningLog';

  final List<ListeningEvent> _pending = [];
  ListeningEvent? _currentPlay;
  Future<void> _writes = Future.value();

  /// Logs a play that just qualified, which started [listened] ago.
  void startPlay(
    Map song, {
    required DateTime now,
    required Duration listened,
  }) {
    final songId = song['ytid']?.toString();
    if (songId == null || songId.isEmpty) return;

    final image = song['lowResImage'] ?? song['image'];
    final play = ListeningEvent(
      songId: songId,
      title: song['title']?.toString() ?? '',
      artist: song['artist']?.toString() ?? '',
      playedAt: now.subtract(listened),
      seconds: listened.inSeconds,
      image: image is String && image.startsWith('http') ? image : null,
    );
    _currentPlay = play;
    _pending.add(play);
  }

  /// Adds listening time to the play started by [startPlay].
  void addListenedTime(Duration listened) {
    final play = _currentPlay;
    if (play == null) return;

    play.seconds += listened.inSeconds;
    // A play already written keeps being rewritten until it ends.
    if (!_pending.contains(play)) _pending.add(play);
  }

  void endPlay() => _currentPlay = null;

  bool hasPlaysIn(int year) {
    if (_pending.any((play) => play.playedAt.year == year)) return true;
    if (!Hive.isBoxOpen(boxName)) return false;

    final prefix = '$year-';
    return Hive.lazyBox(boxName).keys
        .any((key) => key.toString().startsWith(prefix));
  }

  Future<List<ListeningEvent>> playsIn(int year) async {
    await flush();
    if (!Hive.isBoxOpen(boxName)) return [..._pending];

    final box = Hive.lazyBox(boxName);
    final prefix = '$year-';
    final plays = <ListeningEvent>[];
    for (final key in box.keys.where((k) => k.toString().startsWith(prefix))) {
      final bucket = await box.get(key);
      if (bucket is! List) continue;
      plays.addAll(bucket.map(ListeningEvent.fromMap).nonNulls);
    }
    return plays;
  }

  /// Writes pending plays. Writes run one after another so two checkpoints
  /// can't overwrite each other's day bucket.
  Future<void> flush() => _writes = _writes.then((_) => _writePending());

  Future<void> clear() {
    _pending.clear();
    _currentPlay = null;
    return _writes = _writes.then((_) async {
      if (Hive.isBoxOpen(boxName)) await Hive.lazyBox(boxName).clear();
    });
  }

  Future<void> _writePending() async {
    if (_pending.isEmpty || !Hive.isBoxOpen(boxName)) return;

    final box = Hive.lazyBox(boxName);
    // Remember what was written: a play that grew meanwhile stays pending.
    final written = {for (final play in _pending) play: play.seconds};
    final byDay = <String, List<Map<String, dynamic>>>{};
    for (final play in written.keys) {
      byDay.putIfAbsent(play.dayKey, () => []).add(play.toMap());
    }

    try {
      for (final entry in byDay.entries) {
        final bucket = await box.get(entry.key);
        await box.put(entry.key, mergeListeningLogBucket(bucket, entry.value));
      }
      _pending.removeWhere((play) => written[play] == play.seconds);
    } catch (e, stackTrace) {
      logger.log(
        'Error writing listening log',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}
