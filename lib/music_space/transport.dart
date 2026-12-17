import 'dart:math' as math;

import 'arrangement.dart';

/// One note scheduled on the transport's absolute timeline.
class ScheduledArrangementNote {
  final ArrangementNote note;
  final int absoluteTick;

  const ScheduledArrangementNote(this.note, this.absoluteTick);
}

/// Converts between elapsed time and musical ticks without using frame time.
class MusicalClock {
  static int tickAt({
    required Duration elapsed,
    required int bpm,
    int ticksPerQuarter = defaultTicksPerQuarter,
  }) {
    if (bpm <= 0 || ticksPerQuarter <= 0) {
      throw ArgumentError('BPM and ticks per quarter must be positive.');
    }
    return elapsed.inMicroseconds *
        bpm *
        ticksPerQuarter ~/
        (60 * Duration.microsecondsPerSecond);
  }

  static Duration durationForTicks({
    required int ticks,
    required int bpm,
    int ticksPerQuarter = defaultTicksPerQuarter,
  }) {
    if (bpm <= 0 || ticksPerQuarter <= 0) {
      throw ArgumentError('BPM and ticks per quarter must be positive.');
    }
    final micros =
        ticks * 60 * Duration.microsecondsPerSecond / (bpm * ticksPerQuarter);
    return Duration(microseconds: micros.round());
  }
}

/// Deterministic event scheduler for a song arrangement.
///
/// A platform audio adapter can ask the transport for the events crossed by
/// each scheduling window, then dispatch them to instrument voices. The
/// scheduler itself has no Flutter frame or audio-plugin dependency.
class ArrangementTransport {
  final MusicArrangement arrangement;
  bool looping;
  bool isPlaying = false;
  int _localTick;
  int _absoluteTick = 0;

  ArrangementTransport(this.arrangement, {this.looping = true})
    : _localTick = arrangement.loopStartTick;

  int get localTick => _localTick;
  int get absoluteTick => _absoluteTick;

  void start() {
    if (!arrangement.isValid) {
      throw StateError('Cannot play an invalid arrangement.');
    }
    isPlaying = true;
  }

  void stop() {
    isPlaying = false;
  }

  /// Seeks to a musical tick inside the arrangement's loop range.
  void seek(int tick) {
    if (tick < arrangement.loopStartTick || tick >= arrangement.loopEndTick) {
      throw RangeError.range(
        tick,
        arrangement.loopStartTick,
        arrangement.loopEndTick - 1,
        'tick',
      );
    }
    _localTick = tick;
    _absoluteTick = tick;
  }

  /// Advances by musical ticks and returns every note crossed in this window.
  ///
  /// The end of a window is exclusive, so consecutive calls never dispatch
  /// the same event twice. Loop wrapping may return the same arrangement note
  /// again, but with a later [ScheduledArrangementNote.absoluteTick].
  List<ScheduledArrangementNote> advanceByTicks(int deltaTicks) {
    if (deltaTicks < 0) {
      throw ArgumentError.value(deltaTicks, 'deltaTicks');
    }
    if (!isPlaying || deltaTicks == 0) return const [];

    var remaining = deltaTicks;
    final dispatched = <ScheduledArrangementNote>[];
    while (remaining > 0 && isPlaying) {
      if (_localTick >= arrangement.loopEndTick) {
        if (!looping) {
          isPlaying = false;
          break;
        }
        _localTick = arrangement.loopStartTick;
      }

      final available = arrangement.loopEndTick - _localTick;
      final step = math.min(remaining, available);
      final windowEnd = _localTick + step;
      final events = arrangement.notes.where(
        (note) =>
            arrangement.isTrackAudible(note.trackId) &&
            note.startTick >= _localTick &&
            note.startTick < windowEnd,
      );
      for (final note in events) {
        dispatched.add(
          ScheduledArrangementNote(
            note,
            _absoluteTick + note.startTick - _localTick,
          ),
        );
      }

      _localTick = windowEnd;
      _absoluteTick += step;
      remaining -= step;

      if (_localTick == arrangement.loopEndTick && !looping) {
        isPlaying = false;
      }
    }

    dispatched.sort((a, b) {
      final byTick = a.absoluteTick.compareTo(b.absoluteTick);
      if (byTick != 0) return byTick;
      final byTrack = a.note.trackId.compareTo(b.note.trackId);
      return byTrack != 0 ? byTrack : a.note.id.compareTo(b.note.id);
    });
    return dispatched;
  }

  /// Returns events in a half-open musical-time window without changing state.
  List<ArrangementNote> eventsBetween(int startTick, int endTick) {
    if (startTick < arrangement.loopStartTick ||
        endTick > arrangement.loopEndTick ||
        endTick < startTick) {
      throw RangeError('Event window must stay inside the arrangement loop.');
    }
    final result = arrangement.notes
        .where(
          (note) => note.startTick >= startTick && note.startTick < endTick,
        )
        .toList();
    result.sort((a, b) {
      final byTick = a.startTick.compareTo(b.startTick);
      if (byTick != 0) return byTick;
      final byTrack = a.trackId.compareTo(b.trackId);
      return byTrack != 0 ? byTrack : a.id.compareTo(b.id);
    });
    return result;
  }
}
