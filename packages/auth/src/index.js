const jwt = require('jsonwebtoken');

function getSecret() {
  const secret = process.env.JWT_SECRET;
  if (!secret) throw new Error('JWT_SECRET is not set');
  return secret;
}

function signToken(payload, options = {}) {
  return jwt.sign(payload, getSecret(), { expiresIn: '7d', ...options });
}

function verifyToken(token) {
  return jwt.verify(token, getSecret());
}

function authMiddleware(req, res, next) {
  // Behind the API gateway, `Authorization` carries Cloud Run's own IAM
  // invoker check (a Google-signed ID token, verified before the request
  // ever reaches this code) — the gateway forwards the real caller's JWT as
  // `X-User-Authorization` instead. Falling back to `Authorization` keeps
  // this working unchanged for local dev and any direct, non-gateway call.
  const header = req.headers['x-user-authorization'] || req.headers.authorization || '';
  const [scheme, token] = header.split(' ');

  if (scheme !== 'Bearer' || !token) {
    return res.status(401).json({ error: 'Missing or malformed Authorization header' });
  }

  try {
    req.user = verifyToken(token);
    next();
  } catch (err) {
    return res.status(401).json({ error: 'Invalid or expired token' });
  }
}

module.exports = { signToken, verifyToken, authMiddleware };
