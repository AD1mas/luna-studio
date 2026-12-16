import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../music/book.dart';

class OfflineBook {
  final String uid;
  final List<Song> songs;
  OfflineBook(this.uid, this.songs);
  String encode() => jsonEncode({'uid': uid, 'version': 1, 'songs': songs});
  static OfflineBook? decode(String? raw) {
    if (raw == null) return null;
    final data = jsonDecode(raw);
    if (data['version'] != 1) throw const FormatException();
    return OfflineBook(
      data['uid'] as String,
      (data['songs'] as List).isEmpty ? [] : unpack(raw),
    );
  }

  static const key = 'luna.offline.1';
  static Future<OfflineBook?> load() async =>
      decode(await SharedPreferencesAsync().getString(key));
  static Future<void> clear() => SharedPreferencesAsync().remove(key);
  Future<void> save() => SharedPreferencesAsync().setString(key, encode());
}
