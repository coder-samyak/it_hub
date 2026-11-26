const { getApps, initializeApp, cert } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');

function getFirebaseApp() {
  if (getApps().length) return getApps()[0];
  const serviceAccount = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (!serviceAccount) throw new Error('FIREBASE_SERVICE_ACCOUNT is missing');
  return initializeApp({ credential: cert(JSON.parse(serviceAccount)) });
}

module.exports = async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'POST required' });
  }

  try {
    const authorization = req.headers.authorization || '';
    const match = authorization.match(/^Bearer\s+(.+)$/i);
    if (!match) return res.status(401).json({ error: 'Sign-in required' });

    const app = getFirebaseApp();
    const user = await getAuth(app).verifyIdToken(match[1]);
    const { title, body, sourceToken } = req.body || {};
    if (typeof title !== 'string' || typeof body !== 'string' ||
        title.length > 120 || body.length > 180) {
      return res.status(400).json({ error: 'Invalid notification content' });
    }

    const db = getFirestore(app);
    const deviceSnapshot = await db.collection('users').doc(user.uid)
      .collection('devices').get();
    const deviceDocs = deviceSnapshot.docs.filter((doc) => doc.id !== sourceToken);
    const tokens = deviceDocs.map((doc) => doc.id).slice(0, 500);
    if (!tokens.length) return res.status(200).json({ sent: 0 });

    const result = await getMessaging(app).sendEachForMulticast({
      tokens,
      notification: { title, body },
      data: { title, body },
      android: {
        priority: 'high',
        notification: { channelId: 'task_updates' },
      },
    });

    const invalid = new Set([
      'messaging/invalid-registration-token',
      'messaging/registration-token-not-registered',
    ]);
    await Promise.all(result.responses.map((response, index) => {
      if (response.success || !invalid.has(response.error?.code)) return null;
      return deviceDocs[index].ref.delete();
    }));

    return res.status(200).json({ sent: result.successCount });
  } catch (error) {
    console.error('Notification API failed:', error.message);
    return res.status(500).json({ error: 'Notification could not be sent' });
  }
};
