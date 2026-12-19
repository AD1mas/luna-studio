import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:luna_studio/music/music.dart';
import 'package:luna_studio/music_space/arrangement.dart';
import 'package:luna_studio/music_space/generator.dart';
import 'package:luna_studio/music_space/engine.dart';
import 'package:luna_studio/music_space/piano_roll.dart';

void main() {
  testWidgets(
    'piano roll displays generated melody notes and opens note editor',
    (tester) async {
      final arrangement = GenrePatternGenerator.generate(
        id: 'piano-roll',
        songId: 'song',
        name: 'Piano roll',
        chords: [
          Chord.parse('C')!,
          Chord.parse('Am')!,
          Chord.parse('F')!,
          Chord.parse('G')!,
        ],
        bpm: 100,
        beatsPerBar: 4,
        style: BackingStyle.acoustic,
        barsPerChord: 1,
        keyRoot: 0,
        keyMode: MusicalMode.major,
      );
      final melody = arrangement.notes
          .where((note) => note.trackId == 'melody')
          .first;
      ArrangementNote? edited;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MelodyPianoRoll(
              arrangement: arrangement,
              onEdit: (note) => edited = note,
            ),
          ),
        ),
      );

      expect(find.text('MELODY · PIANO ROLL'), findsOneWidget);
      expect(
        find.text(
          '${arrangement.notes.where((note) => note.trackId == 'melody').length} нот',
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.byTooltip('Редагувати ${_nameForTest(melody.midi)}').first,
      );
      expect(edited?.id, melody.id);
    },
  );
}

String _nameForTest(int midi) {
  const names = [
    'C',
    'C♯',
    'D',
    'D♯',
    'E',
    'F',
    'F♯',
    'G',
    'G♯',
    'A',
    'A♯',
    'B',
  ];
  return '${names[midi % 12]}${midi ~/ 12 - 1}';
}
