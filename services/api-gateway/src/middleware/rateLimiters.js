const { rateLimit } = require('express-rate-limit');

// In-memory store (the default when no `store` option is given) — correct
// only as long as the gateway runs as a single instance. If this ever runs
// with more than one Cloud Run instance, each instance keeps its own
// counter and the effective limit multiplies by instance count. Move to a
// shared store (e.g. Memorystore/Redis) before raising max instances above 1.
const generalLimiter = rateLimit({
  windowMs: Number(process.env.RATE_LIMIT_WINDOW_MS) || 60_000,
  limit: Number(process.env.RATE_LIMIT_MAX) || 120,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'too many requests, slow down' },
});

// Stricter limit on /auth/register and /auth/login specifically, to blunt
// credential-stuffing/brute-force attempts — stacks on top of generalLimiter.
const authLimiter = rateLimit({
  windowMs: Number(process.env.AUTH_RATE_LIMIT_WINDOW_MS) || 15 * 60_000,
  limit: Number(process.env.AUTH_RATE_LIMIT_MAX) || 10,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'too many auth attempts, try again later' },
});

module.exports = { generalLimiter, authLimiter };
