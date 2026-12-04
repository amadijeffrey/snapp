require('dotenv').config();
const { subscribe, EVENTS } = require('@postcards/event-bus');
const consumers = require('./events/consumers');

process.on('unhandledRejection', (err) => console.error('[search-worker] unhandled rejection:', err));
process.on('uncaughtException', (err) => console.error('[search-worker] uncaught exception:', err));

// Queue names here match scripts/provision-search-queues.js exactly — those
// queues were pre-created before this worker existed, so they may already
// hold a backlog of events waiting to be drained.
async function main() {
  await subscribe('search-service.user-created', EVENTS.USER_CREATED, consumers.handleUserUpsert);
  await subscribe('search-service.user-updated', EVENTS.USER_UPDATED, consumers.handleUserUpsert);
  await subscribe('search-service.post-created', EVENTS.POST_CREATED, consumers.handlePostCreated);
  await subscribe('search-service.post-deleted', EVENTS.POST_DELETED, consumers.handlePostDeleted);
  console.log('[search-worker] listening for user.created, user.updated, post.created, post.deleted');
}

main().catch((err) => {
  console.error('[search-worker] fatal error', err);
  process.exit(1);
});
