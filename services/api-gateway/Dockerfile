# Build with repo root as context: docker build -f services/api-gateway/Dockerfile -t postcards-api-gateway .
# Needed because @postcards/auth is an npm workspace package (symlinked, not
# published) — a context scoped to this service alone couldn't resolve it.

FROM node:20-alpine AS build
WORKDIR /app

# Every workspace's package.json up front (not full source yet) so npm can
# resolve the whole workspace graph and this layer stays cached unless a
# package.json actually changes.
COPY package.json package-lock.json ./
COPY packages/event-bus/package.json packages/event-bus/package.json
COPY packages/auth/package.json packages/auth/package.json
COPY services/user-service/package.json services/user-service/package.json
COPY services/post-service/package.json services/post-service/package.json
COPY services/timeline-service/package.json services/timeline-service/package.json
COPY services/search-service/package.json services/search-service/package.json
COPY services/api-gateway/package.json services/api-gateway/package.json

RUN npm ci --workspace=services/api-gateway

COPY packages/auth packages/auth
COPY services/api-gateway services/api-gateway

# ---- Runtime stage: no devDependencies, smaller image ----
FROM node:20-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production

COPY package.json package-lock.json ./
COPY packages/event-bus/package.json packages/event-bus/package.json
COPY packages/auth/package.json packages/auth/package.json
COPY services/user-service/package.json services/user-service/package.json
COPY services/post-service/package.json services/post-service/package.json
COPY services/timeline-service/package.json services/timeline-service/package.json
COPY services/search-service/package.json services/search-service/package.json
COPY services/api-gateway/package.json services/api-gateway/package.json

RUN npm ci --omit=dev --workspace=services/api-gateway

COPY --from=build /app/packages ./packages
COPY --from=build /app/services/api-gateway ./services/api-gateway

WORKDIR /app/services/api-gateway
USER node
EXPOSE 4000
CMD ["node", "src/index.js"]
