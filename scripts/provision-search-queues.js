// One-off: pre-provisions search-service's RabbitMQ queues before search-service
// itself exists, so events published from now on get captured and wait as a
// backlog instead of being dropped (RabbitMQ has no durable log — a queue has to
// exist *before* a message is published for that queue to receive a copy of it).
// Safe to re-run; ensureQueue() is idempotent (same arguments every time).
require('dotenv').config();
const { ensureQueue, EVENTS } = require('../packages/event-bus/src');

const QUEUES = [
  ['search-service.user-created', EVENTS.USER_CREATED],
  ['search-service.user-updated', EVENTS.USER_UPDATED],
  ['search-service.post-created', EVENTS.POST_CREATED],
  ['search-service.post-deleted', EVENTS.POST_DELETED],
];

async function main() {
  for (const [queueName, bindingPattern] of QUEUES) {
    await ensureQueue(queueName, bindingPattern);
    console.log(`provisioned ${queueName} <- ${bindingPattern}`);
  }
  process.exit(0);
}

main().catch((err) => {
  console.error('failed to provision search-service queues:', err);
  process.exit(1);
});
