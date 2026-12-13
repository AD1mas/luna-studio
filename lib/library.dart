import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'book.dart';
import 'offline.dart';
import 'vault_native.dart' if (dart.library.js_interop) 'vault_web.dart';

typedef Json = Map<String, dynamic>;
String newId() =>
    base64Url.encode(List.generate(18, (_) => _random.nextInt(256)));
final _random = Random.secure();
Song decodeSong(Json data) => Song(
  data['title'],
  data['body'],
  data['memo'],
  bpm: data['bpm'],
  shift: data['shift'],
);
Song cloneSong(Song song) => decodeSong(song.toJson());
String signature(Song song) => jsonEncode(song);

class Track {
  String id;
  Song song;
  Song? base;
  int rev, checked;
  bool trash, private, legacy;
  String folder;
  String issue = '';
  List<Song> history = [];
  final fingers = <String, List<int>>{};
  Track(
    this.song, {
    String? id,
    this.rev = 0,
    this.checked = 0,
    this.trash = false,
    this.private = false,
    this.legacy = false,
    this.folder = '',
  }) : id = id ?? newId();
  bool get dirty => base == null || signature(song) != signature(base!);
  bool get pending => !trash && !private && dirty;
  void remember(Song old) {
    if (history.isEmpty || signature(history.first) != signature(old))
      history.insert(0, cloneSong(old));
    if (history.length > 8) history.removeLast();
  }

  void accept(Song next, int revision) {
    if (signature(song) != signature(next)) remember(song);
    song = cloneSong(next);
    base = cloneSong(next);
    rev = revision;
    legacy = false;
    issue = '';
    checked = DateTime.now().millisecondsSinceEpoch;
  }

  Json toJson() => {
    'id': id,
    'song': song,
    'base': base,
    'rev': rev,
    'checked': checked,
    'issue': issue,
    'trash': trash,
    'private': private,
    'legacy': legacy,
    'folder': folder,
    'history': history,
    'fingers': fingers,
  };
  factory Track.from(Json j) =>
      Track(
          decodeSong(j['song']),
          id: j['id'],
          rev: j['rev'],
          checked: j['checked'],
          trash: j['trash'],
          private: j['private'],
          legacy: j['legacy'],
          folder: j['folder'] ?? '',
        )
        ..fingers.addAll({
          for (final e in ((j['fingers'] ?? {}) as Map).entries)
            e.key as String: List<int>.from(e.value),
        })
        ..issue = j['issue'] ?? ''
        ..base = j['base'] == null ? null : decodeSong(j['base'])
        ..history = [for (final item in j['history']) decodeSong(item)];
}

class Library {
  String name = '';
  bool afterSave = false;
  bool muted = false;
  final removed = <String, int>{};
  final folders = <String>[];
  void purge(Track t) {
    if (!t.trash || !tracks.remove(t)) return;
    removed[t.id] = t.rev;
  }

  Track? match(Song song, {Track? except}) {
    final key = signature(song);
    for (final t in tracks) {
      if (t != except && signature(t.song) == key) return t;
    }
    return null;
  }

  final tracks = <Track>[];
  final drafts = <String, Song>{};
  final notes = <String, List<String>>{};
  List<Track> get active => tracks.where((t) => !t.trash).toList();
  int get pending => tracks.where((t) => t.pending).length;
  void migrate(Iterable<Song> songs) {
    final seen = tracks.map((t) => signature(t.song)).toSet();
    for (final song in songs) {
      if (seen.add(signature(song))) tracks.add(Track(song, legacy: true));
    }
  }

  Json toJson() => {
    'removed': removed,
    'folders': folders,
    'muted': muted,
    'tracks': tracks,
    'name': name,
    'afterSave': afterSave,
    'drafts': drafts,
    'notes': notes,
  };
  Library();
  Library.from(Json j) {
    removed.addAll(Map<String, int>.from(j['removed'] ?? {}));
    folders.addAll(List<String>.from(j['folders'] ?? const []));
    muted = j['muted'] ?? false;
    name = j['name'];
    afterSave = j['afterSave'];
    for (final t in j['tracks']) tracks.add(Track.from(t));
    (j['drafts'] as Json).forEach((k, v) => drafts[k] = decodeSong(v));
    (j['notes'] as Json).forEach((k, v) => notes[k] = List<String>.from(v));
  }
}

class Vault {
  String uid = '';
  final accounts = <String, Library>{};
  Library get current => accounts.putIfAbsent(uid, Library.new);
  Vault();
  Vault.from(String raw) {
    final j = jsonDecode(raw);
    if (j['version'] != 3) throw const FormatException();
    uid = j['uid'];
    (j['accounts'] as Json).forEach((k, v) => accounts[k] = Library.from(v));
  }
  void login(String id, String label) {
    if (id.isEmpty) throw ArgumentError();
    final guest = accounts.remove('');
    uid = id;
    final dest = current;
    dest.name = label;
    if (guest != null) {
      final folderNames = <String, String>{};
      for (final folder in guest.folders) {
        final existing = dest.folders.where(
          (name) => name.toLowerCase() == folder.toLowerCase(),
        );
        final canonical = existing.isEmpty ? folder : existing.first;
        if (existing.isEmpty) dest.folders.add(canonical);
        folderNames[folder] = canonical;
      }
      for (final track in guest.tracks) {
        if (track.folder.isNotEmpty) {
          track.folder = folderNames[track.folder] ?? track.folder;
          if (!dest.folders.contains(track.folder))
            dest.folders.add(track.folder);
        }
        final same = dest.match(track.song);
        if (same == null ||
            track.history.isNotEmpty ||
            track.fingers.isNotEmpty ||
            track.private != same.private ||
            track.trash != same.trash) {
          dest.tracks.add(track);
        } else if (same.folder.isEmpty && track.folder.isNotEmpty) {
          same.folder = track.folder;
        }
      }
      dest.drafts.addAll(guest.drafts);
      guest.notes.forEach(
        (k, v) => dest.notes.putIfAbsent(k, () => []).addAll(v),
      );
    }
  }

  String encode() =>
      jsonEncode({'version': 3, 'uid': uid, 'accounts': accounts});
}

final session = ValueNotifier(0);
Vault vault = Vault();
Library get libraryData => vault.current;
String _last = '';
Future<void> _tail = Future.value();
bool stale = false;
Future<void> commit() {
  final data = vault.encode();
  final next = _tail.then((_) async {
    if (stale || !await writeVault(_last, data)) {
      stale = true;
      throw StateError('stale');
    }
    _last = data;
  });
  _tail = next.catchError((Object _) {});
  return next;
}

Future<void> loadVault() async {
  _last = await readVault();
  if (_last.isNotEmpty) {
    vault = Vault.from(_last);
    return;
  }
  final db = SharedPreferencesAsync();
  final cached = await OfflineBook.load();
  if (cached != null)
    vault.accounts.putIfAbsent(cached.uid, Library.new).migrate(cached.songs);
  final local = deviceSongs(await db.getString('luna1'));
  for (final song in local) {
    vault.current.tracks.add(Track(song, legacy: true));
  }
  for (final key in ['stories', 'worlds', 'ideas']) {
    final raw = await db.getString('notebook.$key');
    if (raw != null)
      vault.current.notes[key] = List<String>.from(jsonDecode(raw));
  }
  await commit();
}
