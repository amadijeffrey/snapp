require('dotenv').config();
const express = require('express');
const timelineRoutes = require('./routes/timeline.routes');

process.on('unhandledRejection', (err) => console.error('[timeline-service] unhandled rejection:', err));
process.on('uncaughtException', (err) => console.error('[timeline-service] uncaught exception:', err));

const app = express();
app.use(express.json());

app.get('/health', (req, res) => res.json({ status: 'ok' }));
app.use('/timeline', timelineRoutes);

// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  console.error(err);
  res.status(500).json({ error: 'internal server error' });
});

const port = process.env.PORT || 4003;
app.listen(port, () => {
  console.log(`timeline-service listening on port ${port}`);
});
