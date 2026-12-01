const { PubSub } = require('@google-cloud/pubsub');

const pubsub = new PubSub();

// GCS fires a notification for every object written to the bucket, including
// the process worker's own writes to the final prefix. Only react to
// successful uploads under the staging prefix, or we'd reprocess our own
// output in an infinite loop.
function isRelevantUploadEvent(message) {
  const uploadPrefix = `${process.env.GCS_UPLOAD_PREFIX || 'uploads'}/`;
  const { eventType, objectId } = message.attributes || {};
  return eventType === 'OBJECT_FINALIZE' && !!objectId && objectId.startsWith(uploadPrefix);
}

// handler receives the uploaded object's path and resolves when done; it
// should throw to have the message nacked and redelivered.
function subscribeToUploads(handler) {
  const subscriptionName = process.env.GCS_PUBSUB_SUBSCRIPTION;
  if (!subscriptionName) throw new Error('GCS_PUBSUB_SUBSCRIPTION is not set');

  const subscription = pubsub.subscription(subscriptionName);

  subscription.on('message', async (message) => {
    if (!isRelevantUploadEvent(message)) {
      message.ack();
      return;
    }

    try {
      await handler(message.attributes.objectId);
      message.ack();
    } catch (err) {
      console.error('[process-worker] failed handling pubsub message:', err);
      message.nack();
    }
  });

  subscription.on('error', (err) => {
    console.error('[process-worker] pubsub subscription error:', err);
  });

  return subscription;
}

module.exports = { subscribeToUploads };
