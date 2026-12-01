const bcrypt = require('bcryptjs');
const { signToken } = require('@postcards/auth');
const prisma = require('../prisma');
const publishers = require('../events/publishers');

function toPublicUser(user) {
  const { passwordHash, ...publicUser } = user;
  return publicUser;
}

async function register(req, res) {
  const { email, username, password, displayName } = req.body;

  if (!email || !username || !password) {
    return res.status(400).json({ error: 'email, username and password are required' });
  }

  const existing = await prisma.user.findFirst({
    where: { OR: [{ email }, { username }] },
  });
  if (existing) {
    return res.status(409).json({ error: 'email or username already in use' });
  }

  const passwordHash = await bcrypt.hash(password, 10);
  const user = await prisma.user.create({
    data: { email, username, passwordHash, displayName },
  });

  await publishers.userCreated(user);

  const token = signToken({ sub: user.id, username: user.username });
  return res.status(201).json({ token, user: toPublicUser(user) });
}

async function login(req, res) {
  const { email, password } = req.body;

  if (!email || !password) {
    return res.status(400).json({ error: 'email and password are required' });
  }

  const user = await prisma.user.findUnique({ where: { email } });
  if (!user) {
    return res.status(401).json({ error: 'invalid credentials' });
  }

  const valid = await bcrypt.compare(password, user.passwordHash);
  if (!valid) {
    return res.status(401).json({ error: 'invalid credentials' });
  }

  const token = signToken({ sub: user.id, username: user.username });
  return res.json({ token, user: toPublicUser(user) });
}

module.exports = { register, login };
