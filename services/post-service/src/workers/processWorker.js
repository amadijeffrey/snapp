require('dotenv').config();
const prisma = require('../prisma');
const gcs = require('../storage/gcs');
const { subscribeToUploads } = require('../storage/pubsub');
const { runPipeline } = require('../processing/pipeline');
const publishers = require('../events/publishers');

process.on('unhandledRejection', (err) => console.error('[process-worker] unhandled rejection:', err));
process.on('uncaughtException', (err) => console.error('[process-worker] uncaught exception:', err));

async function handleUploadedObject(uploadObjectPath) {
  const postId = gcs.postIdFromUploadPath(uploadObjectPath);

  try {
    // GCS itself confirmed the object exists (that's what triggered this),
    // so this is the first point we can trust the upload actually happened.
    await prisma.post.update({ where: { id: postId }, data: { status: 'processing' } });

    const original = await gcs.downloadObject(uploadObjectPath);
    const { buffer, contentType } = await runPipeline(original);

    const finalObjectPath = gcs.finalObjectPath(postId);
    await gcs.uploadBuffer(finalObjectPath, buffer, contentType);

    await publishers.postImageProcessed({ postId, finalObjectPath });
  } catch (err) {
    console.error(`[process-worker] failed to process post ${postId}:`, err.message);
    await publishers.postProcessingFailed({ postId, reason: err.message });
    throw err; // let Pub/Sub redeliver the message for inspection/retry
  }
}

function main() {
  subscribeToUploads(handleUploadedObject);
  console.log('[process-worker] listening for GCS upload notifications via Pub/Sub');
}

main();
