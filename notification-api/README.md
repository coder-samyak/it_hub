# TaskMate notification API (Vercel)

This Node.js API receives authenticated task-change requests from the Flutter app and sends FCM pushes to the signed-in user's other registered devices. It uses Firebase Admin credentials only on the server. The source phone receives its existing local notification and is excluded from the remote push to avoid duplicates.

## Deploy

1. Create/sign in to a Vercel account. The Hobby plan is free for personal, non-commercial projects and has usage limits.
2. In Firebase Console → Project settings → Service accounts, generate a Firebase Admin SDK private key JSON. Keep it private; do not put it in the Flutter app, commit it, or send it in chat.
3. From this folder, run `npm install`, then `npx vercel` and follow the prompts to sign in and create the Vercel project.
4. In the new Vercel project, open Settings → Environment Variables. Add `FIREBASE_SERVICE_ACCOUNT` with the entire contents of the service-account JSON as its value. Select Production, save, then redeploy from Deployments.
5. Copy the deployed URL and append `/api/notify`.
6. From the Flutter project root, rebuild the APK with the URL:

   `flutter build apk --debug --dart-define=NOTIFICATION_API_URL=https://YOUR-VERCEL-DOMAIN.vercel.app/api/notify`

7. Install the rebuilt APK on both phones and sign in to the same Firebase account on both. Allow notifications. When one phone performs task CRUD, it shows a local notification and sends a push to the account's other registered phones.

FCM push delivery to other devices requires the Vercel API to be deployed and the APK to be built with its URL. Task changes made directly in the Firebase Console do not call this API. Vercel Hobby is subject to its current limits and personal-use terms; review the provider's plan before using this for commercial traffic.
