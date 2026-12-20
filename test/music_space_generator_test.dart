import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/music.dart';
import 'package:luna_studio/music_space/engine.dart';
import 'package:luna_studio/music_space/generator.dart';
import 'package:luna_studio/music_space/arrangement.dart';

void main() {
  group('GenrePatternGenerator', () {
    test('creates editable note events without rendering an audio buffer', () {
      final arrangement = GenrePatternGenerator.generate(
        id: 'arr_1',
        songId: 'song_1',
        name: 'Акустична версія',
        chords: [
          Chord.parse('Am')!,
          Chord.parse('F')!,
          Chord.parse('C')!,
          Chord.parse('G')!,
        ],
        bpm: 96,
        beatsPerBar: 4,
        style: BackingStyle.acoustic,
        barsPerChord: 1,
        keyRoot: 9,
        keyMode: MusicalMode.minor,
      );

      expect(arrangement.isValid, isTrue);
      expect(arrangement.songId, 'song_1');
      expect(arrangement.durationSeconds, closeTo(10, .001));
      expect(arrangement.keyRoot, 9);
      expect(arrangement.keyMode, MusicalMode.minor);
      expect(
        arrangement.tracks.map((track) => track.kind).toSet(),
        containsAll(ArrangementTrackKind.values.take(4)),
      );
      expect(arrangement.notes, isNotEmpty);
      final simultaneousTracks = arrangement.notes
          .where((note) => note.startTick == 0)
          .map((note) => note.trackId)
          .toSet();
      expect(
        simultaneousTracks,
        containsAll(['percussion', 'bass', 'harmony']),
      );
      expect(arrangement.notes.every((note) => note.startTick >= 0), isTrue);
      expect(
        arrangement.notes.every(
          (note) =>
              note.startTick + note.durationTicks <= arrangement.loopEndTick,
        ),
        isTrue,
      );
    });

    test(
      'stores source chords and creates a full General MIDI drum vocabulary',
      () {
        final arrangement = GenrePatternGenerator.generate(
          id: 'rock-kit',
          songId: 'preview',
          name: 'Rock kit',
          chords: [Chord.parse('Am')!, Chord.parse('F')!],
          bpm: 110,
          beatsPerBar: 4,
          style: BackingStyle.rock,
          barsPerChord: 1,
          keyRoot: 9,
          keyMode: MusicalMode.minor,
        );

        final drumNotes = arrangement.notes
            .where((note) => note.trackId == 'percussion')
            .map((note) => note.midi)
            .toSet();

        expect(arrangement.sourceChords, ['Am', 'F']);
        expect(arrangement.generatorStyle, 'rock');
        expect(arrangement.barsPerChord, 1);
        expect(drumNotes, containsAll([36, 38, 42, 46, 47, 49]));
      },
    );

    test('uses ascending chord voicings and honors slash-bass notes', () {
      final arrangement = GenrePatternGenerator.generate(
        id: 'voicing',
        songId: 'preview',
        name: 'Voicing',
        chords: [Chord.parse('Am/C')!],
        bpm: 100,
        beatsPerBar: 4,
        style: BackingStyle.rock,
        barsPerChord: 1,
        keyRoot: 9,
        keyMode: MusicalMode.minor,
      );
      final firstHarmony =
          arrangement.notes
              .where((note) => note.trackId == 'harmony' && note.startTick == 0)
              .map((note) => note.midi)
              .toList()
            ..sort();
      final firstBass = arrangement.notes.firstWhere(
        (note) => note.trackId == 'bass',
      );

      expect(firstHarmony, [57, 60, 64]);
      expect(firstBass.midi, 36);
    });

    test('voice-leads chord voicings across a progression', () {
      final arrangement = GenrePatternGenerator.generate(
        id: 'voice-led',
        songId: 'song',
        name: 'Voice-led chords',
        chords: [
          Chord.parse('C')!,
          Chord.parse('F')!,
          Chord.parse('G')!,
          Chord.parse('C')!,
        ],
        bpm: 100,
        beatsPerBar: 4,
        style: BackingStyle.rock,
        barsPerChord: 1,
      );
      List<int> voicingAt(int tick) =>
          arrangement.notes
              .where(
                (note) => note.trackId == 'harmony' && note.startTick == tick,
              )
              .map((note) => note.midi)
              .toList()
            ..sort();
      final voicings = [0, 1920, 3840, 5760].map(voicingAt).toList();

      expect(voicings.every((voicing) => voicing.length == 3), isTrue);
      for (var chord = 1; chord < voicings.length; chord++) {
        for (var voice = 0; voice < 3; voice++) {
          expect(
            (voicings[chord][voice] - voicings[chord - 1][voice]).abs(),
            lessThan(12),
          );
        }
      }
    });

    test(
      'adds a bass approach note into the next chord on selected grooves',
      () {
        final arrangement = GenrePatternGenerator.generate(
          id: 'bass-pickup',
          songId: 'song',
          name: 'Bass pickup',
          chords: [Chord.parse('Am')!, Chord.parse('F')!],
          bpm: 100,
          beatsPerBar: 4,
          style: BackingStyle.acoustic,
          barsPerChord: 1,
          seed: 2,
        );
        final pickup = arrangement.notes.firstWhere(
          (note) => note.trackId == 'bass' && note.startTick == 2880,
        );

        expect(pickup.midi, 42);
      },
    );

    test('keeps generated melodic phrases in key and a playable register', () {
      final arrangement = GenrePatternGenerator.generate(
        id: 'melodic-phrase',
        songId: 'song',
        name: 'Melodic phrase',
        chords: [
          Chord.parse('C')!,
          Chord.parse('Am')!,
          Chord.parse('F')!,
          Chord.parse('G')!,
        ],
        bpm: 96,
        beatsPerBar: 4,
        style: BackingStyle.acoustic,
        barsPerChord: 1,
        keyRoot: 0,
        keyMode: MusicalMode.major,
      );
      final melody = arrangement.notes
          .where((note) => note.trackId == 'melody')
          .toList();
      const cMajor = {0, 2, 4, 5, 7, 9, 11};

      expect(melody, isNotEmpty);
      expect(
        melody.every((note) => note.midi >= 60 && note.midi <= 84),
        isTrue,
      );
      expect(melody.every((note) => cMajor.contains(note.midi % 12)), isTrue);
      for (var index = 1; index < melody.length; index++) {
        expect(
          (melody[index].midi - melody[index - 1].midi).abs(),
          lessThanOrEqualTo(12),
        );
      }
    });

    test('supports compound 6/8 meter on the same quarter-note clock', () {
      final arrangement = GenrePatternGenerator.generate(
        id: 'compound',
        songId: 'song',
        name: '6/8',
        chords: [Chord.parse('Am')!],
        bpm: 120,
        beatsPerBar: 6,
        meterDenominator: 8,
        style: BackingStyle.ballad,
        barsPerChord: 2,
      );

      expect(arrangement.meterNumerator, 6);
      expect(arrangement.meterDenominator, 8);
      expect(arrangement.loopEndTick, 5760);
      expect(arrangement.durationSeconds, closeTo(3, .001));
      expect(
        arrangement.notes.any(
          (note) =>
              note.trackId == 'percussion' &&
              note.midi == 38 &&
              note.startTick == 1440,
        ),
        isTrue,
      );
      expect(arrangement.isValid, isTrue);
    });

    test('genre templates change note placement and density, not duration', () {
      final chords = [
        Chord.parse('Am')!,
        Chord.parse('F')!,
        Chord.parse('C')!,
        Chord.parse('G')!,
      ];
      MusicArrangement create(BackingStyle style) =>
          GenrePatternGenerator.generate(
            id: style.name,
            songId: 'song',
            name: style.name,
            chords: chords,
            bpm: 100,
            beatsPerBar: 5,
            style: style,
            barsPerChord: 1,
          );

      final acoustic = create(BackingStyle.acoustic);
      final rock = create(BackingStyle.rock);
      final ballad = create(BackingStyle.ballad);
      final blues = create(BackingStyle.blues);

      expect(acoustic.durationSeconds, rock.durationSeconds);
      expect(rock.durationSeconds, ballad.durationSeconds);
      expect(ballad.durationSeconds, blues.durationSeconds);
      expect(
        {
          acoustic.notes.length,
          rock.notes.length,
          ballad.notes.length,
          blues.notes.length,
        }.length,
        greaterThan(1),
      );
      expect(blues.notes.where((note) => note.trackId == 'melody'), isNotEmpty);
    });

    test('uses the selected key to shape the generated top line', () {
      final arrangement = GenrePatternGenerator.generate(
        id: 'key-aware',
        songId: 'song',
        name: 'Key aware',
        chords: [Chord.parse('F#dim')!],
        bpm: 100,
        beatsPerBar: 4,
        style: BackingStyle.acoustic,
        barsPerChord: 1,
        keyRoot: 0,
        keyMode: MusicalMode.major,
      );

      const cMajor = {0, 2, 4, 5, 7, 9, 11};
      final melody = arrangement.notes.where(
        (note) => note.trackId == 'melody',
      );
      expect(melody, isNotEmpty);
      expect(melody.every((note) => cMajor.contains(note.midi % 12)), isTrue);
    });

    test('adds acoustic upstrokes and a swung blues subdivision', () {
      final chord = [Chord.parse('Am')!];
      MusicArrangement create(BackingStyle style) =>
          GenrePatternGenerator.generate(
            id: style.name,
            songId: 'song',
            name: style.name,
            chords: chord,
            bpm: 100,
            beatsPerBar: 4,
            style: style,
            barsPerChord: 1,
          );

      final acoustic = create(BackingStyle.acoustic);
      final blues = create(BackingStyle.blues);
      expect(
        acoustic.notes.any(
          (note) => note.trackId == 'harmony' && note.startTick == 480,
        ),
        isTrue,
      );
      expect(
        blues.notes.any(
          (note) => note.trackId == 'percussion' && note.startTick == 640,
        ),
        isTrue,
      );
    });

    test('rejects incomplete key metadata and invalid generator settings', () {
      final chords = [Chord.parse('Am')!];
      expect(
        () => GenrePatternGenerator.generate(
          id: 'arr',
          songId: 'song',
          name: 'Bad key',
          chords: chords,
          bpm: 90,
          beatsPerBar: 4,
          style: BackingStyle.acoustic,
          keyRoot: 9,
        ),
        throwsArgumentError,
      );
      expect(
        () => GenrePatternGenerator.generate(
          id: 'arr',
          songId: 'song',
          name: 'Bad meter',
          chords: chords,
          bpm: 90,
          beatsPerBar: 2,
          style: BackingStyle.acoustic,
        ),
        throwsArgumentError,
      );
    });

    test('regenerates one track without changing other editable tracks', () {
      final initial = GenrePatternGenerator.generate(
        id: 'independent',
        songId: 'song',
        name: 'Independent parts',
        chords: [Chord.parse('Am')!, Chord.parse('F')!, Chord.parse('C')!],
        bpm: 104,
        beatsPerBar: 4,
        style: BackingStyle.acoustic,
        barsPerChord: 1,
        keyRoot: 9,
        keyMode: MusicalMode.minor,
        seed: 0,
      );
      final originalMelody = initial.notes
          .where((note) => note.trackId == 'melody')
          .toList();
      final updated = GenrePatternGenerator.regenerateTrack(
        arrangement: initial,
        trackId: 'bass',
        seed: 1,
      );
      expect(updated.isValid, isTrue);
      expect(
        updated.notes.where((note) => note.trackId == 'melody').toList(),
        originalMelody,
      );
      expect(
        updated.notes.where((note) => note.trackId == 'bass').toList(),
        isNotEmpty,
      );
    });

    test(
      'generation seed creates repeatable but distinct melodic and bass variations',
      () {
        MusicArrangement create(int seed) => GenrePatternGenerator.generate(
          id: 'seeded',
          songId: 'song',
          name: 'Seeded',
          chords: [Chord.parse('Am')!, Chord.parse('F')!, Chord.parse('C')!],
          bpm: 104,
          beatsPerBar: 4,
          style: BackingStyle.acoustic,
          barsPerChord: 1,
          keyRoot: 9,
          keyMode: MusicalMode.minor,
          seed: seed,
        );
        final first = create(0);
        final repeated = create(0);
        final variation = create(1);
        List<int> pitches(MusicArrangement arrangement, String track) =>
            arrangement.notes
                .where((note) => note.trackId == track)
                .map((note) => note.midi)
                .toList();
        expect(pitches(first, 'melody'), pitches(repeated, 'melody'));
        expect(pitches(first, 'bass'), pitches(repeated, 'bass'));
        expect(pitches(first, 'melody'), isNot(pitches(variation, 'melody')));
        expect(pitches(first, 'bass'), isNot(pitches(variation, 'bass')));
        expect(pitches(first, 'harmony'), isNot(pitches(variation, 'harmony')));
        expect(
          pitches(first, 'percussion'),
          isNot(pitches(variation, 'percussion')),
        );
      },
    );
    test('track seeds change only their own generated MIDI events', () {
      MusicArrangement create(int bassSeed) => GenrePatternGenerator.generate(
        id: 'isolated-seeds',
        songId: 'song',
        name: 'Independent tracks',
        chords: [Chord.parse('Am')!, Chord.parse('F')!, Chord.parse('C')!],
        bpm: 104,
        beatsPerBar: 4,
        style: BackingStyle.acoustic,
        barsPerChord: 1,
        keyRoot: 9,
        keyMode: MusicalMode.minor,
        seed: 99,
        trackSeeds: {
          'bass': bassSeed,
          'harmony': 22,
          'melody': 33,
          'percussion': 44,
        },
      );

      List<String> signature(MusicArrangement value, String trackId) =>
          value.notes
              .where((note) => note.trackId == trackId)
              .map(
                (note) =>
                    '${note.id}:${note.startTick}:${note.durationTicks}:${note.midi}:${note.velocity}',
              )
              .toList();

      final first = create(1);
      final bassReroll = create(2);
      expect(signature(first, 'bass'), isNot(signature(bassReroll, 'bass')));
      for (final trackId in ['harmony', 'melody', 'percussion']) {
        expect(signature(first, trackId), signature(bassReroll, trackId));
      }
    });

  });
}
