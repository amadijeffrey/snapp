const prisma = require('../prisma');
const publishers = require('../events/publishers');

function toPublicProfile(user) {
  const { id, username, displayName, bio, avatarUrl, createdAt } = user;
  return { id, username, displayName, bio, avatarUrl, createdAt };
}

async function getById(req, res) {
  const user = await prisma.user.findUnique({ where: { id: req.params.id } });
  if (!user) {
    return res.status(404).json({ error: 'user not found' });
  }
  return res.json(toPublicProfile(user));
}

async function updateMe(req, res) {
  const { displayName, bio, avatarUrl } = req.body;

  const user = await prisma.user.update({
    where: { id: req.user.sub },
    data: { displayName, bio, avatarUrl },
  });

  await publishers.userUpdated(user);

  return res.json(toPublicProfile(user));
}

module.exports = { getById, updateMe };
