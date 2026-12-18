import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:luna_studio/music_space/arrangement.dart';
import 'package:luna_studio/music_space/arrangement_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('persists event sequences and supports replace and delete', () async {
    final store = ArrangementStore();
    const first = MusicArrangement(
      id: 'saved_1',
      songId: 'preview',
      name: 'First take',
      bpm: 104,
      loopEndTick: 960,
      sourceChords: ['Am'],
      generatorStyle: 'acoustic',
      tracks: [
        ArrangementTrack(
          id: 'bass',
          name: 'Бас',
          kind: ArrangementTrackKind.bass,
        ),
      ],
      notes: [
        ArrangementNote(
          id: 'bass_1',
          trackId: 'bass',
          startTick: 0,
          durationTicks: 960,
          midi: 45,
        ),
      ],
    );

    await store.save(first);
    var saved = await store.loadAll();
    expect(saved, hasLength(1));
    expect(saved.single.notes.single.midi, 45);
    expect(saved.single.sourceChords, ['Am']);

    await store.save(first.copyWith(name: 'Second take', bpm: 120));
    saved = await store.loadAll();
    expect(saved, hasLength(1));
    expect(saved.single.name, 'Second take');
    expect(saved.single.bpm, 120);

    await store.delete(first.id);
    expect(await store.loadAll(), isEmpty);
  });
}
