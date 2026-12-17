import 'package:shared_preferences/shared_preferences.dart';

import 'arrangement.dart';

/// Local library of editable event sequences. No rendered audio is stored.
class ArrangementStore {
  static const _storageKey = 'luma_saved_backing_sequences_v1';

  Future<List<MusicArrangement>> loadAll() async {
    final preferences = await SharedPreferences.getInstance();
    final values = preferences.getStringList(_storageKey) ?? const [];
    final arrangements = <MusicArrangement>[];
    for (final value in values) {
      try {
        arrangements.add(ArrangementSequenceCodec.decode(value));
      } on FormatException {
        // Skip corrupted or obsolete entries without losing other projects.
      } on TypeError {
        // Skip malformed entries.
      }
    }
    return arrangements;
  }

  Future<void> save(MusicArrangement arrangement) async {
    final preferences = await SharedPreferences.getInstance();
    final values = preferences.getStringList(_storageKey) ?? <String>[];
    final encoded = ArrangementSequenceCodec.encode(arrangement);
    final updated = <String>[];
    var replaced = false;
    for (final value in values) {
      try {
        final existing = ArrangementSequenceCodec.decode(value);
        if (existing.id == arrangement.id) {
          if (!replaced) updated.add(encoded);
          replaced = true;
        } else {
          updated.add(value);
        }
      } on FormatException {
        // Preserve unknown entries for forward compatibility.
        updated.add(value);
      }
    }
    if (!replaced) updated.add(encoded);
    await preferences.setStringList(_storageKey, updated);
  }

  Future<void> delete(String arrangementId) async {
    final preferences = await SharedPreferences.getInstance();
    final values = preferences.getStringList(_storageKey) ?? <String>[];
    final retained = <String>[];
    for (final value in values) {
      try {
        if (ArrangementSequenceCodec.decode(value).id != arrangementId) {
          retained.add(value);
        }
      } on FormatException {
        retained.add(value);
      }
    }
    await preferences.setStringList(_storageKey, retained);
  }
}
