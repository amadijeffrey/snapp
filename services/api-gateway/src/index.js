require('dotenv').config();
const express = require('express');
const cors = require('cors');
const { createProxyMiddleware } = require('http-proxy-middleware');
const { authMiddleware } = require('@postcards/auth');
const { generalLimiter, authLimiter } = require('./middleware/rateLimiters');
const { attachIamIdToken } = require('./middleware/iamIdToken');

process.on('unhandledRejection', (err) => console.error('[api-gateway] unhandled rejection:', err));
process.on('uncaughtException', (err) => console.error('[api-gateway] uncaught exception:', err));

const app = express();

// Cloud Run sits behind Google's front end, which sets X-Forwarded-For —
// without trusting it, express-rate-limit and req.ip would key everything
// off Cloud Run's own edge IP instead of the real client.
app.set('trust proxy', 1);

const corsOrigin = process.env.CORS_ORIGIN || '*';
app.use(cors({ origin: corsOrigin === '*' ? '*' : corsOrigin.split(',') }));

app.get('/health', (req, res) => res.json({ status: 'ok' }));

app.use(generalLimiter);

function onProxyError(err, req, res) {
  console.error(`[api-gateway] proxy error for ${req.method} ${req.originalUrl}:`, err.message);
  if (!res.headersSent) {
    res.status(502).json({ error: 'upstream service unavailable' });
  }
}

// Once a backend requires its own Cloud Run IAM invoker check, `Authorization`
// on the outgoing request has to carry the gateway's Google-signed ID token
// (checked by Cloud Run's front end before the request reaches the backend
// container at all) — so the caller's actual JWT gets moved to
// `X-User-Authorization` instead, which @postcards/auth's authMiddleware
// reads in preference to `Authorization`. req.iamAuthorizationHeader is only
// set (by attachIamIdToken) when running on Cloud Run; locally this is a
// no-op and Authorization passes through untouched, same as before.
function onProxyReq(proxyReq, req) {
  if (!req.iamAuthorizationHeader) return;
  const userAuth = proxyReq.getHeader('authorization');
  if (userAuth) proxyReq.setHeader('x-user-authorization', userAuth);
  proxyReq.setHeader('authorization', req.iamAuthorizationHeader);
}

// Returns [idTokenMiddleware, proxyMiddleware] — both are needed on every
// route proxied to that target, including "public" app routes (e.g.
// GET /search): the ID token authorizes the gateway itself to invoke the
// backend at all, independently of whether the end user is authenticated.
function buildProxy(target) {
  const proxy = createProxyMiddleware({ target, changeOrigin: true, logLevel: 'warn', onError: onProxyError, onProxyReq });
  return [attachIamIdToken(target), proxy];
}

const userService = buildProxy(process.env.USER_SERVICE_URL || 'http://localhost:4001');
const postService = buildProxy(process.env.POST_SERVICE_URL || 'http://localhost:4002');
const timelineService = buildProxy(process.env.TIMELINE_SERVICE_URL || 'http://localhost:4003');
const searchService = buildProxy(process.env.SEARCH_SERVICE_URL || 'http://localhost:4004');

// Auth protection here mirrors each service's own router exactly (see
// services/*/src/routes/*.routes.js) — authMiddleware is the same fast-fail
// check those services run themselves. This is a performance/noise
// optimization (reject bad tokens before spending a backend invocation on
// them), not the real enforcement boundary: each service re-verifies the
// token independently and still owns its own authorization logic (e.g.
// "are you the author of this post"). Keep this list in sync if a route's
// auth requirement ever changes downstream.
//
// Protected routes are registered before the blanket prefix proxies below,
// since Express matches middleware in registration order — otherwise the
// catch-all would hand them off unauthenticated.

// --- user-service (/auth, /users) ---
app.patch('/users/me', authMiddleware, ...userService);
app.post('/users/:id/follow', authMiddleware, ...userService);
app.delete('/users/:id/follow', authMiddleware, ...userService);
app.use('/auth', authLimiter, ...userService); // POST /register, /login — both public
app.use('/users', ...userService); // GET /users/:id — public

// --- post-service (/posts) ---
app.post('/posts/presign', authMiddleware, ...postService);
app.delete('/posts/:id', authMiddleware, ...postService);
app.use('/posts', ...postService); // GET /posts/:id, GET /posts?authorId= — public

// --- timeline-service (/timeline) ---
app.use('/timeline', authMiddleware, ...timelineService); // entire router requires auth

// --- search-service (/search) ---
app.use('/search', ...searchService); // public

app.use((req, res) => res.status(404).json({ error: 'not found' }));

// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  console.error(err);
  res.status(500).json({ error: 'internal server error' });
});

const port = process.env.PORT || 4000;
app.listen(port, () => {
  console.log(`api-gateway listening on port ${port}`);
});
