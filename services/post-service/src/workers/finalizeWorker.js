require('dotenv').config();
const { subscribe, EVENTS } = require('@postcards/event-bus');
const prisma = require('../prisma');
const gcs = require('../storage/gcs');
const publishers = require('../events/publishers');

process.on('unhandledRejection', (err) => console.error('[finalize-worker] unhandled rejection:', err));
process.on('uncaughtException', (err) => console.error('[finalize-worker] uncaught exception:', err));

async function handleImageProcessed({ postId, finalObjectPath }) {
  const existing = await prisma.post.findUnique({ where: { id: postId } });
  if (!existing) {
    throw new Error(`post ${postId} not found`);
  }

  // Pub/Sub (upstream of the process worker) is at-least-once delivery: a
  // crash between publishing this event and acking its trigger message
  // replays the whole pipeline, including this publish. Without this guard
  // we'd re-publish post.created and double-notify every downstream
  // consumer for the same post.
  if (existing.status === 'published') {
    console.log(`[finalize-worker] post ${postId} already published, skipping duplicate`);
    return;
  }

  const imageUrl = gcs.publicUrl(finalObjectPath);

  const post = await prisma.post.update({
    where: { id: postId },
    data: { imageUrl, status: 'published' },
  });

  await publishers.postCreated(post);
}

async function handleProcessingFailed({ postId, reason }) {
  console.error(`[finalize-worker] post ${postId} failed processing:`, reason);
  await prisma.post.update({ where: { id: postId }, data: { status: 'failed' } });
}

async function main() {
  await subscribe('post-service.finalize-processed', EVENTS.POST_IMAGE_PROCESSED, handleImageProcessed);
  await subscribe('post-service.finalize-failed', EVENTS.POST_PROCESSING_FAILED, handleProcessingFailed);
  console.log('[finalize-worker] listening for post.image.processed and post.processing.failed');
}

main().catch((err) => {
  console.error('[finalize-worker] fatal error', err);
  process.exit(1);
});
