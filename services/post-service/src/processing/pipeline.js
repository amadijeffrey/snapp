const sharp = require('sharp');

const MAX_BYTES = 20 * 1024 * 1024; // 20MB
const MAX_DIMENSION = 2048;
const JPEG_QUALITY = 80;

async function validate(buffer) {
  if (buffer.length > MAX_BYTES) {
    throw new Error(`image exceeds max size of ${MAX_BYTES} bytes`);
  }

  const metadata = await sharp(buffer).metadata();
  if (!metadata.format) {
    throw new Error('could not determine image format — file may be corrupt or not an image');
  }

  return metadata;
}

// Placeholder for a real malware/content-moderation provider. Kept as its own
// step so a real scanner can be dropped in without touching the rest of the
// pipeline.
async function scanImage(_buffer) {
  return { safe: true };
}

async function resizeAndCompress(buffer) {
  return sharp(buffer)
    .rotate() // normalize orientation using EXIF, then strip it below
    .resize({ width: MAX_DIMENSION, height: MAX_DIMENSION, fit: 'inside', withoutEnlargement: true })
    .jpeg({ quality: JPEG_QUALITY })
    .toBuffer();
}

async function runPipeline(buffer) {
  await validate(buffer);

  const scanResult = await scanImage(buffer);
  if (!scanResult.safe) {
    throw new Error(`image failed security scan: ${scanResult.reason || 'unknown reason'}`);
  }

  const processedBuffer = await resizeAndCompress(buffer);
  return { buffer: processedBuffer, contentType: 'image/jpeg' };
}

module.exports = { runPipeline };
