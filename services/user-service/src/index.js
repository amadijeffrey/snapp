require('dotenv').config();
const express = require('express');
const authRoutes = require('./routes/auth.routes');
const userRoutes = require('./routes/user.routes');

process.on('unhandledRejection', (err) => console.error('[user-service] unhandled rejection:', err));
process.on('uncaughtException', (err) => console.error('[user-service] uncaught exception:', err));

const app = express();
app.use(express.json());

app.get('/health', (req, res) => res.json({ status: 'ok' }));
app.use('/auth', authRoutes);
app.use('/users', userRoutes);

// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  console.error(err);
  res.status(500).json({ error: 'internal server error' });
});

const port = process.env.PORT || 4001;
app.listen(port, () => {
  console.log(`user-service listening on port ${port}`);
});
