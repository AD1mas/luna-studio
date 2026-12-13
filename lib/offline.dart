import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'book.dart';
import 'art.dart';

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

class OfflineLink extends StatefulWidget {
  const OfflineLink({super.key});
  @override
  State<OfflineLink> createState() => _OfflineLinkState();
}

class _OfflineLinkState extends State<OfflineLink> {
  @override
  Widget build(BuildContext context) {
    ModalRoute.isCurrentOf(context);
    return FutureBuilder<OfflineBook?>(
      future: OfflineBook.load(),
      builder: (_, snap) {
        if (!snap.hasError && snap.data == null) return const SizedBox.shrink();
        final songs = snap.data?.songs ?? [];
        return ListTile(
          leading: const Icon(Icons.offline_pin_outlined, color: mint),
          title: Text(
            snap.hasError
                ? 'Кеш не читається'
                : 'Офлайн-бібліотека · ${songs.length}',
          ),
          subtitle: const Text('Відкрити копію у студії'),
          trailing: IconButton(
            tooltip: 'Видалити кеш',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Вимкнути офлайн-бібліотеку?'),
                  content: const Text(
                    'Хмарні пісні й окремі копії у студії залишаться.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Назад'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Очистити кеш'),
                    ),
                  ],
                ),
              );
              if (ok == true) {
                try {
                  await OfflineBook.clear();
                  if (mounted) setState(() {});
                } catch (_) {
                  if (context.mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Не вдалося видалити кеш')),
                    );
                }
              }
            },
          ),
          onTap: songs.isEmpty
              ? null
              : () async {
                  final song = await showModalBottomSheet<Song>(
                    context: context,
                    builder: (ctx) => SafeArea(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: songs.length,
                        itemBuilder: (_, i) => ListTile(
                          leading: const Icon(Icons.music_note),
                          title: Text(songs[i].title),
                          onTap: () => Navigator.pop(ctx, songs[i]),
                        ),
                      ),
                    ),
                  );
                  if (context.mounted && song != null)
                    Navigator.pushNamed(context, '/music', arguments: [song]);
                },
        );
      },
    );
  }
}
