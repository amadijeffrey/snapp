const prisma = require('../prisma');
const gcs = require('../storage/gcs');
const publishers = require('../events/publishers');

async function presign(req, res) {
  const { caption, filename, contentType } = req.body;

  if (!filename) {
    return res.status(400).json({ error: 'filename is required' });
  }

  const post = await prisma.post.create({
    data: { authorId: req.user.sub, caption, status: 'pending_upload' },
  });

  const uploadObjectPath = gcs.uploadObjectPath(post.id, filename);
  const uploadUrl = await gcs.getUploadSignedUrl(uploadObjectPath, contentType);

  return res.status(201).json({ postId: post.id, uploadUrl, uploadObjectPath });
}

async function getById(req, res) {
  const post = await prisma.post.findUnique({ where: { id: req.params.id } });
  if (!post) {
    return res.status(404).json({ error: 'post not found' });
  }
  return res.json(post);
}

async function listByAuthor(req, res) {
  const { authorId } = req.query;
  if (!authorId) {
    return res.status(400).json({ error: 'authorId query param is required' });
  }

  const posts = await prisma.post.findMany({
    where: { authorId, status: 'published' },
    orderBy: { createdAt: 'desc' },
  });

  return res.json(posts);
}

async function remove(req, res) {
  const post = await prisma.post.findUnique({ where: { id: req.params.id } });
  if (!post) {
    return res.status(404).json({ error: 'post not found' });
  }
  if (post.authorId !== req.user.sub) {
    return res.status(403).json({ error: 'not the author of this post' });
  }

  await prisma.post.delete({ where: { id: post.id } });

  if (post.imageUrl) {
    await gcs.deleteObject(gcs.finalObjectPath(post.id));
  }

  await publishers.postDeleted({ postId: post.id });

  return res.status(204).send();
}

module.exports = { presign, getById, listByAuthor, remove };
