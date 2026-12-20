import '../music/music.dart';
import 'arrangement.dart';
import 'song_project.dart';
import 'engine.dart';
import 'seeded_random.dart';

/// Creates the backing-track arrangement itself: independent, editable note
/// events for drums, bass, harmony and a generated top-line phrase.
class GenrePatternGenerator {
  static const int _ticksPerQuarter = defaultTicksPerQuarter;
  static const _major = [0, 2, 4, 5, 7, 9, 11];
  static const _minor = [0, 2, 3, 5, 7, 8, 10];
  static const _blues = [0, 3, 5, 6, 7, 10];

  /// Builds a compact ascending chord voicing instead of stacking pitch
  /// classes in unrelated octaves (e.g. A3-C3-E3).
  static List<int> _chordVoicing(Chord chord, [List<int>? previousVoicing]) {
    final tones = chord.tones;
    if (tones.length < 2 || previousVoicing == null) {
      final result = <int>[];
      var previous = 47;
      for (final pitchClass in tones) {
        var midi = 48 + pitchClass;
        while (midi <= previous) {
          midi += 12;
        }
        result.add(midi);
        previous = midi;
      }
      return result;
    }

    List<int>? best;
    var bestScore = double.infinity;
    for (var inversion = 0; inversion < tones.length; inversion++) {
      final rotated = [...tones.skip(inversion), ...tones.take(inversion)];
      final base = <int>[];
      var previous = 47;
      for (final pitchClass in rotated) {
        var midi = 48 + pitchClass;
        while (midi <= previous) {
          midi += 12;
        }
        base.add(midi);
        previous = midi;
      }
      for (final octaveShift in [-12, 0, 12]) {
        final candidate = base.map((note) => note + octaveShift).toList();
        if (candidate.first < 48 || candidate.last > 84) continue;
        var score = 0.0;
        final sharedVoices = candidate.length < previousVoicing.length
            ? candidate.length
            : previousVoicing.length;
        for (var voice = 0; voice < sharedVoices; voice++) {
          score += (candidate[voice] - previousVoicing[voice]).abs();
        }
        score += (candidate.length - sharedVoices) * 5;
        if (score < bestScore) {
          bestScore = score;
          best = candidate;
        }
      }
    }
    return best ?? _chordVoicing(chord);
  }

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
    MusicalScale? keyScale,
    SectionGenerationProfile? profile,
    int seed = 0,
    Map<String, int> trackSeeds = const {},
  }) {
    if (chords.isEmpty || chords.length > 128) {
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
        name: 'Ударні',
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
    final compoundSixEight = meterDenominator == 8 && beatsPerBar == 6;
    final notes = <ArrangementNote>[];
    final eventNumbers = {for (final track in tracks) track.id: 0};
    final bassRandom = SeededRandom(trackSeeds['bass'] ?? seed).fork('bass');
    final harmonyRandom = SeededRandom(trackSeeds['harmony'] ?? seed)
        .fork('harmony');
    final percussionRandom = SeededRandom(
      trackSeeds['percussion'] ?? seed,
    ).fork('percussion');
    final melodyRandom = SeededRandom(trackSeeds['melody'] ?? seed)
        .fork('melody');
    final bassVariant = bassRandom.nextInt(4);
    final harmonyVariant = harmonyRandom.nextInt(4);
    final percussionVariant = percussionRandom.nextInt(4);

    final scale = style == BackingStyle.blues
        ? _blues
        : keyMode == MusicalMode.minor
        ? _minor
        : _major;
    final scaleRoot = keyRoot ?? chords.first.root;
    final keyPitchClasses = keyScale == null
        ? {for (final interval in scale) (scaleRoot + interval) % 12}
        : ScaleDefinition.pitchClasses(scaleRoot, keyScale).toSet();

    int fitMelodyToKey(int midi) {
      for (final offset in [0, -1, 1, -2, 2, -3, 3]) {
        final candidate = midi + offset;
        if (keyPitchClasses.contains(candidate % 12)) return candidate;
      }
      return midi;
    }

    final energy = (profile?.energy ?? 0.72).clamp(0.0, 1.0);
    final density = (profile?.density ?? 0.72).clamp(0.0, 1.0);
    final tension = (profile?.tension ?? 0.35).clamp(0.0, 1.0);
    final registerShift = profile?.registerShift ?? 0;
    int? previousMelodyMidi;
    List<int>? previousChordVoicing;

    void add({
      required String trackId,
      required int startTick,
      required int durationTicks,
      required int midi,
      required double velocity,
      bool force = false,
    }) {
      if (startTick < 0 || startTick >= loopEndTick || durationTicks <= 0) {
        return;
      }
      if (!force && density < .34 && startTick % beatTicks != 0) return;
      if (!force &&
          density < .52 &&
          trackId == 'melody' &&
          startTick % beatTicks != 0)
        return;
      final duration = startTick + durationTicks > loopEndTick
          ? loopEndTick - startTick
          : durationTicks;
      final sectionRegister = trackId == 'melody'
          ? registerShift + (tension * 3).round()
          : 0;
      final shiftedMidi = midi + sectionRegister;
      final finalMidi = trackId == 'melody'
          ? fitMelodyToKey(shiftedMidi)
          : shiftedMidi;
      final energyScale = .48 + energy * .52;
      final eventNumber = eventNumbers[trackId]!;
      eventNumbers[trackId] = eventNumber + 1;
      notes.add(
        ArrangementNote(
          id: '${trackId}_event_$eventNumber',
          trackId: trackId,
          startTick: startTick,
          durationTicks: duration,
          midi: finalMidi.clamp(0, 127).toInt(),
          velocity: (velocity * energyScale * (1 + tension * .12))
              .clamp(0.0, 1.0)
              .toDouble(),
        ),
      );
    }

    void addChordHit({
      required List<int> tones,
      required int tick,
      required int duration,
      required double velocity,
      required bool strum,
    }) {
      for (var voice = 0; voice < tones.length && voice < 4; voice++) {
        final toneIndex = (voice + harmonyVariant) % tones.length;
        add(
          trackId: 'harmony',
          startTick: tick + (strum ? voice * (beatTicks ~/ 48) : 0),
          durationTicks: duration,
          midi: tones[toneIndex],
          velocity: velocity * (voice == 0 ? 1 : .92),
        );
      }
    }

    for (var chordIndex = 0; chordIndex < chords.length; chordIndex++) {
      final chord = chords[chordIndex];
      final chordStart = chordIndex * barsPerChord * barTicks;
      final chordPitchClasses = chord.tones;
      final chordTones = _chordVoicing(chord, previousChordVoicing);
      previousChordVoicing = chordTones;
      final bassRoot = 36 + (chord.bass ?? chord.root);
      final bassFifth = 36 + (chord.root + 7) % 12;

      for (var bar = 0; bar < barsPerChord; bar++) {
        final barStart = chordStart + bar * barTicks;
        for (var beat = 0; beat < beatsPerBar; beat++) {
          final at = barStart + beat * beatTicks;
          final midpoint = beatsPerBar ~/ 2;
          final strong =
              beat == 0 ||
              (beatsPerBar == 4 && beat == 2) ||
              (compoundSixEight && beat == midpoint);

          // Bass movement follows the groove, not just a repeated root note.
          final bassOn = switch (style) {
            BackingStyle.ballad => beat == 0 || beat == midpoint,
            BackingStyle.blues => true,
            BackingStyle.rock => strong,
            BackingStyle.acoustic => beat == 0 || beat == midpoint,
          };
          if (bassOn) {
            final isRoot = beat == 0;
            final passing =
                style == BackingStyle.blues &&
                beatsPerBar == 4 &&
                bar == barsPerChord - 1 &&
                beat == beatsPerBar - 1 &&
                chordIndex < chords.length - 1;
            add(
              trackId: 'bass',
              startTick: at,
              durationTicks:
                  (beatTicks * (style == BackingStyle.ballad ? 1.65 : .78))
                      .round(),
              midi: passing
                  ? bassRoot - 1
                  : style == BackingStyle.blues
                  ? bassRoot + const [0, 7, 9, 10, 7, 10, 9][beat % 7]
                  : isRoot
                  ? bassRoot
                  : bassFifth + (bassVariant >= 2 ? 12 : 0),
              velocity: style == BackingStyle.rock
                  ? .86
                  : style == BackingStyle.blues
                  ? .72
                  : .64,
            );
          }

          // Harmony voicings use different attack density per genre.
          final harmonyOn = switch (style) {
            BackingStyle.acoustic => true,
            BackingStyle.rock => strong,
            BackingStyle.ballad => beat == 0 || beat == midpoint,
            BackingStyle.blues => beat == 0 || beat == midpoint,
          };
          if (harmonyOn) {
            addChordHit(
              tones: chordTones,
              tick: at,
              duration:
                  (beatTicks *
                          (style == BackingStyle.ballad
                              ? 1.65
                              : style == BackingStyle.rock
                              ? .68
                              : .72))
                      .round(),
              velocity: style == BackingStyle.rock ? .7 : .58,
              strum: style == BackingStyle.acoustic,
            );
          }

          // A seeded upper-octave response adds a second voice to selected
          // offbeats without changing the underlying chord or key.
          if (harmonyVariant == 0 &&
              beat.isOdd &&
              (style == BackingStyle.acoustic ||
                  style == BackingStyle.ballad)) {
            add(
              trackId: 'harmony',
              startTick: at + beatTicks ~/ 2,
              durationTicks: beatTicks ~/ 3,
              midi: chordTones.last + 12,
              velocity: .24,
            );
          }

          // Acoustic upstrokes and blues shuffle create movement between beats.
          if (style == BackingStyle.acoustic && meterDenominator == 4) {
            addChordHit(
              tones: chordTones,
              tick: at + beatTicks ~/ 2,
              duration: (beatTicks * .34).round(),
              velocity: .36,
              strum: true,
            );
          }
          if (style == BackingStyle.blues && meterDenominator == 4) {
            addChordHit(
              tones: chordTones,
              tick: at + beatTicks * 2 ~/ 3,
              duration: (beatTicks * .22).round(),
              velocity: .28,
              strum: false,
            );
          }

          // The top line uses chord tones, adjusted to the selected key where
          // possible. Blues uses its own minor-blues vocabulary.
          final melodyOn = switch (style) {
            BackingStyle.acoustic => beat.isEven || beatsPerBar <= 3,
            BackingStyle.rock => beat == 0 || beat.isEven,
            BackingStyle.ballad => beat == 0 || beat == midpoint,
            BackingStyle.blues => beat.isOdd,
          };
          final sparseMelodyAllows =
              profile?.melodicMotion != MelodicMotion.sparse ||
              (chordIndex + bar).isEven;
          if (melodyOn && sparseMelodyAllows) {
            final motion = profile?.melodicMotion ?? MelodicMotion.balanced;
            final sectionBar = chordIndex * barsPerChord + bar;
            final sectionLength = chords.length * barsPerChord;
            final phrasePosition = sectionBar / sectionLength;
            final phraseArc = motion == MelodicMotion.arch
                ? (phrasePosition <= .5
                      ? phrasePosition * 2
                      : (1 - phrasePosition) * 2)
                : 0.0;
            final direction = switch (motion) {
              MelodicMotion.ascending => 1,
              MelodicMotion.descending => -1,
              MelodicMotion.leaping => beat.isEven ? 1 : -1,
              MelodicMotion.balanced ||
              MelodicMotion.sparse ||
              MelodicMotion.arch => 0,
            };
            // Prefer chord tones that connect smoothly to the previous phrase note.
            final targetClass = melodyRandom.choose(chordPitchClasses);
            final registerTarget =
                68 +
                targetClass +
                (registerShift + (phraseArc * 4).round()) +
                (tension * 2).round();
            final candidates = <int>[
              for (var octave = 4; octave <= 6; octave++)
                for (final pitchClass in chordPitchClasses)
                  octave * 12 + pitchClass,
            ].where((pitch) => pitch >= 60 && pitch <= 84);
            var pitch = candidates.first;
            var bestScore = double.infinity;
            for (final candidate in candidates) {
              final targetDistance = (candidate - registerTarget).abs();
              final previousDistance = previousMelodyMidi == null
                  ? 0
                  : (candidate - previousMelodyMidi).abs();
              final directionPenalty =
                  previousMelodyMidi == null ||
                      direction == 0 ||
                      (candidate - previousMelodyMidi) * direction >= 0
                  ? 0
                  : 2.5;
              final leapPenalty =
                  previousMelodyMidi != null && previousDistance > 7
                  ? (previousDistance - 7) * 1.4
                  : 0.0;
              final score =
                  targetDistance +
                  previousDistance * .32 +
                  directionPenalty +
                  leapPenalty;
              if (score < bestScore) {
                bestScore = score;
                pitch = candidate;
              }
            }
            pitch = fitMelodyToKey(pitch);
            final melodyTick = at + (beatTicks * .08).round();
            if (previousMelodyMidi != null &&
                density > .68 &&
                (pitch - previousMelodyMidi).abs() >= 3 &&
                (style == BackingStyle.acoustic ||
                    style == BackingStyle.ballad)) {
              final passing = fitMelodyToKey(
                ((pitch + previousMelodyMidi) / 2).round(),
              );
              add(
                trackId: 'melody',
                startTick: melodyTick - (beatTicks * .24).round(),
                durationTicks: (beatTicks * .18).round(),
                midi: passing,
                velocity: .24,
              );
            }
            add(
              trackId: 'melody',
              startTick: melodyTick,
              durationTicks:
                  (beatTicks * (style == BackingStyle.ballad ? .76 : .46))
                      .round(),
              midi: pitch,
              velocity: style == BackingStyle.rock ? .62 : .46,
            );
            previousMelodyMidi = pitch;
          }

          // Drum pattern: a distinct backbeat, a compound-meter pulse and
          // regular subdivisions for hats. The six-eight kick is not doubled
          // with the snare on the middle group.
          final kick =
              (compoundSixEight
                  ? beat == 0
                  : beat == 0 || (beatsPerBar >= 4 && beat == midpoint)) ||
              (percussionVariant == 1 && beat == beatsPerBar - 1);
          final snare = compoundSixEight
              ? beat == midpoint
              : beatsPerBar >= 4
              ? beat == 1 || beat == beatsPerBar - 1
              : beatsPerBar == 3 && beat == 2;
          final percussionOn =
              style != BackingStyle.ballad ||
              beat == 0 ||
              beat.isEven ||
              (compoundSixEight && beat == midpoint);
          if (percussionOn) {
            if (kick) {
              add(
                trackId: 'percussion',
                startTick: at,
                durationTicks: 180,
                midi: 36,
                velocity: style == BackingStyle.rock ? .92 : .72,
              );
            }
            if (snare) {
              add(
                trackId: 'percussion',
                startTick: at,
                durationTicks: 150,
                midi: 38,
                velocity: style == BackingStyle.rock ? .78 : .56,
              );
            }

            final hatOn = style == BackingStyle.blues
                ? true
                : style == BackingStyle.ballad
                ? beat.isEven || compoundSixEight
                : true;
            if (hatOn) {
              final openHat =
                  style == BackingStyle.rock && beat == beatsPerBar - 1;
              add(
                trackId: 'percussion',
                startTick: at,
                durationTicks: openHat ? 180 : 72,
                midi: openHat ? 46 : 42,
                velocity: style == BackingStyle.ballad ? .2 : .34,
              );
            }

            // A crash marks the beginning of the first generated section.
            if (chordIndex == 0 && bar == 0 && beat == 0) {
              add(
                trackId: 'percussion',
                startTick: at,
                durationTicks: 600,
                midi: 49,
                velocity: style == BackingStyle.rock ? .68 : .48,
              );
            }

            // Short tom pickup into each new chord after the first one.
            if (style != BackingStyle.ballad &&
                bar == barsPerChord - 1 &&
                beat == beatsPerBar - 1 &&
                chordIndex < chords.length - 1) {
              add(
                trackId: 'percussion',
                startTick: at,
                durationTicks: 150,
                midi: style == BackingStyle.rock ? 47 : 45,
                velocity: style == BackingStyle.rock ? .42 : .28,
              );
            }
            if (meterDenominator == 4 &&
                (style == BackingStyle.acoustic ||
                    style == BackingStyle.rock)) {
              add(
                trackId: 'percussion',
                startTick: at + beatTicks ~/ 2,
                durationTicks: 54,
                midi: 42,
                velocity: style == BackingStyle.rock ? .26 : .2,
              );
            }
            if (style == BackingStyle.blues && meterDenominator == 4) {
              add(
                trackId: 'percussion',
                startTick: at + beatTicks * 2 ~/ 3,
                durationTicks: 54,
                midi: 42,
                velocity: .25,
              );
            }
            if (percussionVariant == 2 &&
                meterDenominator == 4 &&
                beat == beatsPerBar - 1 &&
                chordIndex < chords.length - 1) {
              add(
                trackId: 'percussion',
                startTick: at + beatTicks ~/ 2,
                durationTicks: 120,
                midi: 50,
                velocity: .3,
              );
            }
            if (percussionVariant == 3 && meterDenominator == 4 && beat == 0) {
              add(
                trackId: 'percussion',
                startTick: at + beatTicks ~/ 2,
                durationTicks: 54,
                midi: 44,
                velocity: .2,
              );
            }
          }
        }
      }

      // Place the chromatic pickup explicitly before the next chord boundary.
      if (bassVariant >= 2 &&
          meterDenominator == 4 &&
          chordIndex < chords.length - 1) {
        final nextBassRoot =
            36 + (chords[chordIndex + 1].bass ?? chords[chordIndex + 1].root);
        final approach = nextBassRoot > bassRoot
            ? nextBassRoot - 1
            : nextBassRoot + 1;
        final pickupTick = chordStart + barsPerChord * barTicks - beatTicks;
        final pickupDuration = (beatTicks * .42).round();
        // A pickup is a deliberate phrase event: it must survive sparse
        // density pruning just like a downbeat, so insert it explicitly.
        final eventNumber = eventNumbers['bass']!;
        eventNumbers['bass'] = eventNumber + 1;
        notes.add(
          ArrangementNote(
            id: 'bass_event_$eventNumber',
            trackId: 'bass',
            startTick: pickupTick,
            durationTicks: pickupDuration,
            midi: approach.clamp(0, 127),
            velocity: (.58 * (.48 + energy * .52) * (1 + tension * .12))
                .clamp(0.0, 1.0)
                .toDouble(),
          ),
        );
      }
    }

    notes.sort((a, b) {
      final byTick = a.startTick.compareTo(b.startTick);
      if (byTick != 0) return byTick;
      final byTrack = a.trackId.compareTo(b.trackId);
      return byTrack != 0 ? byTrack : a.id.compareTo(b.id);
    });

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
      sourceChords: chords.map((chord) => chord.label).toList(growable: false),
      generatorStyle: style.name,
      barsPerChord: barsPerChord,
      tracks: tracks,
      notes: notes,
    );
  }

  /// Regenerates one musical part while preserving every other track and its
  /// editable notes. A seed gives the replacement a repeatable variation.
  static MusicArrangement regenerateTrack({
    required MusicArrangement arrangement,
    required String trackId,
    int seed = 0,
    SectionGenerationProfile? profile,
  }) {
    if (!arrangement.tracks.any((track) => track.id == trackId)) {
      throw ArgumentError.value(trackId, 'trackId', 'Track does not exist.');
    }
    final chords = arrangement.sourceChords
        .map(Chord.parse)
        .whereType<Chord>()
        .toList(growable: false);
    if (chords.isEmpty) {
      throw ArgumentError('The arrangement has no source chord progression.');
    }
    final style = BackingStyle.values.firstWhere(
      (candidate) => candidate.name == arrangement.generatorStyle,
      orElse: () => BackingStyle.acoustic,
    );
    final generated = generate(
      id: arrangement.id,
      songId: arrangement.songId,
      name: arrangement.name,
      chords: chords,
      bpm: arrangement.bpm,
      beatsPerBar: arrangement.meterNumerator,
      meterDenominator: arrangement.meterDenominator,
      style: style,
      barsPerChord: arrangement.barsPerChord,
      keyRoot: arrangement.keyRoot,
      keyMode: arrangement.keyMode,
      profile: profile,
      seed: seed,
    );
    final replacement = generated.notes.where(
      (note) => note.trackId == trackId,
    );
    final notes =
        [
          ...arrangement.notes.where((note) => note.trackId != trackId),
          ...replacement,
        ]..sort((a, b) {
          final tick = a.startTick.compareTo(b.startTick);
          if (tick != 0) return tick;
          final track = a.trackId.compareTo(b.trackId);
          return track != 0 ? track : a.id.compareTo(b.id);
        });
    return arrangement.copyWith(notes: notes);
  }
}
