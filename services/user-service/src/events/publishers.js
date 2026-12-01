const { publish, EVENTS } = require('@postcards/event-bus');

function userCreated(user) {
  return publish(EVENTS.USER_CREATED, {
    id: user.id,
    email: user.email,
    username: user.username,
    displayName: user.displayName,
    avatarUrl: user.avatarUrl,
    createdAt: user.createdAt,
  });
}

function userUpdated(user) {
  return publish(EVENTS.USER_UPDATED, {
    id: user.id,
    username: user.username,
    displayName: user.displayName,
    bio: user.bio,
    avatarUrl: user.avatarUrl,
    updatedAt: user.updatedAt,
  });
}

function userFollowed({ followerId, followeeId }) {
  return publish(EVENTS.USER_FOLLOWED, { followerId, followeeId });
}

function userUnfollowed({ followerId, followeeId }) {
  return publish(EVENTS.USER_UNFOLLOWED, { followerId, followeeId });
}

module.exports = { userCreated, userUpdated, userFollowed, userUnfollowed };
