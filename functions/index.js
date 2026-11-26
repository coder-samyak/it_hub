const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');

initializeApp();

exports.notifyTaskChanges = onDocumentWritten('tasks/{taskId}', async (event) => {
  const before = event.data?.before.exists ? event.data.before.data() : null;
  const after = event.data?.after.exists ? event.data.after.data() : null;
  const task = after || before;
  if (!task?.userId) return;

  let title;
  let body;
  if (before === null) {
    title = 'Task added';
    body = after.title || 'A new task is on your list.';
  } else if (after === null) {
    title = 'Task deleted';
    body = before.title || 'A task was removed.';
  } else if (before.isCompleted !== after.isCompleted) {
    title = after.isCompleted ? 'Task completed' : 'Task reopened';
    body = after.title || 'Your task status changed.';
  } else {
    title = 'Task updated';
    body = after.title || 'A task on your list was updated.';
  }

  const devices = await getFirestore()
    .collection('users')
    .doc(task.userId)
    .collection('devices')
    .get();
  const tokens = devices.docs.map((doc) => doc.id);
  if (tokens.length === 0) return;

  const response = await getMessaging().sendEachForMulticast({
    tokens,
    notification: { title, body },
    data: {
      taskId: event.params.taskId,
      title,
      body,
    },
    android: { priority: 'high', notification: { channelId: 'task_updates' } },
  });

  const invalidCodes = new Set([
    'messaging/invalid-registration-token',
    'messaging/registration-token-not-registered',
  ]);
  await Promise.all(response.responses.map((result, index) => {
    if (result.success || !invalidCodes.has(result.error?.code)) return null;
    return devices.docs[index].ref.delete();
  }));
});
