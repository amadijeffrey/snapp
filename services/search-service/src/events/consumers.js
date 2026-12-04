const prisma = require('../prisma');

async function handleUserUpsert({ id, username, displayName, avatarUrl }) {
  await prisma.searchableUser.upsert({
    where: { id },
    update: { username, displayName, avatarUrl },
    create: { id, username, displayName, avatarUrl },
  });
}

async function handlePostCreated(post) {
  const author = await prisma.searchableUser.findUnique({ where: { id: post.authorId } });

  await prisma.searchablePost.upsert({
    where: { id: post.id },
    update: {
      authorId: post.authorId,
      authorUsername: author?.username ?? null,
      caption: post.caption,
      imageUrl: post.imageUrl,
      postCreatedAt: new Date(post.createdAt),
    },
    create: {
      id: post.id,
      authorId: post.authorId,
      authorUsername: author?.username ?? null,
      caption: post.caption,
      imageUrl: post.imageUrl,
      postCreatedAt: new Date(post.createdAt),
    },
  });
}

async function handlePostDeleted({ postId }) {
  await prisma.searchablePost.deleteMany({ where: { id: postId } });
}

module.exports = { handleUserUpsert, handlePostCreated, handlePostDeleted };
