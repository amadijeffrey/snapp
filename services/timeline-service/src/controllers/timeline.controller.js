const prisma = require('../prisma');

async function getMyTimeline(req, res) {
  const ownerId = req.user.sub;
  const limit = Math.min(Number(req.query.limit) || 20, 50);
  const cursor = req.query.cursor;

  const entries = await prisma.timelineEntry.findMany({
    where: { ownerId },
    orderBy: { postCreatedAt: 'desc' },
    take: limit,
    ...(cursor ? { skip: 1, cursor: { id: cursor } } : {}),
  });

  const nextCursor = entries.length === limit ? entries[entries.length - 1].id : null;

  return res.json({ entries, nextCursor });
}

module.exports = { getMyTimeline };
