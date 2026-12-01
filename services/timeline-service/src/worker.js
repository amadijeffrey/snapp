require('dotenv').config();
const { subscribe, EVENTS } = require('@postcards/event-bus');
const consumers = require('./events/consumers');

process.on('unhandledRejection', (err) => console.error('[timeline-worker] unhandled rejection:', err));
process.on('uncaughtException', (err) => console.error('[timeline-worker] uncaught exception:', err));

async function main() {
  await subscribe('timeline-service.user-created', EVENTS.USER_CREATED, consumers.handleUserUpsert);
  await subscribe('timeline-service.user-updated', EVENTS.USER_UPDATED, consumers.handleUserUpsert);
  await subscribe('timeline-service.user-followed', EVENTS.USER_FOLLOWED, consumers.handleUserFollowed);
  await subscribe('timeline-service.user-unfollowed', EVENTS.USER_UNFOLLOWED, consumers.handleUserUnfollowed);
  await subscribe('timeline-service.post-created', EVENTS.POST_CREATED, consumers.handlePostCreated);
  await subscribe('timeline-service.post-deleted', EVENTS.POST_DELETED, consumers.handlePostDeleted);
  console.log('[timeline-worker] listening for user.*, post.created, post.deleted');
}

main().catch((err) => {
  console.error('[timeline-worker] fatal error', err);
  process.exit(1);
});
