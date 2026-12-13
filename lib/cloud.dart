import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;
import 'art.dart';
import 'book.dart';
import 'offline.dart';
import 'editor.dart';

const project = 'luna-studio-22a1d';
FirebaseOptions optionsFor(
  Map<String, dynamic> m, {
  String fallback = const String.fromEnvironment('LUNA_WEB_APP_ID'),
}) {
  final id = m['appId'] == null || m['appId'] == '' ? fallback : m['appId'];
  if (m['projectId'] != project ||
      id is! String ||
      !RegExp(r'^1:132608602194:web:[a-fA-F0-9]+$').hasMatch(id) ||
      m['apiKey'] is! String ||
      (m['apiKey'] as String).isEmpty ||
      m['messagingSenderId'].toString() != '132608602194' ||
      m['authDomain'] != '$project.firebaseapp.com')
    throw const FormatException();
  return FirebaseOptions(
    apiKey: m['apiKey'],
    appId: id,
    messagingSenderId: '132608602194',
    projectId: project,
    authDomain: m['authDomain'],
  );
}

Future<void> connect() async {
  if (Firebase.apps.isNotEmpty) return;
  final response = await http
      .get(Uri.base.resolve('/__/firebase/init.json'))
      .timeout(const Duration(seconds: 8));
  if (response.statusCode != 200) throw const FormatException();
  await Firebase.initializeApp(options: optionsFor(jsonDecode(response.body)));
}

String problem(Object? error) {
  if (error is FirebaseException) {
    switch (error.code) {
      case 'permission-denied':
        return 'Firestore не дозволяє доступ. Перевір правила Luna.';
      case 'invalid-email':
        return 'Перевір формат пошти.';
      case 'weak-password':
        return 'Вибери складніший пароль.';
      case 'popup-closed-by-user':
        return 'Вікно входу закрито.';
      case 'popup-blocked':
        return 'Дозволь спливне вікно для входу.';
      case 'network-request-failed':
      case 'unavailable':
        return 'Перевір підключення до інтернету.';
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
        return 'Перевір пошту й пароль.';
      default:
        return 'Firebase: ${error.code}';
    }
  }
  return 'Не вдалося підключитися. Локальні пісні доступні.';
}

class CloudPage extends StatefulWidget {
  final Song? local;
  const CloudPage(this.local, {super.key});
  @override
  State<CloudPage> createState() => _CloudState();
}

class _CloudState extends State<CloudPage> {
  late Future<void> start = connect();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Моя хмара')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1140),
        child: FutureBuilder<void>(
          future: start,
          builder: (_, snap) {
            if (snap.hasError)
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      snap.error is FormatException
                          ? 'Відкрий Luna на Firebase Hosting. Для хмари потрібна реєстрація вебзастосунку й прив’язка сайту.'
                          : problem(snap.error),
                    ),
                    TextButton(
                      onPressed: () => setState(() => start = connect()),
                      child: const Text('Повторити'),
                    ),
                  ],
                ),
              );
            if (snap.connectionState != ConnectionState.done)
              return const CircularProgressIndicator();
            return StreamBuilder<User?>(
              stream: FirebaseAuth.instance.authStateChanges(),
              builder: (_, s) {
                if (s.connectionState == ConnectionState.waiting)
                  return const CircularProgressIndicator();
                final user = s.data;
                return user == null
                    ? Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: 480),
                          child: Login(),
                        ),
                      )
                    : Shelf(user, widget.local, key: ValueKey(user.uid));
              },
            );
          },
        ),
      ),
    ),
  );
}

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final email = TextEditingController(), pass = TextEditingController();
  bool busy = false, register = false;
  String message = '';
  @override
  void dispose() {
    email.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> submit(String action) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final auth = FirebaseAuth.instance;
      final mail = email.text.trim();
      if (action == 'google') {
        await auth.signInWithPopup(GoogleAuthProvider());
      } else if (action == 'reset') {
        await auth.sendPasswordResetEmail(email: mail);
        message = 'Якщо акаунт існує, перевір пошту.';
      } else if (register) {
        await auth.createUserWithEmailAndPassword(
          email: mail,
          password: pass.text,
        );
      } else {
        await auth.signInWithEmailAndPassword(email: mail, password: pass.text);
      }
    } catch (e) {
      message = problem(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(22),
    children: [
      const Icon(Icons.cloud_outlined, size: 48, color: accent),
      const SizedBox(height: 14),
      Text(
        register ? 'Створити акаунт' : 'Вхід до Luna',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Text(
          'Локальні пісні залишаться на пристрої. Ти сам обираєш, що копіювати у хмару.',
        ),
      ),
      FilledButton.tonal(
        onPressed: busy ? null : () => submit('google'),
        child: const Text('Продовжити з Google'),
      ),
      const SizedBox(height: 18),
      TextField(
        controller: email,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        decoration: const InputDecoration(labelText: 'Електронна пошта'),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: pass,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        onSubmitted: (_) => submit('email'),
        decoration: const InputDecoration(labelText: 'Пароль Luna'),
      ),
      if (busy) const LinearProgressIndicator(),
      if (message.isNotEmpty)
        Text(message, style: const TextStyle(color: mint)),
      const SizedBox(height: 14),
      FilledButton(
        onPressed: busy ? null : () => submit('email'),
        child: Text(register ? 'Зареєструватися' : 'Увійти'),
      ),
      TextButton(
        onPressed: busy
            ? null
            : () => setState(() {
                register = !register;
                message = '';
              }),
        child: Text(register ? 'Уже є акаунт' : 'Створити акаунт'),
      ),
      if (!register)
        TextButton(
          onPressed: busy ? null : () => submit('reset'),
          child: const Text('Відновити пароль'),
        ),
    ],
  );
}

typedef Data = Map<String, dynamic>;
Song readSong(Data d) => unpack(
  jsonEncode({
    'version': 1,
    'songs': [
      {
        for (final key in ['title', 'body', 'memo', 'shift', 'bpm'])
          key: d[key],
      },
    ],
  }),
).single;

class Shelf extends StatefulWidget {
  final User user;
  final Song? local;
  const Shelf(this.user, this.local, {super.key});
  @override
  State<Shelf> createState() => _ShelfState();
}

bool matchesTitle(String title, String query) =>
    title.toLowerCase().contains(query.trim().toLowerCase());

class _ShelfState extends State<Shelf> {
  String query = '';
  final local = SharedPreferencesAsync().getString('luna1').then(deviceSongs);

  Future<void> transfer(
    Iterable<QueryDocumentSnapshot<Data>> docs, {
    bool file = false,
    bool single = false,
  }) async {
    try {
      final songs = docs.map((doc) => readSong(doc.data())).toList();
      if (songs.isEmpty) return;
      if (!file) {
        Navigator.pop(context, songs);
        return;
      }
      setState(() {
        busy = true;
        status = 'Готую файл…';
      });
      await FilePicker.platform.saveFile(
        fileName: single ? 'Luna-song.json' : 'Luna-cloud.json',
        bytes: Uint8List.fromList(
          utf8.encode(single ? shareScore(songs.single) : pack(songs)),
        ),
      );
      if (mounted)
        setState(
          () => status = 'Файл передано браузеру. Перевір завантаження.',
        );
    } catch (_) {
      if (mounted)
        setState(
          () => status =
              'Не вдалося завантажити пісні. Перевір формат даних і дозвіл на завантаження.',
        );
    } finally {
      if (mounted && file) setState(() => busy = false);
    }
  }

  late final collection = FirebaseFirestore.instance
      .collection('users')
      .doc(widget.user.uid)
      .collection('songs');
  late final stream = collection
      .orderBy('updatedAt', descending: true)
      .snapshots(includeMetadataChanges: true)
      .asyncMap((snapshot) async {
        if (!snapshot.metadata.isFromCache &&
            !snapshot.metadata.hasPendingWrites) {
          latest = snapshot.docs;
          await cache(snapshot.docs);
        }
        return snapshot;
      });

  bool cached = false;
  String cacheError = '';
  Future<void> cache(
    List<QueryDocumentSnapshot<Data>> docs, {
    bool enable = false,
  }) async {
    try {
      final uid = widget.user.uid;
      final stored = await OfflineBook.load();
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
      if (!enable && stored?.uid != uid) {
        if (cached) setState(() => cached = false);
        return;
      }
      final book = OfflineBook(
        uid,
        docs.map((d) => readSong(d.data())).toList(),
      );
      if (stored?.encode() != book.encode()) await book.save();
      if (mounted)
        setState(() {
          cached = true;
          cacheError = '';
        });
    } catch (_) {
      if (mounted)
        setState(() {
          cached = false;
          cacheError = 'Кеш не оновлено. Перевір вільне місце.';
        });
    }
  }

  Future<void> enableCache(List<QueryDocumentSnapshot<Data>> docs) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Зберігати на цьому пристрої?'),
        content: const Text(
          'Пісні з нотатками залишаться доступними після виходу всім, хто відкриє цей браузер. Ця бібліотека замінить попередній офлайн-кеш. Оновлення з хмари відбувається, поки вона відкрита. Видалити кеш можна на головній.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Зберігати'),
          ),
        ],
      ),
    );
    if (mounted && ok == true) await cache(latest ?? docs, enable: true);
  }

  List<QueryDocumentSnapshot<Data>>? latest;

  bool busy = false;
  String status = '';
  Song? retry;
  Future<void> write(Song song, [DocumentSnapshot<Data>? original]) async {
    if (busy ||
        !mounted ||
        FirebaseAuth.instance.currentUser?.uid != widget.user.uid)
      return;
    setState(() {
      busy = true;
      status = 'Зберігаю…';
    });
    try {
      final ref = original?.reference ?? collection.doc();
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final rev = original?.data()?['rev'] as int? ?? 0;
        if (original != null && (await tx.get(ref)).data()?['rev'] != rev)
          throw StateError('conflict');
        tx.set(ref, {
          ...song.toJson(),
          'rev': rev + 1,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
      retry = null;
      status = 'Збережено у хмарі';
    } catch (e) {
      retry = song;
      status = e is StateError
          ? 'Пісня змінилася на іншому пристрої. Твою версію можна зберегти окремо.'
          : problem(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([DocumentSnapshot<Data>? original]) async {
    final source = original == null
        ? Song('', '', '')
        : readSong(original.data()!);
    final result = await Navigator.push<Song>(
      context,
      MaterialPageRoute(builder: (_) => Editor(source)),
    );
    if (result != null && mounted) await write(result, original);
  }

  Future<void> upload() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Копіювати пісню?'),
        content: Text(
          '«${widget.local!.title}» разом із нотаткою збережеться в особистій хмарі. Локальна версія лишиться окремою.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Копіювати'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await write(widget.local!);
  }

  @override
  Widget build(BuildContext context) {
    final locked = busy || retry != null;
    final wide = MediaQuery.sizeOf(context).width >= 850;
    final account = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(child: Icon(Icons.person_outline)),
          title: Text(
            widget.user.displayName ?? widget.user.email ?? 'Мій профіль',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: IconButton(
            tooltip: 'Вийти',
            onPressed: locked
                ? null
                : () async {
                    try {
                      await FirebaseAuth.instance.signOut();
                    } catch (e) {
                      if (mounted) setState(() => status = problem(e));
                    }
                  },
            icon: const Icon(Icons.logout),
          ),
        ),
        if (widget.local != null)
          OutlinedButton.icon(
            onPressed: locked ? null : upload,
            icon: const Icon(Icons.cloud_upload_outlined),
            label: Text(
              'Додати «${widget.local!.title}»',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        FilledButton.icon(
          onPressed: locked ? null : () => edit(),
          icon: const Icon(Icons.add),
          label: const Text('Нова пісня'),
        ),
      ],
    );
    final library = ListView(
      padding: EdgeInsets.symmetric(
        horizontal: wide ? 28 : 14,
        vertical: wide ? 24 : 6,
      ),
      children: [
        if (!wide) account,
        if (busy) const LinearProgressIndicator(),
        if (status.isNotEmpty)
          Text(status, style: const TextStyle(color: mint)),
        if (retry != null) ...[
          TextButton(
            onPressed: busy ? null : () => write(retry!),
            child: const Text('Зберегти новою копією'),
          ),
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, [retry!]),
            child: const Text('Взяти чернетку на пристрій'),
          ),
        ],
        if (cacheError.isNotEmpty) Text(cacheError),
        if (wide)
          Text('Мої пісні', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 12),
        TextField(
          onChanged: (value) => setState(() => query = value),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Пошук за назвою',
          ),
        ),
        const SizedBox(height: 12),
        StreamBuilder<QuerySnapshot<Data>>(
          stream: stream,
          builder: (_, s) {
            if (s.hasError)
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text(problem(s.error)),
              );
            if (!s.hasData) return const LinearProgressIndicator();
            final data = s.data!;
            final visible = data.docs
                .where((doc) => matchesTitle(doc['title'], query))
                .toList();
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        data.metadata.isFromCache
                            ? 'Кеш · очікую мережу'
                            : cached
                            ? 'Доступно офлайн · ${data.docs.length}'
                            : 'У хмарі · ${data.docs.length}',
                        style: const TextStyle(color: mint),
                      ),
                    ),
                    if (data.docs.isNotEmpty && !data.metadata.isFromCache) ...[
                      if (!cached)
                        TextButton(
                          onPressed: locked
                              ? null
                              : () => enableCache(data.docs),
                          child: const Text('Зберігати офлайн'),
                        ),
                      PopupMenuButton<int>(
                        enabled: !locked,
                        tooltip: 'Дії з бібліотекою',
                        onSelected: (i) => transfer(data.docs, file: i == 1),
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 0,
                            child: Text('Скопіювати все в студію'),
                          ),
                          PopupMenuItem(
                            value: 1,
                            child: Text('Завантажити JSON із нотатками'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
                if (data.docs.isEmpty && !data.metadata.isFromCache)
                  const ListTile(title: Text('Тут поки немає пісень.')),
                if (data.docs.isNotEmpty && visible.isEmpty)
                  const ListTile(title: Text('Збігів немає.')),
                FutureBuilder<List<Song>>(
                  future: local,
                  builder: (_, device) {
                    final copies = device.data?.map(jsonEncode).toSet();
                    final titles = device.data?.map((s) => s.title).toSet();
                    return Column(
                      children: [
                        for (final doc in visible)
                          Builder(
                            builder: (_) {
                              Song song;
                              try {
                                song = readSong(doc.data());
                              } catch (_) {
                                return const ListTile(
                                  title: Text('Некоректний формат пісні'),
                                );
                              }
                              final same =
                                  copies?.contains(jsonEncode(song)) ?? false;
                              final label = device.hasError
                                  ? 'Стан копії невідомий'
                                  : copies == null
                                  ? 'Перевіряю…'
                                  : same
                                  ? 'Копія збігається'
                                  : titles!.contains(song.title)
                                  ? 'Інша версія на пристрої'
                                  : 'Немає на пристрої';
                              return LibraryRow(
                                song: song,
                                label: label,
                                same: same,
                                edit: locked ? null : () => edit(doc),
                                open: locked ? null : () => transfer([doc]),
                                export: locked
                                    ? null
                                    : () => transfer(
                                        [doc],
                                        file: true,
                                        single: true,
                                      ),
                              );
                            },
                          ),
                      ],
                    );
                  },
                ),
              ],
            );
          },
        ),
      ],
    );

    if (!wide) return library;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 264,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              account,
              const SizedBox(height: 24),
              const Text(
                'Назва відкриває хмарний редактор. У студії ти працюєш з окремою локальною копією.',
                style: TextStyle(color: muted),
              ),
            ],
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: library),
      ],
    );
  }
}

class LibraryRow extends StatelessWidget {
  final Song song;
  final String label;
  final bool same;
  final VoidCallback? edit, open, export;
  const LibraryRow({
    super.key,
    required this.song,
    required this.label,
    required this.same,
    required this.edit,
    required this.open,
    required this.export,
  });
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 850;
    return Material(
      color: panel,
      borderRadius: BorderRadius.circular(12),
      child: ListTile(
        contentPadding: EdgeInsets.only(left: wide ? 16 : 12, right: 4),
        leading: wide ? const Icon(Icons.music_note, color: accent) : null,
        title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          label,
          style: TextStyle(color: same ? mint : muted, fontSize: 12),
        ),
        onTap: edit,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (wide)
              TextButton.icon(
                onPressed: open,
                icon: const Icon(Icons.library_music_outlined),
                label: const Text('У студію'),
              )
            else
              IconButton(
                tooltip: 'Відкрити локальну копію у студії',
                onPressed: open,
                icon: const Icon(Icons.library_music_outlined),
              ),
            PopupMenuButton<int>(
              enabled: edit != null,
              tooltip: 'Дії з піснею',
              onSelected: (i) => [edit, open, export][i]?.call(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 0, child: Text('Редагувати у хмарі')),
                PopupMenuItem(value: 1, child: Text('Локальна копія у студії')),
                PopupMenuItem(value: 2, child: Text('JSON без нотаток')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
