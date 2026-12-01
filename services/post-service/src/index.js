require('dotenv').config();
const express = require('express');
const postRoutes = require('./routes/post.routes');

// Some libraries (e.g. google-auth-library) emit raw 'error' events instead of
// rejecting a promise, which bypasses asyncHandler's .catch(). Without this,
// that single bad request takes down the whole process.
process.on('unhandledRejection', (err) => console.error('[post-service] unhandled rejection:', err));
process.on('uncaughtException', (err) => console.error('[post-service] uncaught exception:', err));

const app = express();
app.use(express.json());

app.get('/health', (req, res) => res.json({ status: 'ok' }));
app.use('/posts', postRoutes);

// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  console.error(err);
  res.status(500).json({ error: 'internal server error' });
});

const port = process.env.PORT || 4002;
app.listen(port, () => {
  console.log(`post-service API listening on port ${port}`);
});
