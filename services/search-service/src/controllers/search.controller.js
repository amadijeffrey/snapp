const prisma = require('../prisma');

// Prisma's query builder has no equivalent of pg_trgm's `%` similarity operator
// or similarity(), so these two queries use $queryRaw. Values are interpolated
// via Prisma's tagged-template parameterization (safe — not string concatenation).
async function searchUsers(q, limit) {
  return prisma.$queryRaw`
    SELECT id, username, "displayName", "avatarUrl",
           GREATEST(similarity(username, ${q}), similarity(COALESCE("displayName", ''), ${q})) AS score
    FROM "SearchableUser"
    WHERE username % ${q} OR "displayName" % ${q}
    ORDER BY score DESC
    LIMIT ${limit}
  `;
}

async function searchPosts(q, limit) {
  return prisma.$queryRaw`
    SELECT id, "authorId", "authorUsername", caption, "imageUrl", "postCreatedAt",
           similarity(COALESCE(caption, ''), ${q}) AS score
    FROM "SearchablePost"
    WHERE caption % ${q}
    ORDER BY score DESC
    LIMIT ${limit}
  `;
}

async function search(req, res) {
  const q = (req.query.q || '').trim();
  if (!q) {
    return res.status(400).json({ error: 'q query param is required' });
  }

  const type = req.query.type || 'all';
  const limit = Math.min(Number(req.query.limit) || 20, 50);

  const result = {};
  if (type === 'users' || type === 'all') {
    result.users = await searchUsers(q, limit);
  }
  if (type === 'posts' || type === 'all') {
    result.posts = await searchPosts(q, limit);
  }

  return res.json(result);
}

module.exports = { search };
