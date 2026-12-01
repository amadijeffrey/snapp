const { Storage } = require('@google-cloud/storage');

const storage = new Storage();

function bucket() {
  const bucketName = process.env.GCS_BUCKET;
  if (!bucketName) throw new Error('GCS_BUCKET is not set');
  return storage.bucket(bucketName);
}

function uploadObjectPath(postId, filename) {
  return `${process.env.GCS_UPLOAD_PREFIX || 'uploads'}/${postId}/${filename}`;
}

// A post has exactly one final image, so postId alone is a sufficient key —
// no need to also nest it in a same-named directory.
function finalObjectPath(postId) {
  return `${process.env.GCS_FINAL_PREFIX || 'posts'}/${postId}.jpg`;
}

// Reverses uploadObjectPath(postId, filename) -> "uploads/{postId}/{filename}"
function postIdFromUploadPath(objectPath) {
  const prefix = `${process.env.GCS_UPLOAD_PREFIX || 'uploads'}/`;
  return objectPath.slice(prefix.length).split('/')[0];
}

async function getUploadSignedUrl(objectPath, contentType) {
  const expiryMinutes = Number(process.env.GCS_SIGNED_URL_EXPIRY_MINUTES || 15);
  const [url] = await bucket().file(objectPath).getSignedUrl({
    version: 'v4',
    action: 'write',
    expires: Date.now() + expiryMinutes * 60 * 1000,
    contentType,
  });
  return url;
}

async function downloadObject(objectPath) {
  const [buffer] = await bucket().file(objectPath).download();
  return buffer;
}

function publicUrl(objectPath) {
  return `https://storage.googleapis.com/${bucket().name}/${objectPath}`;
}

async function uploadBuffer(objectPath, buffer, contentType) {
  const file = bucket().file(objectPath);
  await file.save(buffer, { contentType, resumable: false });
  return publicUrl(objectPath);
}

async function deleteObject(objectPath) {
  try {
    await bucket().file(objectPath).delete();
  } catch (err) {
    if (err.code !== 404) throw err;
  }
}

module.exports = {
  uploadObjectPath,
  finalObjectPath,
  postIdFromUploadPath,
  getUploadSignedUrl,
  downloadObject,
  uploadBuffer,
  deleteObject,
  publicUrl,
};
