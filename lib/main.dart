import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'firebase_options.dart';

final _localNotifications = FlutterLocalNotificationsPlugin();
const _notificationApiUrl = String.fromEnvironment('NOTIFICATION_API_URL');

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  // FCM displays notification payloads itself while the app is backgrounded.
  // Data-only messages need a local notification in the background isolate.
  if (message.notification == null) {
    await _initLocalNotifications();
    await _showLocalNotification(
      message.data['title'] as String? ?? 'TaskMate update',
      message.data['body'] as String? ?? 'You have a new update.',
    );
  }
}

Future<void> _initLocalNotifications() => _localNotifications.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
    );

Future<void> _showLocalNotification(String title, String body, {int? id}) =>
    _localNotifications.show(
      id ?? (title.hashCode ^ body.hashCode),
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'task_updates',
          'Task updates',
          channelDescription: 'Notifications while TaskMate is open',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  await _initLocalNotifications();
  await _localNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(
        const AndroidNotificationChannel(
          'task_updates',
          'Task updates',
          description: 'Notifications for task changes',
          importance: Importance.high,
        ),
      );
  runApp(const TaskMateApp());
}

class TaskMateApp extends StatelessWidget {
  const TaskMateApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'TaskMate',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF6750A4),
            surface: const Color(0xFFF8F7FC),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        home: const AuthGate(),
      );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          return snapshot.data == null ? const AuthScreen() : const TaskHome();
        },
      );
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _hidePassword = true;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on FirebaseAuthException catch (e) {
      if (mounted) _message(_authError(e));
    } catch (e) {
      if (mounted) _message('Kuch galat hua. Dobara try karein.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    await _run(() async {
      final auth = FirebaseAuth.instance;
      if (_register) {
        final credential = await auth.createUserWithEmailAndPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
        await credential.user?.updateDisplayName(_name.text.trim());
      } else {
        await auth.signInWithEmailAndPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
      await _notifyLogin();
    });
  }

  Future<void> _google() => _run(() async {
        final account = await GoogleSignIn().signIn();
        if (account == null) return;
        final tokens = await account.authentication;
        final credential = GoogleAuthProvider.credential(
          accessToken: tokens.accessToken,
          idToken: tokens.idToken,
        );
        await FirebaseAuth.instance.signInWithCredential(credential);
        await _notifyLogin();
      });

  Future<void> _notifyLogin() async {
    await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    await _showLocalNotification(
      'Login successful',
      'Welcome to TaskMate!',
    );
  }

  Future<void> _forgotPassword() async {
    if (_email.text.trim().isEmpty || !_email.text.contains('@')) {
      _message('Pehle email address enter karein.');
      return;
    }
    await _run(() async {
      await FirebaseAuth.instance.sendPasswordResetEmail(
        email: _email.text.trim(),
      );
      if (mounted) _message('Password reset email bhej diya hai.');
    });
  }

  String _authError(FirebaseAuthException e) => switch (e.code) {
        'invalid-email' => 'Email address sahi nahi hai.',
        'user-not-found' ||
        'wrong-password' ||
        'invalid-credential' =>
          'Email ya password galat hai.',
        'email-already-in-use' => 'Is email se account pehle se bana hua hai.',
        'weak-password' => 'Password kam se kam 6 characters ka rakhein.',
        'network-request-failed' =>
          'Internet connection check karke dobara try karein.',
        'account-exists-with-different-credential' =>
          'Is email ke liye doosra sign-in method pehle se linked hai.',
        _ => e.message ?? 'Sign-in nahi ho saka. Dobara try karein.',
      };

  void _message(String value) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(value)));

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.check_circle_rounded,
                          size: 54, color: Color(0xFF6750A4)),
                      const SizedBox(height: 18),
                      Text(_register ? 'Create your account' : 'Welcome back',
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .headlineMedium
                              ?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(
                        _register
                            ? 'Sign up to organize your day.'
                            : 'Sign in to pick up where you left off.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 30),
                      if (_register) ...[
                        TextFormField(
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                              labelText: 'Full name',
                              prefixIcon: Icon(Icons.person_outline)),
                          validator: (v) =>
                              _register && (v?.trim().isEmpty ?? true)
                                  ? 'Name enter karein.'
                                  : null,
                        ),
                        const SizedBox(height: 14),
                      ],
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                            labelText: 'Email',
                            prefixIcon: Icon(Icons.email_outlined)),
                        validator: (v) => v == null || !v.contains('@')
                            ? 'Valid email enter karein.'
                            : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _password,
                        obscureText: _hidePassword,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _hidePassword = !_hidePassword),
                            icon: Icon(_hidePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined),
                          ),
                        ),
                        validator: (v) => v == null || v.length < 6
                            ? 'Password kam se kam 6 characters ka ho.'
                            : null,
                      ),
                      if (!_register)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _busy ? null : _forgotPassword,
                            child: const Text('Forgot password?'),
                          ),
                        )
                      else
                        const SizedBox(height: 18),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: _busy
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2))
                              : Text(_register ? 'Create account' : 'Sign in'),
                        ),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _google,
                        icon: const Icon(Icons.g_mobiledata, size: 28),
                        label: const Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('Continue with Google')),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _register = !_register),
                        child: Text(_register
                            ? 'Already have an account? Sign in'
                            : 'New here? Create an account'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class TaskHome extends StatefulWidget {
  const TaskHome({super.key});

  @override
  State<TaskHome> createState() => _TaskHomeState();
}

class _TaskHomeState extends State<TaskHome> {
  StreamSubscription<RemoteMessage>? _foregroundMessages;
  StreamSubscription<String>? _tokenRefresh;
  String? _fcmToken;
  String _filter = 'All';

  CollectionReference<Map<String, dynamic>> get _tasks =>
      FirebaseFirestore.instance.collection('tasks');

  @override
  void initState() {
    super.initState();
    _setupNotifications();
  }

  Future<void> _setupNotifications() async {
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      final token = await messaging.getToken();
      if (token != null) await _saveDeviceToken(token);
      if (mounted) setState(() => _fcmToken = token);
      _tokenRefresh = messaging.onTokenRefresh.listen(_saveDeviceToken);
      _foregroundMessages = FirebaseMessaging.onMessage.listen((message) async {
        final notification = message.notification;
        await _showLocalNotification(
          notification?.title ??
              message.data['title'] as String? ??
              'TaskMate update',
          notification?.body ??
              message.data['body'] as String? ??
              'You have a new update.',
        );
      });
    } catch (_) {
      // Push delivery needs platform credentials; task CRUD still works without them.
    }
  }

  Future<void> _saveDeviceToken(String token) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('devices')
        .doc(token)
        .set({'token': token, 'updatedAt': FieldValue.serverTimestamp()});
  }

  Future<void> _notifyOtherDevices(String title, String body) async {
    if (_notificationApiUrl.isEmpty) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    HttpClient? client;
    try {
      final idToken = await user.getIdToken();
      final sourceToken =
          _fcmToken ?? await FirebaseMessaging.instance.getToken();
      client = HttpClient();
      final request = await client.postUrl(Uri.parse(_notificationApiUrl));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
      request.add(utf8.encode(jsonEncode({
        'title': title,
        'body': body,
        'sourceToken': sourceToken,
      })));
      final response = await request.close();
      await response.drain<void>();
    } catch (_) {
      // Local notifications still work if the optional hosted API is offline.
    } finally {
      client?.close(force: true);
    }
  }

  @override
  void dispose() {
    _foregroundMessages?.cancel();
    _tokenRefresh?.cancel();
    super.dispose();
  }

  Query<Map<String, dynamic>> _taskQuery() {
    return _tasks
        .where('userId', isEqualTo: FirebaseAuth.instance.currentUser!.uid)
        .orderBy('createdAt', descending: true);
  }

  Future<void> _editTask({
    String? id,
    String title = '',
    String description = '',
  }) async {
    final titleController = TextEditingController(text: title);
    final descriptionController = TextEditingController(text: description);
    final formKey = GlobalKey<FormState>();
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(id == null ? 'New task' : 'Edit task'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: titleController,
                autofocus: true,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Task title'),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Title enter karein.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: descriptionController,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Description'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Save')),
        ],
      ),
    );
    if (save == true) {
      final data = <String, dynamic>{
        'title': titleController.text.trim(),
        'description': descriptionController.text.trim(),
      };
      if (id == null) {
        data.addAll({
          'isCompleted': false,
          'createdAt': FieldValue.serverTimestamp(),
          'userId': FirebaseAuth.instance.currentUser!.uid,
        });
        await _tasks.add(data);
        await _showLocalNotification('Task added', data['title'] as String);
        unawaited(_notifyOtherDevices('Task added', data['title'] as String));
      } else {
        await _tasks.doc(id).update(data);
        await _showLocalNotification('Task updated', data['title'] as String);
        unawaited(_notifyOtherDevices('Task updated', data['title'] as String));
      }
    }
    titleController.dispose();
    descriptionController.dispose();
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    await GoogleSignIn().signOut();
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser!;
    final greeting = user.displayName?.split(' ').first ?? 'there';
    return Scaffold(
      appBar: AppBar(
        title: const Text('TaskMate',
            style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: _logout,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editTask(),
        icon: const Icon(Icons.add),
        label: const Text('New task'),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Hi, $greeting 👋',
                      style: Theme.of(context)
                          .textTheme
                          .headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text('Here’s what you have on your list today.'),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 8,
                    children: ['All', 'Active', 'Completed'].map((filter) {
                      return ChoiceChip(
                        label: Text(filter),
                        selected: _filter == filter,
                        onSelected: (_) => setState(() => _filter = filter),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _taskQuery().snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(
                        child: Text(
                            'Tasks load nahi ho sake. Firestore rules check karein.'));
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final docs = snapshot.data!.docs.where((doc) {
                    final completed = doc.data()['isCompleted'] == true;
                    return _filter == 'All' ||
                        (_filter == 'Completed' && completed) ||
                        (_filter == 'Active' && !completed);
                  }).toList();
                  if (docs.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.inbox_outlined,
                              size: 56,
                              color: Theme.of(context).colorScheme.outline),
                          const SizedBox(height: 12),
                          const Text('No tasks yet. Add your first one!'),
                        ],
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = doc.data();
                      final completed = data['isCompleted'] == true;
                      final title = data['title'] as String? ?? 'Untitled';
                      final description = data['description'] as String? ?? '';
                      return Card(
                        elevation: 0,
                        color: Colors.white,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: ListTile(
                            leading: Checkbox(
                              value: completed,
                              onChanged: (value) async {
                                final nextCompleted = value ?? false;
                                await doc.reference.update(
                                  {'isCompleted': nextCompleted},
                                );
                                await _showLocalNotification(
                                  nextCompleted
                                      ? 'Task completed'
                                      : 'Task reopened',
                                  title,
                                );
                                unawaited(_notifyOtherDevices(
                                  nextCompleted
                                      ? 'Task completed'
                                      : 'Task reopened',
                                  title,
                                ));
                              },
                            ),
                            title: Text(
                              title,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                decoration: completed
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: completed ? Colors.grey : null,
                              ),
                            ),
                            subtitle: description.isEmpty
                                ? null
                                : Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(description),
                                  ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (value) async {
                                if (value == 'edit') {
                                  await _editTask(
                                    id: doc.id,
                                    title: title,
                                    description: description,
                                  );
                                } else if (value == 'delete') {
                                  await doc.reference.delete();
                                  await _showLocalNotification(
                                    'Task deleted',
                                    title,
                                  );
                                  unawaited(_notifyOtherDevices(
                                    'Task deleted',
                                    title,
                                  ));
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                    value: 'edit', child: Text('Edit')),
                                PopupMenuItem(
                                    value: 'delete', child: Text('Delete')),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            if (_fcmToken != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('Push notifications enabled',
                    style: Theme.of(context).textTheme.labelSmall),
              ),
          ],
        ),
      ),
    );
  }
}
