// Express 4 doesn't forward rejected promises from async handlers to next() on
// its own — without this, a thrown/rejected error just hangs the request.
module.exports = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);
