# it_hub - TaskMate

One Flutter app combining email/password and Google authentication with a per-user, real-time Firestore task list. Firebase Cloud Messaging sends task create, edit, completion, and delete notifications in the background; local notifications show them while the app is open.

## Firebase setup

1. Install Flutter and Node.js 20. Create a Firebase project, add Android and (if needed) iOS apps, and enable **Email/Password** and **Google** under Authentication → Sign-in method. For Android Google sign-in, register the debug and release SHA-1/SHA-256 fingerprints in Firebase and download the updated `google-services.json`.
2. Generate the Flutter platform folders if needed: `flutter create --platforms=android,ios,web .`.
3. Install FlutterFire CLI, then run `flutterfire configure`. Select the Firebase project and Android/iOS platforms. This adds the platform config and Gradle integration. Follow the CLI output for any additional platform-specific steps.
4. Enable Cloud Firestore. Deploy the included owner-only rules and query index: `firebase deploy --only firestore:rules,firestore:indexes`.
5. For automatic task-change push without Firebase Blaze, follow [`notification-api/README.md`](notification-api/README.md) to deploy the Node.js notification API on Vercel and rebuild the APK with its URL. The alternative Firestore-triggered Firebase Function in `functions/` requires Blaze and is not needed when using Vercel.
6. Run `flutter pub get` and launch on a configured Android or iOS device. Grant notification permission when prompted.

On iOS, enable Push Notifications and Background Modes (Remote notifications) in the Runner target, and upload an APNs authentication key in Firebase project settings. Web push requires a web service worker and VAPID key; this app's notification implementation targets Android/iOS.

## Features

- Registration, sign-in, Google sign-in, password reset, and sign-out.
- Helpful Firebase authentication errors.
- Create, edit, complete, filter, and delete tasks. Firestore snapshots update the list live.
- Task documents are stored at `tasks/{taskId}` with `title`, `description`, `isCompleted`, `createdAt`, and `userId`.
- FCM device tokens are stored under `users/{uid}/devices/{token}`. The Vercel API sends a push to that user's other registered devices after task create, edit, completion, or deletion in the app. Background notification payloads are displayed by the OS; foreground messages use local notifications.

## Uninstall behavior

A phone cannot display a notification from an app after the user uninstalls it: the app and its notification registration are removed by the OS. FCM may later report a token as invalid when a sender tries to use it, and the included function prunes invalid tokens, but there is no way to notify that same uninstalled app on that phone. This app also does not send a notification merely because a user signs in; pushes are triggered by creating a task.
