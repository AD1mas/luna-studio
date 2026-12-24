import '../shared/appearance.dart';
import 'dart:async';
import '../library/vault.dart';
import '../library/models.dart';
import '../version.dart';
import 'sync.dart';
import '../session_native.dart'
    if (dart.library.js_interop) '../session_web.dart';

import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;
import '../shared/art.dart';
import '../music/book.dart';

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

  // Flutter's local web server does not provide Firebase Hosting's reserved
  // /__/firebase/init.json endpoint. Load the same public project config from
  // its Firebase Hosting origin when running on localhost.
  final host = Uri.base.host;
  final isLocal = host == 'localhost' || host == '127.0.0.1' || host == '::1';
  final configUri = isLocal
      ? Uri.https('$project.web.app', '/__/firebase/init.json')
      : Uri.base.resolve('/__/firebase/init.json');

  late final http.Response response;
  try {
    response = await http
        .get(configUri)
        .timeout(const Duration(seconds: 8));
  } catch (error, stack) {
    Error.throwWithStackTrace(
      AuthStartupException('Firebase config download (8s)', error),
      stack,
    );
  }
  if (response.statusCode != 200) {
    throw AuthStartupException(
      'Firebase config response',
      FormatException('HTTP ${response.statusCode} from $configUri'),
    );
  }

  late final FirebaseOptions options;
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid Firebase config response');
    }
    options = optionsFor(decoded);
  } catch (error, stack) {
    Error.throwWithStackTrace(
      AuthStartupException('Firebase config validation', error),
      stack,
    );
  }

  try {
    await Firebase.initializeApp(options: options).timeout(
      const Duration(seconds: 20),
    );
  } catch (error, stack) {
    Error.throwWithStackTrace(
      AuthStartupException('Firebase.initializeApp (20s)', error),
      stack,
    );
  }
}

class AuthStartupException implements Exception {
  final String stage;
  final Object cause;

  const AuthStartupException(this.stage, this.cause);

  @override
  String toString() => 'Auth startup failed during $stage: $cause';
}

Object authErrorCause(Object error) =>
    error is AuthStartupException ? error.cause : error;

/// A copyable diagnostic for startup failures. It intentionally includes the
/// Firebase error code and message instead of guessing that every failure is
/// caused by a missing internet connection.
String authErrorDetails(Object error) {
  final stage = error is AuthStartupException ? 'Етап: ${error.stage}\n' : '';
  final cause = authErrorCause(error);
  final details = cause is FirebaseException
      ? '${stage}Код: ${cause.code}\n${cause.message ?? cause.toString()}'
      : '${stage}${cause.runtimeType}: $cause';
  return details.length > 420 ? '${details.substring(0, 417)}…' : details;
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
      case 'unauthorized-domain':
        return 'Цей домен не дозволений у налаштуваннях Firebase Authentication.';
      case 'auth-domain-config-required':
        return 'Не налаштовано домен авторизації Firebase.';
      case 'operation-not-allowed':
        return 'Вхід через цього провайдера вимкнений у Firebase Authentication.';
      case 'app-not-authorized':
        return 'Цей вебзастосунок не авторизований для Firebase Authentication.';
      case 'invalid-api-key':
        return 'Firebase відхилив API key. Перевір конфігурацію вебзастосунку.';
      case 'account-exists-with-different-credential':
        return 'Для цієї пошти вже є акаунт з іншим способом входу.';
      case 'too-many-requests':
        return 'Забагато спроб входу. Спробуй трохи пізніше.';
      case 'user-disabled':
        return 'Цей акаунт вимкнений у Firebase Authentication.';
      case 'web-storage-unsupported':
        return 'Браузер заблокував сховище, потрібне для входу. Спробуй звичайну вкладку браузера.';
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
  return 'Не вдалося виконати запит. Локальні пісні доступні.';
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
        if (kIsWeb) {
          // Hosting no longer applies COOP/COEP isolation headers, so restore
          // the original popup flow on every Web origin.
          await auth.signInWithPopup(GoogleAuthProvider());
        } else {
          await auth.signInWithProvider(GoogleAuthProvider());
        }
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
      Icon(Icons.cloud_outlined, size: 48, color: context.violet),
      const SizedBox(height: 14),
      Text(
        register ? 'Створити акаунт' : 'Вхід до Luna',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Text(
          'Після входу гостьові записи перейдуть у твій профіль на цьому пристрої. Пісні надішлемо лише за твоєю командою.',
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
        Text(message, style: TextStyle(color: context.sea)),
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
        for (final key in [
          'title',
          'body',
          'memo',
          'shift',
          'bpm',
          'meterNumerator',
          'meterDenominator',
          'rhythmType',
          'genre',
          'keyRoot',
          'keyMode',
          'rhythmPattern',
          'sectionRhythms',
          'segments',
        ])
          if (d.containsKey(key)) key: d[key],
      },
    ],
  }),
).single;

bool matchesTitle(String title, String query) =>
    title.toLowerCase().contains(query.trim().toLowerCase());

class FireTransport implements Transport {
  final String uid;
  FireTransport(this.uid);
  CollectionReference<Data> get songs {
    if (uid.isEmpty || FirebaseAuth.instance.currentUser?.uid != uid)
      throw StateError('account');
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('songs');
  }

  Remote parse(DocumentSnapshot<Data> d) => Remote(
    d.id,
    readSong(d.data()!),
    d.get('rev') as int,
    trash: d.data()?['trash'] == true,
  );
  CollectionReference<Data> get deletedSongs => FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('deletedSongs');

  @override
  Future<Set<String>> deleted() async {
    const server = GetOptions(source: Source.server);
    final snapshot = await deletedSongs.get(server).timeout(
      const Duration(seconds: 18),
    );
    return snapshot.docs.map((doc) => doc.id).toSet();
  }

  @override
  Future<List<Remote>> fetch(String? id) async {
    const server = GetOptions(source: Source.server);
    if (id == null)
      return (await songs.get(server).timeout(const Duration(seconds: 18))).docs
          .map(parse)
          .toList();
    final doc = await songs
        .doc(id)
        .get(server)
        .timeout(const Duration(seconds: 18));
    return doc.exists ? [parse(doc)] : [];
  }

  @override
  Future<Remote> push(String id, Song song, int expected, [bool trash = false]) async {
    final ref = songs.doc(id);
    final tombstone = deletedSongs.doc(id);
    final copy = cloneSong(song);
    return FirebaseFirestore.instance.runTransaction<Remote>(
      (tx) async {
        final tombstoneSnapshot = await tx.get(tombstone);
        final snapshot = await tx.get(ref);
        if (tombstoneSnapshot.exists ||
            (snapshot.data()?['rev'] ?? 0) != expected ||
            FirebaseAuth.instance.currentUser?.uid != uid)
          throw StateError(tombstoneSnapshot.exists ? 'deleted' : 'changed');
        tx.set(ref, {
          ...copy.toJson(),
          'trash': trash,
          'rev': expected + 1,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return Remote(id, copy, expected + 1, trash: trash);
      },
      maxAttempts: 1,
      timeout: const Duration(seconds: 18),
    );
  }

  @override
  Future<void> purge(String id, int expected) async {
    final ref = songs.doc(id);
    final tombstone = deletedSongs.doc(id);
    await FirebaseFirestore.instance.runTransaction<void>(
      (tx) async {
        final marker = await tx.get(tombstone);
        if (marker.exists) return;
        final snapshot = await tx.get(ref);
        final revision = snapshot.data()?['rev'] ?? 0;
        if (revision != expected || FirebaseAuth.instance.currentUser?.uid != uid) {
          throw StateError('changed');
        }
        tx.set(tombstone, {
          'rev': revision + 1,
          'deletedAt': FieldValue.serverTimestamp(),
        });
        if (snapshot.exists) tx.delete(ref);
      },
      maxAttempts: 1,
      timeout: const Duration(seconds: 18),
    );
  }
}

Future<Decision> compareVersions(
  BuildContext context,
  Song local,
  Song remote,
) async {
  if (!context.mounted) return Decision.skip;
  return await showDialog<Decision>(
        context: context,
        builder: (ctx) => LunaDialog(
          title: const Text('Змінилися обидві версії'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final v in [
                    ('На пристрої', local),
                    ('У хмарі', remote),
                  ]) ...[
                    Text(v.$1, style: TextStyle(color: context.sea)),
                    SelectableText(
                      '${v.$2.title} · ${bpmLabel(v.$2.bpm)} · тон ${v.$2.shift}\n${v.$2.body}\n${v.$2.memo}',
                    ),
                    const Divider(),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            for (final action in [
              ('Пізніше', Decision.skip),
              ('Взяти хмарну', Decision.remote),
              ('Надіслати місцеву', Decision.local),
              ('Зберегти обидві', Decision.both),
            ])
              TextButton(
                onPressed: () => Navigator.pop(ctx, action.$2),
                child: Text(action.$1),
              ),
          ],
        ),
      ) ??
      Decision.skip;
}

Future<User?> authUser() async {
  await connect().timeout(const Duration(seconds: 14));
  return FirebaseAuth.instance.authStateChanges().first.timeout(
    const Duration(seconds: 10),
  );
}

Future<void> syncFolderStructure(BuildContext context, String uid) async {
  final lib = libraryData;
  final ref = FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('library')
      .doc('structure');
  final remoteDoc = await ref
      .get(const GetOptions(source: Source.server))
      .timeout(const Duration(seconds: 18));
  final localSnapshot = lib.folderSnapshot();
  final localJson = folderSnapshotSignature(localSnapshot);

  Future<void> acceptRemote(Map<String, dynamic> snapshot, int revision) async {
    lib.applyFolderSnapshot(snapshot);
    lib.folderRev = revision;
    lib.folderBase = folderSnapshotSignature(snapshot);
  }

  Future<void> pushLocal(int expectedRevision) async {
    final nextRevision = await FirebaseFirestore.instance.runTransaction<int>(
      (tx) async {
        final current = await tx.get(ref);
        final revision = current.exists
            ? (current.data()?['rev'] as int? ?? 0)
            : 0;
        if (revision != expectedRevision) throw StateError('folder-revision');
        tx.set(ref, {
          ...localSnapshot,
          'rev': revision + 1,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return revision + 1;
      },
      maxAttempts: 1,
      timeout: const Duration(seconds: 18),
    );
    lib.folderRev = nextRevision;
    lib.folderBase = localJson;
  }

  if (!remoteDoc.exists) {
    if (lib.folderRev > 0 || lib.folderBase.isNotEmpty) {
      throw StateError('folder-missing');
    }
    await pushLocal(0);
    return;
  }

  final data = remoteDoc.data()!;
  final remoteSnapshot = <String, dynamic>{
    'folders': List<Map<String, dynamic>>.from(
      (data['folders'] as List? ?? const []).map(
        (item) => Map<String, dynamic>.from(item as Map),
      ),
    ),
    'assignments': Map<String, dynamic>.from(data['assignments'] ?? const {}),
  };
  final remoteJson = folderSnapshotSignature(remoteSnapshot);
  final remoteRevision = data['rev'] as int;
  if (localJson == remoteJson) {
    lib.folderRev = remoteRevision;
    lib.folderBase = remoteJson;
    return;
  }

  final base = lib.folderBase;
  if (base.isNotEmpty && localJson == base) {
    await acceptRemote(remoteSnapshot, remoteRevision);
    return;
  }
  if (base.isNotEmpty && remoteJson == base) {
    await pushLocal(remoteRevision);
    return;
  }
  final localEmpty =
      lib.folders.isEmpty && lib.tracks.every((track) => track.folder.isEmpty);
  if (base.isEmpty && localEmpty) {
    await acceptRemote(remoteSnapshot, remoteRevision);
    return;
  }

  if (!context.mounted) throw StateError('folder-conflict');
  final choice = await showDialog<int>(
    context: context,
    builder: (ctx) => LunaDialog(
      title: const Text('Змінилася структура папок'),
      content: const Text(
        'На цьому пристрої та в хмарі є різні зміни в папках або розташуванні пісень. Обери, яку структуру залишити. Відкладення не змінить жодної копії.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, 2),
          child: const Text('Пізніше'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, 0),
          child: const Text('Взяти з хмари'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, 1),
          child: const Text('Надіслати місцеву'),
        ),
      ],
    ),
  );
  if (choice == 0) {
    await acceptRemote(remoteSnapshot, remoteRevision);
  } else if (choice == 1) {
    await pushLocal(remoteRevision);
  } else {
    throw StateError('folder-conflict');
  }
}

bool syncing = false;
String syncMessage = '';
bool syncFailed = false;
Future<bool> syncLibrary(BuildContext context, {Track? only}) async {
  if (syncing || vault.uid.isEmpty) return false;
  syncing = true;
  syncFailed = false;
  syncMessage = 'Синхронізація…';
  final uid = vault.uid;
  final before = {
    for (final t in libraryData.tracks)
      if (!t.private && (only == null || t == only)) t: t.checked,
  };
  try {
    await commit();
    final user = await authUser();
    if (user?.uid != uid) throw StateError('account');
    final knownTrackIds = libraryData.tracks.map((track) => track.id).toSet();
    final result = await reconcile(
      libraryData,
      FireTransport(uid),
      (a, b) => compareVersions(context, a, b),
      only: only,
    );
    libraryData.restoreFolderAssignmentsForNewTracks(knownTrackIds);
    if (only == null) await syncFolderStructure(context, uid);
    syncMessage = result.message;
    syncFailed = result.skipped > 0;
  } catch (e) {
    syncFailed = true;
    for (final entry in before.entries) {
      if (entry.key.checked == entry.value && entry.key.issue != 'Конфлікт') {
        entry.key.issue =
            e is TimeoutException ||
                e is FirebaseException &&
                    ['network-request-failed', 'unavailable'].contains(e.code)
            ? 'Очікує мережі'
            : 'Помилка';
      }
    }
    syncMessage = stale
        ? 'Інша вкладка змінила бібліотеку. Експортуй правки перед оновленням.'
        : e is StateError
        ? (e.message == 'account'
              ? 'Вийди без синхронізації й увійди знову в цей профіль.'
              : e.message == 'folder-conflict'
              ? 'Синхронізацію папок відкладено. Обидві версії залишилися на місці.'
              : e.message == 'folder-missing'
              ? 'Хмарну структуру папок не знайдено. Локальні дані збережено.'
              : 'Дані змінилися. Повтори перевірку.')
        : e is TimeoutException
        ? 'Очікую мережу. Повтори запит.'
        : problem(e);
  } finally {
    try {
      await commit();
    } catch (_) {
      syncFailed = true;
      syncMessage = 'Не вдалося зберегти на пристрої. Експортуй правки.';
    }
    syncing = false;
  }
  return !syncFailed;
}

String stateOf(Track track) {
  if (track.private) return 'Лише цей пристрій';
  if (vault.uid.isEmpty) return 'Гість · локально';
  if (track.issue.isNotEmpty) return '${track.issue} · Повторити';
  if (track.rev == 0) return 'Не надіслано';
  if (track.dirty) return 'Змінено на пристрої';
  if (track.trash != track.cloudTrash) return 'Кошик очікує синхронізації';
  final time = DateTime.fromMillisecondsSinceEpoch(track.checked);
  String two(int n) => n.toString().padLeft(2, '0');
  return 'Звірено ${two(time.day)}.${two(time.month)} · ${two(time.hour)}:${two(time.minute)}';
}

class CloudPage extends StatefulWidget {
  const CloudPage({super.key});
  @override
  State<CloudPage> createState() => _CloudState();
}

class _CloudState extends State<CloudPage> {
  // Entering the guest login screen must never reuse a signed-out credential.
  Future<void> freshLogin() async {
    var stage = 'Firebase initialization';
    try {
      await connect();
      final auth = FirebaseAuth.instance;
      stage = 'Firebase session restoration';
      final user = await auth.authStateChanges().first.timeout(
        const Duration(seconds: 10),
      );
      if (user != null) await auth.signOut();
    } catch (error, stack) {
      debugPrint('[LunaAuth] Startup failed during $stage: $error\n$stack');
      if (error is AuthStartupException) rethrow;
      Error.throwWithStackTrace(AuthStartupException(stage, error), stack);
    }
  }

  late Future<void> start = freshLogin();
  bool busy = false;
  String error = '';
  Future<void> switchTo(User? user) async {
    if (busy) return;
    setState(() => busy = true);
    final old = vault.encode();
    try {
      if (user == null) {
        if (Firebase.apps.isNotEmpty) await FirebaseAuth.instance.signOut();
        vault.uid = '';
      } else {
        if (user.uid != FirebaseAuth.instance.currentUser?.uid)
          throw StateError('account');
        vault.login(user.uid, user.displayName ?? user.email ?? 'Мій профіль');
      }
      await commit();
      syncMessage = '';
      syncFailed = false;
      changed();

      session.value++;
    } catch (_) {
      vault = Vault.from(old);
      if (mounted)
        setState(() {
          busy = false;
          error =
              'Не вдалося змінити профіль. Перевір сховище та інші вкладки.';
        });
    }
  }

  Future<void> logout() async {
    final pending = libraryData.pending;
    final drafts = libraryData.drafts.length;
    if (pending > 0 || drafts > 0) {
      final sync = await showDialog<bool>(
        context: context,
        builder: (ctx) => LunaDialog(
          title: const Text('Вийти з профілю?'),
          content: Text(
            'Незвірених пісень: $pending. Чернеток: $drafts. Чернетки, приватні пісні й блокноти залишаються локально в цьому профілі.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Назад'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Вийти без синхронізації'),
            ),
            if (pending > 0)
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Синхронізувати й вийти'),
              ),
          ],
        ),
      );
      if (sync == null || !mounted) return;
      if (sync && (!await runSync() || libraryData.pending != 0)) return;
    }
    if (mounted) await switchTo(null);
  }

  Future<bool> runSync() async {
    setState(() => busy = true);
    final ok = await syncLibrary(context);
    if (mounted) setState(() => busy = false);
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    final lib = libraryData;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Профіль і синхронізація', maxLines: 2),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              children: [
                if (busy) const LinearProgressIndicator(),
                if (error.isNotEmpty) Text(error),
                Expanded(
                  child: vault.uid.isEmpty
                      ? FutureBuilder<void>(
                          future: start,
                          builder: (_, snap) {
                            if (snap.hasError) {
                              final failure = snap.error!;
                              return Center(
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.all(22),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.cloud_off_outlined,
                                        size: 42,
                                        color: context.colors.error,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        'Не вдалося відновити вхід',
                                        style: Theme.of(context)
                                            .textTheme.titleLarge,
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        problem(authErrorCause(failure)),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 12),
                                      SelectableText(
                                        authErrorDetails(failure),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 16),
                                      FilledButton(
                                        onPressed: busy
                                            ? null
                                            : () => setState(() {
                                                start = freshLogin();
                                              }),
                                        child: const Text('Спробувати ще раз'),
                                      ),
                                      const SizedBox(height: 8),
                                      const Text(
                                        'Це повідомлення показує реальну помилку авторизації, а не припускає, що зник інтернет.',
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }
                            if (snap.connectionState != ConnectionState.done)
                              return const Center(
                                child: CircularProgressIndicator(),
                              );
                            return StreamBuilder<User?>(
                              stream: FirebaseAuth.instance.authStateChanges(),
                              builder: (_, state) {
                                if (state.connectionState ==
                                    ConnectionState.waiting)
                                  return const Center(
                                    child: CircularProgressIndicator(),
                                  );
                                final user = state.data;
                                if (user == null) return const Login();
                                return ListView(
                                  padding: const EdgeInsets.all(20),
                                  children: [
                                    Text(
                                      user.email ?? 'Luna',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleLarge,
                                    ),
                                    const SizedBox(height: 16),
                                    const Text(
                                      'Гостьові пісні та блокноти перейдуть у цей профіль на цьому пристрої. Надсилання в хмару лише за твоєю командою.',
                                    ),
                                    const SizedBox(height: 14),
                                    FilledButton(
                                      onPressed: busy
                                          ? null
                                          : () => switchTo(user),
                                      child: const Text('Продовжити'),
                                    ),
                                    TextButton(
                                      onPressed: busy
                                          ? null
                                          : () =>
                                                FirebaseAuth.instance.signOut(),
                                      child: const Text('Інший акаунт'),
                                    ),
                                  ],
                                );
                              },
                            );
                          },
                        )
                      : ListView(
                          padding: const EdgeInsets.all(20),
                          children: [
                            ListTile(
                              leading: const CircleAvatar(
                                child: Icon(Icons.person_outline),
                              ),
                              title: Text(lib.name),
                              subtitle: Text(
                                'Пісень: ${lib.active.length} · Очікують: ${lib.pending}',
                              ),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: busy ? null : runSync,
                              icon: const Icon(Icons.sync),
                              label: Text(
                                syncFailed
                                    ? 'Повторити синхронізацію'
                                    : 'Синхронізувати все',
                              ),
                            ),
                            const SizedBox(height: 10),
                            if (syncMessage.isNotEmpty)
                              Text(
                                syncMessage,
                                style: TextStyle(
                                  color: syncFailed
                                      ? context.colors.error
                                      : context.sea,
                                ),
                              ),
                            const SizedBox(height: 16),
                            const Text(
                              'Перевіряємо пісні з хмари й надсилаємо збережені зміни. Приватні пісні, кошик, блокноти й чернетки залишаються на пристрої.',
                            ),
                            const SizedBox(height: 18),
                            SwitchListTile(
                              tileColor: context.paper,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              value: lib.afterSave,
                              title: const Text('Після «Зберегти»'),
                              subtitle: const Text(
                                'Звіряти одну пісню після збереження в редакторі',
                              ),
                              onChanged: busy
                                  ? null
                                  : (value) async {
                                      lib.afterSave = value;
                                      try {
                                        await commit();
                                      } catch (_) {
                                        lib.afterSave = !value;
                                        error =
                                            'Не вдалося зберегти налаштування';
                                      }
                                      if (mounted) setState(() {});
                                    },
                            ),
                            const SizedBox(height: 24),
                            OutlinedButton.icon(
                              onPressed: busy ? null : logout,
                              icon: const Icon(Icons.logout),
                              label: const Text('Вийти'),
                            ),
                          ],
                        ),
                ),
                Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Luna Studio · v$lunaVersion · code $lunaVersionCode · build #$lunaBuild',
                    style: TextStyle(color: context.soft),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
