const { GoogleAuth } = require('google-auth-library');

// K_SERVICE is set automatically by Cloud Run on every revision — absent
// locally and in docker-compose dev. Used as the sole signal for whether a
// Google-signed ID token is needed at all: locally, the 4 backends have no
// Cloud Run IAM invoker check in front of them, so there's nothing to attach.
const isCloudRun = Boolean(process.env.K_SERVICE);
const auth = isCloudRun ? new GoogleAuth() : null;
const idTokenClients = new Map(); // audience (backend URL) -> IdTokenClient promise

function getIdTokenClient(audience) {
  if (!idTokenClients.has(audience)) {
    idTokenClients.set(audience, auth.getIdTokenClient(audience));
  }
  return idTokenClients.get(audience);
}

// Express middleware: fetches (and lets the client cache/refresh) a Google
// ID token for `audience` and stashes it on req for the proxy's onProxyReq
// to attach — onProxyReq itself can't await, since http-proxy-middleware
// invokes it synchronously off a plain Node event.
function attachIamIdToken(audience) {
  if (!isCloudRun) {
    return (req, res, next) => next();
  }

  return async (req, res, next) => {
    try {
      const client = await getIdTokenClient(audience);
      const headers = await client.getRequestHeaders();
      req.iamAuthorizationHeader = headers.Authorization;
      next();
    } catch (err) {
      next(err);
    }
  };
}

module.exports = { attachIamIdToken };
