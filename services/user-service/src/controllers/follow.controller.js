const prisma = require('../prisma');
const publishers = require('../events/publishers');

async function follow(req, res) {
  const followerId = req.user.sub;
  const followeeId = req.params.id;

  if (followerId === followeeId) {
    return res.status(400).json({ error: 'cannot follow yourself' });
  }

  const followee = await prisma.user.findUnique({ where: { id: followeeId } });
  if (!followee) {
    return res.status(404).json({ error: 'user not found' });
  }

  const existing = await prisma.follow.findUnique({
    where: { followerId_followeeId: { followerId, followeeId } },
  });
  if (existing) {
    return res.status(200).json({ following: true });
  }

  await prisma.follow.create({ data: { followerId, followeeId } });
  await publishers.userFollowed({ followerId, followeeId });

  return res.status(201).json({ following: true });
}

async function unfollow(req, res) {
  const followerId = req.user.sub;
  const followeeId = req.params.id;

  const existing = await prisma.follow.findUnique({
    where: { followerId_followeeId: { followerId, followeeId } },
  });
  if (!existing) {
    return res.status(200).json({ following: false });
  }

  await prisma.follow.delete({ where: { id: existing.id } });
  await publishers.userUnfollowed({ followerId, followeeId });

  return res.status(200).json({ following: false });
}

module.exports = { follow, unfollow };
