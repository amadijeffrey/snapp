const amqplib = require('amqplib');

const EVENTS = {
  USER_CREATED: 'user.created',
  USER_UPDATED: 'user.updated',
  USER_FOLLOWED: 'user.followed',
  USER_UNFOLLOWED: 'user.unfollowed',
  POST_IMAGE_PROCESSED: 'post.image.processed',
  POST_PROCESSING_FAILED: 'post.processing.failed',
  POST_CREATED: 'post.created',
  POST_DELETED: 'post.deleted',
};

const EXCHANGE = process.env.RABBITMQ_EXCHANGE || 'postcards.events';
const DEAD_LETTER_EXCHANGE = `${EXCHANGE}.dlx`;

let connection;
let channel;

async function connect() {
  if (channel) return channel;

  const url = process.env.RABBITMQ_URL;
  if (!url) throw new Error('RABBITMQ_URL is not set');

  connection = await amqplib.connect(url);
  channel = await connection.createChannel();

  await channel.assertExchange(EXCHANGE, 'topic', { durable: true });
  await channel.assertExchange(DEAD_LETTER_EXCHANGE, 'topic', { durable: true });

  connection.on('close', () => {
    channel = null;
    connection = null;
  });

  return channel;
}

async function publish(routingKey, payload) {
  const ch = await connect();
  const body = Buffer.from(JSON.stringify(payload));
  ch.publish(EXCHANGE, routingKey, body, { persistent: true, contentType: 'application/json' });
}

// Declares a queue (+ its DLQ) with the exact arguments subscribe() uses, so a
// queue can be pre-provisioned ahead of a consumer existing (e.g. to start
// capturing a backlog for a service that hasn't been built yet) without risking
// a later subscribe() call redeclaring it with mismatched arguments — RabbitMQ
// kills the channel on an argument mismatch rather than reconciling it.
async function ensureQueue(queueName, bindingPattern) {
  const ch = await connect();
  const dlQueue = `${queueName}.dlq`;

  await ch.assertQueue(dlQueue, { durable: true });
  await ch.bindQueue(dlQueue, DEAD_LETTER_EXCHANGE, bindingPattern);

  await ch.assertQueue(queueName, {
    durable: true,
    deadLetterExchange: DEAD_LETTER_EXCHANGE,
    deadLetterRoutingKey: bindingPattern,
  });
  await ch.bindQueue(queueName, EXCHANGE, bindingPattern);

  return ch;
}

async function subscribe(queueName, bindingPattern, handler) {
  const ch = await ensureQueue(queueName, bindingPattern);
  await ch.prefetch(10);

  ch.consume(queueName, async (msg) => {
    if (!msg) return;
    try {
      const payload = JSON.parse(msg.content.toString());
      await handler(payload, msg);
      ch.ack(msg);
    } catch (err) {
      console.error(`[event-bus] handler for queue "${queueName}" failed, dead-lettering message:`, err);
      // requeue=false routes the message to the dead-letter exchange/queue above
      ch.nack(msg, false, false);
    }
  });
}

module.exports = { connect, publish, subscribe, ensureQueue, EVENTS, EXCHANGE };
