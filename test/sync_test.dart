import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/library/models.dart';
import 'package:luna_studio/library/vault.dart';
import 'package:luna_studio/sync/sync.dart';
import 'package:luna_studio/music/book.dart';

class Fake implements Transport {
  final db = <String, Remote>{};
  int writes = 0;
  bool failAfter = false;
  final tombstones = <String>{};
  @override
  Future<List<Remote>> fetch(String? id) async =>
      db.values.where((d) => id == null || id == d.id).toList();
  @override
  Future<Set<String>> deleted() async => {...tombstones};
  @override
  Future<Remote> push(String id, Song song, int expected, [bool trash = false]) async {
    if (tombstones.contains(id) || (db[id]?.rev ?? 0) != expected) throw StateError('race');
    writes++;
    final saved = db[id] = Remote(id, cloneSong(song), expected + 1, trash: trash);
    if (failAfter) throw StateError('lost acknowledgement');
    return saved;
  }
  @override
  Future<void> purge(String id, int expected) async {
    if (tombstones.contains(id)) return;
    if ((db[id]?.rev ?? 0) != expected) throw StateError('race');
    db.remove(id);
    tombstones.add(id);
  }
}

Future<Decision> noDialog(Song a, Song b) async =>
    throw StateError('unexpected dialog');
Song sample(String body) => Song('Song', body, 'private notes');
void main() {
  test('only one track, no hidden pull of other songs', () async {
    final a = Library()
      ..tracks.addAll([Track(sample('one')), Track(sample('two'))]);
    final f = Fake();
    await f.push('remote', sample('extra'), 0);
    await reconcile(a, f, noDialog, only: a.active.first);
    expect(f.writes, 2);
    expect(a.active.length, 2);
    expect(a.pending, 1);
  });
  test('missing remote stays local and blocks successful sync', () async {
    final a = Library();
    final f = Fake();
    await f.push('gone', sample('saved'), 0);
    await reconcile(a, f, noDialog);
    f.db.clear();
    expect((await reconcile(a, f, noDialog)).skipped, 1);
    expect(a.active.single.song.body, 'saved');
    expect(a.active.single.issue, isNotEmpty);
    expect(f.db, isEmpty);
  });
  test('guest import does not duplicate a matching legacy cache', () {
    final v = Vault();
    v.accounts['abc'] = Library()..migrate([sample('cached')]);
    v.current.migrate([sample('cached'), sample('changed')]);
    v.login('abc', 'user');
    expect(v.current.active.length, 2);
  });
  test('guest move isolates profiles, drafts, notes and local history', () {
    final v = Vault();
    v.current.tracks.add(Track(sample('A')));
    v.current.notes['ideas'] = ['note'];
    v.current.drafts['editing'] = sample('draft');
    v.login('a', 'A');
    v.uid = '';
    expect(v.current.tracks, isEmpty);
    v.login('b', 'B');
    expect(v.current.notes, isEmpty);
    expect(v.current.drafts, isEmpty);
    final restored = Vault.from(v.encode())..login('a', 'A');
    expect(restored.current.pending, 1);
    expect(restored.current.notes['ideas'], ['note']);
    expect(restored.current.drafts['editing']!.body, 'draft');
  });
  test('trash and restore state sync between devices', () async {
    final pc = Library()..tracks.add(Track(sample('song')));
    final phone = Library();
    final f = Fake();
    await reconcile(pc, f, noDialog);
    pc.tracks.single.trash = true;
    await reconcile(pc, f, noDialog);
    await reconcile(phone, f, noDialog);
    expect(phone.tracks.single.trash, true);
    phone.tracks.single.trash = false;
    await reconcile(phone, f, noDialog);
    await reconcile(pc, f, noDialog);
    expect(pc.tracks.single.trash, false);
    expect(f.db.values.single.trash, false);
  });

  test('trash changes do not overwrite concurrent song edits', () async {
    final f = Fake();
    final pc = Library()..tracks.add(Track(sample('original')));
    final phone = Library();
    await reconcile(pc, f, noDialog);
    await reconcile(phone, f, noDialog);

    phone.tracks.single.song.body = 'edited on phone';
    await reconcile(phone, f, noDialog, only: phone.tracks.single);
    pc.tracks.single.trash = true;
    await reconcile(pc, f, noDialog);

    expect(f.db.values.single.song.body, 'edited on phone');
    expect(f.db.values.single.trash, true);
  });

  test('remote trash change does not block local song edits', () async {
    final f = Fake();
    final pc = Library()..tracks.add(Track(sample('original')));
    final phone = Library();
    await reconcile(pc, f, noDialog);
    await reconcile(phone, f, noDialog);

    pc.tracks.single.song.body = 'edited on PC';
    phone.tracks.single.trash = true;
    await reconcile(phone, f, noDialog, only: phone.tracks.single);
    await reconcile(pc, f, noDialog);

    expect(f.db.values.single.song.body, 'edited on PC');
    expect(f.db.values.single.trash, true);
  });

  test('permanent delete tombstone prevents stale device resurrection', () async {
    final f = Fake();
    await f.push('song-id', sample('old'), 0, false);
    final deleting = Library();
    await reconcile(deleting, f, noDialog);
    final track = deleting.tracks.single;
    track.trash = true;
    deleting.purge(track);
    await reconcile(deleting, f, noDialog);
    expect(f.db, isEmpty);
    expect(f.tombstones, contains('song-id'));

    final stale = Library()
      ..tracks.add(Track(sample('old'), id: 'song-id', rev: 1));
    await reconcile(stale, f, noDialog);
    expect(stale.tracks, isEmpty);
    expect(f.db, isEmpty);
  });

  test('two devices sync both ways without unnecessary writes', () async {
    final pc = Library()..tracks.add(Track(sample('a')));
    final phone = Library();
    final f = Fake();
    await reconcile(pc, f, noDialog);
    await reconcile(phone, f, noDialog);
    phone.active.single.song.body = 'b';
    await reconcile(phone, f, noDialog, only: phone.active.single);
    await reconcile(pc, f, noDialog);
    expect(pc.active.single.song.body, 'b');
    expect(pc.active.single.history.first.body, 'a');
    expect(f.writes, 2);
    expect(pc.pending, 0);
  });
  test('timeout after write retries without duplicates', () async {
    final f = Fake()..failAfter = true;
    final a = Library()..tracks.add(Track(sample('x')));
    await expectLater(reconcile(a, f, noDialog), throwsStateError);
    expect(a.pending, 1);
    await reconcile(a, f, noDialog);
    expect(f.writes, 1);
    expect(a.pending, 0);
  });
  test('legacy copies link by full content, never title', () async {
    final f = Fake();
    await f.push('old', sample('x'), 0);
    final a = Library()..migrate([sample('x'), sample('y')]);
    await reconcile(a, f, noDialog);
    expect(a.tracks.first.id, 'old');
    expect(f.db.length, 2);
    expect(f.db['old']!.song.body, 'x');
  });
  test('private tracks stay local while trashed tracks sync', () async {
    final a = Library()
      ..tracks.addAll([
        Track(sample('private'), private: true),
        Track(sample('trashed'), trash: true),
      ]);
    final f = Fake();
    await reconcile(a, f, noDialog);
    expect(f.writes, 1);
    expect(f.db.values.single.trash, true);
  });
  for (final choice in Decision.values) {
    test('conflict ${choice.name} keeps both texts recoverable', () async {
      final f = Fake();
      await f.push('a', sample('base'), 0);
      final pc = Library();
      await reconcile(pc, f, noDialog);
      pc.tracks.single.song.body = 'local';
      await f.push('a', sample('remote'), 1);
      final result = await reconcile(pc, f, (a, b) async => choice);
      final restored = Vault.from(
        (Vault()..accounts[""] = pc).encode(),
      ).current;
      final texts = {
        for (final t in restored.tracks) t.song.body,
        for (final t in restored.tracks)
          for (final s in t.history) s.body,
        for (final r in f.db.values) r.song.body,
      };
      expect(texts, containsAll(['local', 'remote']));
      expect(result.skipped, choice == Decision.skip ? 1 : 0);
      expect(f.db.length, choice == Decision.both ? 2 : 1);
    });
  }
}
