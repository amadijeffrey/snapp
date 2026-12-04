require('dotenv').config();
const express = require('express');
const searchRoutes = require('./routes/search.routes');

process.on('unhandledRejection', (err) => console.error('[search-service] unhandled rejection:', err));
process.on('uncaughtException', (err) => console.error('[search-service] uncaught exception:', err));

const app = express();
app.use(express.json());

app.get('/health', (req, res) => res.json({ status: 'ok' }));
app.use('/search', searchRoutes);

// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  console.error(err);
  res.status(500).json({ error: 'internal server error' });
});

const port = process.env.PORT || 4004;
app.listen(port, () => {
  console.log(`search-service listening on port ${port}`);
});
