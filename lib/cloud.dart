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
        constraints: const BoxConstraints(maxWidth: 640),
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
                    ? const Login()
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
      .snapshots(includeMetadataChanges: true);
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
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(child: Icon(Icons.person_outline)),
          title: Text(
            widget.user.displayName ?? widget.user.email ?? 'Мій профіль',
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: widget.user.displayName == null
              ? null
              : Text(widget.user.email ?? ''),
          trailing: TextButton(
            onPressed: locked
                ? null
                : () async {
                    try {
                      await FirebaseAuth.instance.signOut();
                    } catch (e) {
                      if (mounted) setState(() => status = problem(e));
                    }
                  },
            child: const Text('Вийти'),
          ),
        ),
        const SizedBox(height: 16),
        if (widget.local != null)
          FilledButton.icon(
            onPressed: locked ? null : upload,
            icon: const Icon(Icons.cloud_upload_outlined),
            label: Text(
              'Копіювати «${widget.local!.title}»',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        OutlinedButton.icon(
          onPressed: locked ? null : () => edit(),
          icon: const Icon(Icons.add),
          label: const Text('Нова пісня у хмарі'),
        ),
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
        const SizedBox(height: 24),
        Text('Хмарні пісні', style: Theme.of(context).textTheme.titleLarge),
        const Text(
          'Назва відкриває хмарний редактор. Копії у студії зберігаються окремо разом із нотатками. Зміни не перезаписують старі версії.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 16),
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
                if (!data.metadata.isFromCache)
                  Row(
                    children: [
                      const Icon(
                        Icons.cloud_done_outlined,
                        size: 18,
                        color: mint,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Отримано з хмари · ${data.docs.length}',
                          style: const TextStyle(color: mint),
                        ),
                      ),
                    ],
                  ),
                if (data.metadata.isFromCache)
                  const Text('Дані з кешу. Для запису потрібна мережа.'),
                if (data.docs.isEmpty && !data.metadata.isFromCache)
                  const ListTile(title: Text('Тут поки немає пісень.')),
                if (data.docs.isNotEmpty && visible.isEmpty)
                  const ListTile(
                    title: Text('Збігів немає. Спробуй іншу назву.'),
                  ),
                if (data.docs.isNotEmpty && !data.metadata.isFromCache) ...[
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: locked ? null : () => transfer(data.docs),
                    icon: const Icon(Icons.library_add_outlined),
                    label: Text('Усе в студію (${data.docs.length})'),
                  ),
                  TextButton.icon(
                    onPressed: locked
                        ? null
                        : () => transfer(data.docs, file: true),
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Скачати все з нотатками · JSON'),
                  ),
                ],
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
                              return Card(
                                child: Column(
                                  children: [
                                    ListTile(
                                      title: Text(song.title),
                                      subtitle: Text(
                                        label,
                                        style: TextStyle(
                                          color: same ? mint : accent,
                                        ),
                                      ),
                                      trailing: const Icon(Icons.edit_outlined),
                                      onTap: locked ? null : () => edit(doc),
                                    ),
                                    Wrap(
                                      alignment: WrapAlignment.center,
                                      children: [
                                        TextButton.icon(
                                          onPressed: locked
                                              ? null
                                              : () => transfer([doc]),
                                          icon: const Icon(
                                            Icons.library_music_outlined,
                                          ),
                                          label: Text(
                                            same
                                                ? 'Відкрити в студії'
                                                : 'У студію',
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: locked
                                              ? null
                                              : () => transfer(
                                                  [doc],
                                                  file: true,
                                                  single: true,
                                                ),
                                          icon: const Icon(
                                            Icons.download_outlined,
                                          ),
                                          label: const Text('JSON без нотаток'),
                                        ),
                                      ],
                                    ),
                                  ],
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
  }
}
