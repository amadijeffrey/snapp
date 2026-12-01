const { publish, EVENTS } = require('@postcards/event-bus');

function postImageProcessed({ postId, finalObjectPath }) {
  return publish(EVENTS.POST_IMAGE_PROCESSED, { postId, finalObjectPath });
}

function postProcessingFailed({ postId, reason }) {
  return publish(EVENTS.POST_PROCESSING_FAILED, { postId, reason });
}

function postCreated(post) {
  return publish(EVENTS.POST_CREATED, {
    id: post.id,
    authorId: post.authorId,
    caption: post.caption,
    imageUrl: post.imageUrl,
    createdAt: post.createdAt,
  });
}

function postDeleted({ postId }) {
  return publish(EVENTS.POST_DELETED, { postId });
}

module.exports = {
  postImageProcessed,
  postProcessingFailed,
  postCreated,
  postDeleted,
};
