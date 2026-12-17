import '../music/music.dart';
import 'arrangement.dart';
import 'engine.dart';

/// Builds editable musical events on the shared tick timeline.
/// No audio buffer or WAV file is rendered by this generator.
class GenrePatternGenerator {
  static const int _ticksPerQuarter = defaultTicksPerQuarter;

  static MusicArrangement generate({
    required String id,
    required String songId,
    required String name,
    required List<Chord> chords,
    required int bpm,
    required int beatsPerBar,
    int meterDenominator = 4,
    required BackingStyle style,
    int barsPerChord = 2,
    int? keyRoot,
    MusicalMode? keyMode,
  }) {
    if (chords.isEmpty || chords.length > 12) {
      throw ArgumentError.value(chords.length, 'chords');
    }
    if (bpm < 30 || bpm > 300) {
      throw ArgumentError.value(bpm, 'bpm');
    }
    if (beatsPerBar < 3 || beatsPerBar > 7) {
      throw ArgumentError.value(beatsPerBar, 'beatsPerBar');
    }
    if (!const [2, 4, 8, 16].contains(meterDenominator)) {
      throw ArgumentError.value(meterDenominator, 'meterDenominator');
    }
    if (barsPerChord < 1 || barsPerChord > 8) {
      throw ArgumentError.value(barsPerChord, 'barsPerChord');
    }
    if ((keyRoot == null) != (keyMode == null) ||
        (keyRoot != null && (keyRoot < 0 || keyRoot > 11))) {
      throw ArgumentError('Key root and mode must be supplied together.');
    }

    const tracks = [
      ArrangementTrack(
        id: 'percussion',
        name: 'Перкусія',
        kind: ArrangementTrackKind.percussion,
      ),
      ArrangementTrack(
        id: 'bass',
        name: 'Бас',
        kind: ArrangementTrackKind.bass,
      ),
      ArrangementTrack(
        id: 'harmony',
        name: 'Гармонія',
        kind: ArrangementTrackKind.chords,
      ),
      ArrangementTrack(
        id: 'melody',
        name: 'Мелодія',
        kind: ArrangementTrackKind.melody,
      ),
    ];

    final beatTicks = _ticksPerQuarter * 4 ~/ meterDenominator;
    final barTicks = beatTicks * beatsPerBar;
    final loopEndTick = chords.length * barsPerChord * barTicks;
    final notes = <ArrangementNote>[];
    var eventNumber = 0;

    void add({
      required String trackId,
      required int startTick,
      required int durationTicks,
      required int midi,
      required double velocity,
    }) {
      if (startTick >= loopEndTick || durationTicks <= 0) return;
      final duration = (startTick + durationTicks > loopEndTick)
          ? loopEndTick - startTick
          : durationTicks;
      notes.add(
        ArrangementNote(
          id: 'event_${eventNumber++}',
          trackId: trackId,
          startTick: startTick,
          durationTicks: duration,
          midi: midi.clamp(0, 127).toInt(),
          velocity: velocity.clamp(0.0, 1.0).toDouble(),
        ),
      );
    }

    for (var chordIndex = 0; chordIndex < chords.length; chordIndex++) {
      final chord = chords[chordIndex];
      final chordStart = chordIndex * barsPerChord * barTicks;
      final chordTones = chord.tones;
      final bassRoot = 36 + chord.root;
      final bassFifth = 36 + (chord.root + 7) % 12;

      for (var bar = 0; bar < barsPerChord; bar++) {
        final barStart = chordStart + bar * barTicks;
        for (var beat = 0; beat < beatsPerBar; beat++) {
          final at = barStart + beat * beatTicks;
          final midpoint = beatsPerBar ~/ 2;
          final strong =
              beat == 0 ||
              (beatsPerBar == 4 && beat == 2) ||
              (meterDenominator == 8 && beatsPerBar == 6 && beat == midpoint);

          final bassOn = switch (style) {
            BackingStyle.ballad => beat == 0 || beat == midpoint,
            BackingStyle.blues =>
              beat == 0 ||
                  beat == (meterDenominator == 8 ? midpoint : 2 % beatsPerBar),
            _ => strong,
          };
          if (bassOn) {
            add(
              trackId: 'bass',
              startTick: at,
              durationTicks: (beatTicks * .82).round(),
              midi: beat == 0 ? bassRoot : bassFifth,
              velocity: style == BackingStyle.rock ? .82 : .66,
            );
          }

          final harmonyOn = switch (style) {
            BackingStyle.acoustic => true,
            BackingStyle.rock => strong,
            BackingStyle.ballad => beat == 0 || beat == midpoint,
            BackingStyle.blues =>
              beat == 0 ||
                  beat == (meterDenominator == 8 ? midpoint : 2 % beatsPerBar),
          };
          if (harmonyOn) {
            for (
              var voice = 0;
              voice < chordTones.length && voice < 4;
              voice++
            ) {
              add(
                trackId: 'harmony',
                startTick:
                    at +
                    (style == BackingStyle.acoustic
                        ? voice * (beatTicks ~/ 32)
                        : 0),
                durationTicks:
                    (beatTicks * (style == BackingStyle.ballad ? 1.55 : .72))
                        .round(),
                midi: 48 + chordTones[voice],
                velocity: style == BackingStyle.rock ? .72 : .58,
              );
            }
          }

          final melodyOn = switch (style) {
            BackingStyle.acoustic => beat.isEven || beatsPerBar <= 3,
            BackingStyle.rock => beat == 0 || beat.isEven,
            BackingStyle.ballad => beat == 0 || beat == midpoint,
            BackingStyle.blues => beat.isOdd,
          };
          if (melodyOn) {
            final pitch = style == BackingStyle.blues
                ? 72 + chord.root + const [0, 3, 5, 6, 7, 10][(beat + bar) % 6]
                : 72 + chordTones[(beat + bar) % chordTones.length];
            add(
              trackId: 'melody',
              startTick: at + (beatTicks * .16).round(),
              durationTicks:
                  (beatTicks * (style == BackingStyle.ballad ? .7 : .42))
                      .round(),
              midi: pitch,
              velocity: style == BackingStyle.rock ? .7 : .48,
            );
          }

          final kick = beat == 0 || (beatsPerBar >= 4 && beat == midpoint);
          final snare = meterDenominator == 8 && beatsPerBar == 6
              ? beat == midpoint
              : beatsPerBar >= 4
              ? beat == 1 || beat == beatsPerBar - 1
              : beatsPerBar == 3 && beat == 2;
          final percussionOn =
              style != BackingStyle.ballad ||
              beat == 0 ||
              beat.isEven ||
              (meterDenominator == 8 && beat == midpoint);
          if (percussionOn) {
            if (kick) {
              add(
                trackId: 'percussion',
                startTick: at,
                durationTicks: 150,
                midi: 36,
                velocity: .82,
              );
            }
            if (snare) {
              add(
                trackId: 'percussion',
                startTick: at,
                durationTicks: 120,
                midi: 38,
                velocity: .62,
              );
            }
            if (style != BackingStyle.ballad || beat.isEven) {
              add(
                trackId: 'percussion',
                startTick: at,
                durationTicks: 72,
                midi: 42,
                velocity: style == BackingStyle.ballad ? .22 : .38,
              );
            }
          }
        }
      }
    }

    return MusicArrangement(
      id: id,
      songId: songId,
      name: name,
      bpm: bpm,
      meterNumerator: beatsPerBar,
      meterDenominator: meterDenominator,
      loopEndTick: loopEndTick,
      keyRoot: keyRoot,
      keyMode: keyMode,
      tracks: tracks,
      notes: notes,
    );
  }
}
