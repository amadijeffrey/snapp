# Build with repo root as context: docker build -f services/user-service/Dockerfile -t postcards-user-service .
# Needed because @postcards/event-bus and @postcards/auth are npm workspace
# packages (symlinked, not published) — a context scoped to this service alone
# couldn't resolve them.

FROM node:20-alpine AS build
WORKDIR /app

# Prisma's query engine binary needs OpenSSL, which node:20-alpine doesn't ship
# by default — without this, `prisma generate` can't detect the right engine
# variant to use (silently defaults to a guess that may not match).
RUN apk add --no-cache openssl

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

RUN npm ci --workspace=services/user-service

# Now the real source, and generate the Prisma client this service needs
# (gitignored — only ever produced locally or here, during the build).
COPY packages/event-bus packages/event-bus
COPY packages/auth packages/auth
COPY services/user-service services/user-service

WORKDIR /app/services/user-service
RUN npx prisma generate

# ---- Runtime stage: no devDependencies, no prisma CLI, smaller image ----
FROM node:20-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production

# Same reason as the build stage — the already-generated engine binary we copy
# in below needs this shared library present to actually load at runtime.
RUN apk add --no-cache openssl

COPY package.json package-lock.json ./
COPY packages/event-bus/package.json packages/event-bus/package.json
COPY packages/auth/package.json packages/auth/package.json
COPY services/user-service/package.json services/user-service/package.json
COPY services/post-service/package.json services/post-service/package.json
COPY services/timeline-service/package.json services/timeline-service/package.json
COPY services/search-service/package.json services/search-service/package.json

RUN npm ci --omit=dev --workspace=services/user-service

COPY --from=build /app/packages ./packages
COPY --from=build /app/services/user-service ./services/user-service

WORKDIR /app/services/user-service
USER node
EXPOSE 4001
CMD ["node", "src/index.js"]
