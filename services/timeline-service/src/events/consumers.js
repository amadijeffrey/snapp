const prisma = require('../prisma');

async function handleUserUpsert({ id, username, displayName, avatarUrl }) {
  await prisma.userProfile.upsert({
    where: { id },
    update: { username, displayName, avatarUrl },
    create: { id, username, displayName, avatarUrl },
  });
}

async function handleUserFollowed({ followerId, followeeId }) {
  await prisma.followEdge.upsert({
    where: { followerId_followeeId: { followerId, followeeId } },
    update: {},
    create: { followerId, followeeId },
  });
}

async function handleUserUnfollowed({ followerId, followeeId }) {
  await prisma.followEdge.deleteMany({ where: { followerId, followeeId } });
}

async function handlePostCreated(post) {
  const author = await prisma.userProfile.findUnique({ where: { id: post.authorId } });
  const follows = await prisma.followEdge.findMany({
    where: { followeeId: post.authorId },
    select: { followerId: true },
  });

  // A post lands on its author's own timeline too, not just followers'.
  const ownerIds = [...new Set([post.authorId, ...follows.map((f) => f.followerId)])];

  await prisma.timelineEntry.createMany({
    data: ownerIds.map((ownerId) => ({
      ownerId,
      postId: post.id,
      authorId: post.authorId,
      authorUsername: author?.username ?? null,
      authorAvatarUrl: author?.avatarUrl ?? null,
      caption: post.caption,
      imageUrl: post.imageUrl,
      postCreatedAt: new Date(post.createdAt),
    })),
    // post.created can be redelivered (e.g. the finalize-worker's own
    // idempotency guard only covers its own duplicate publish, not every
    // possible retry upstream) — skip rows that already exist for this
    // (owner, post) pair instead of erroring on the unique constraint.
    skipDuplicates: true,
  });
}

async function handlePostDeleted({ postId }) {
  await prisma.timelineEntry.deleteMany({ where: { postId } });
}

module.exports = {
  handleUserUpsert,
  handleUserFollowed,
  handleUserUnfollowed,
  handlePostCreated,
  handlePostDeleted,
};
