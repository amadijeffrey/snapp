# postCards — Frontend Build Brief

This document is written to hand to an AI coding tool (or a human frontend
dev) as the complete spec for building the client app against the existing
postCards backend. Everything below reflects the backend **as it actually
exists in this repo today** — not aspirational features. Sections marked
"Gap / open question" call out places where the backend doesn't fully
support an obvious feature, so the frontend builder can make an informed
call instead of guessing.

## 1. What the product is

postCards is a minimal Instagram-style image-sharing app:

- Users register, log in, and have a profile (username, display name, bio, avatar).
- Users post a single image + optional caption.
- Users follow/unfollow other users.
- Each user has a home timeline showing posts from people they follow (plus their own posts), newest first.
- Users can search for other users and for posts (by caption), via fuzzy/typo-tolerant text search.

There are **no likes, comments, notifications, direct messages, stories, or post editing** in the backend. Do not build UI for these unless asked — there's nothing to wire them to.

## 2. Architecture the frontend must account for

There are 4 backend microservices, but the frontend should **never call them directly**. An `api-gateway` service now sits in front of all four as the sole public entry point — the 4 backends are locked down to only accept calls from the gateway's own identity. Each is its own Express app, deployed as its own Cloud Run service:

| Service | Local port | Mounts | Responsibility |
|---|---|---|---|
| api-gateway | 4000 | all of the below | single public entry point — routing, CORS, rate limiting, auth fast-fail |
| user-service | 4001 | `/auth`, `/users` | registration, login, profiles, follow graph |
| post-service | 4002 | `/posts` | create/read/delete posts, presigned image upload |
| timeline-service | 4003 | `/timeline` | per-user home feed (read-only, denormalized) |
| search-service | 4004 | `/search` | fuzzy search over users and posts |

The frontend needs exactly **one configurable base URL** (e.g. `VITE_API_URL`, pointing at the gateway) — not one per service. Every path below (`/auth/...`, `/users/...`, `/posts/...`, `/timeline`, `/search`) is called against that single base URL; the gateway proxies each to the right backend internally.

The gateway exposes `GET /health` → `{ status: "ok" }`. The 4 backends' own `/health` endpoints are no longer reachable from outside.

CORS is handled at the gateway (configured via `CORS_ORIGIN`) — no backend-side CORS change is needed for the frontend's origin to work; this closes the gap noted in an earlier version of this doc.

**Rate limiting:** the gateway applies a general limiter to every route (default 120 requests/60s per IP) and a stricter one on top of that for `/auth/register` and `/auth/login` specifically (default 10 requests/15min per IP). Both return `429` with a body of `{ error: "too many requests, slow down" }` or `{ error: "too many auth attempts, try again later" }` respectively — handle `429` distinctly from other errors (e.g. "too many attempts, try again shortly") rather than treating it as a generic failure.

## 3. Auth

- `POST /auth/register` and `POST /auth/login` (user-service) both return `{ token, user }`. There is no refresh token — `token` is a JWT signed with a 7-day expiry.
- Every other protected route expects `Authorization: Bearer <token>`.
- JWT payload shape: `{ sub: userId, username }`. There is no email, role, or anything else in the token — don't assume you can decode more than user id and username client-side.
- No `/auth/me` or `/auth/logout` endpoint exists. "Logout" is purely client-side (drop the token). To know "who am I" after a page refresh, decode `sub`/`username` out of the stored JWT, or re-fetch `GET /users/:id` using that id for full profile data (bio, avatar, displayName aren't in the token).
- Invalid/expired/missing token → `401 { error: "..." }` from the shared `authMiddleware`. Treat any 401 as "force logout, redirect to login."

Recommended client-side handling: store the token (e.g. `localStorage`), attach it to every authenticated request, and derive the current user's id from the decoded JWT at boot rather than expecting a dedicated "current user" endpoint.

## 4. Data models (exact shapes returned by the API)

### User (public — as returned by `GET /users/:id`, `PATCH /users/me`)
```ts
{
  id: string;           // uuid
  username: string;
  displayName: string | null;
  bio: string | null;
  avatarUrl: string | null;
  createdAt: string;    // ISO datetime
}
```
`email` and `passwordHash` are never returned by any endpoint.

### Post (as returned by `GET /posts/:id`, `GET /posts?authorId=`)
```ts
{
  id: string;
  authorId: string;
  caption: string | null;
  imageUrl: string | null;   // null until processing finishes
  status: "pending_upload" | "processing" | "published" | "failed";
  createdAt: string;
  updatedAt: string;
}
```
**Note:** this response does *not* include the author's username/avatar — only `authorId`. If you're rendering a post outside of the timeline (e.g. a standalone post view), you must separately fetch `GET /users/:authorId` to show author info.

### TimelineEntry (as returned inside `GET /timeline`)
```ts
{
  id: string;             // entry id, used as pagination cursor
  ownerId: string;        // whose feed this entry belongs to
  postId: string;
  authorId: string;
  authorUsername: string | null;
  authorAvatarUrl: string | null;
  caption: string | null;
  imageUrl: string;        // always present here — entries are only created once a post is published
  postCreatedAt: string;
  createdAt: string;
}
```
Unlike the raw `Post` shape, timeline entries **do** carry denormalized author username/avatar — use the timeline response directly for feed rendering without extra lookups.

### Search results (as returned inside `GET /search`)
```ts
// result.users[]
{ id: string; username: string; displayName: string | null; avatarUrl: string | null; score: number }

// result.posts[]
{ id: string; authorId: string; authorUsername: string | null; caption: string | null; imageUrl: string; postCreatedAt: string; score: number }
```
Note `authorUsername` is present on search post results but `authorAvatarUrl` is not — if you want an avatar next to a post search result, fetch the user separately or omit it.

## 5. Full API reference

All error responses are `{ error: string }` with an appropriate HTTP status. All request bodies are JSON (`application/json`) except the raw image PUT described in §6.

### user-service

| Method | Path | Auth | Body | Success | Notes |
|---|---|---|---|---|---|
| POST | `/auth/register` | — | `{ email, username, password, displayName? }` | `201 { token, user }` | `409` if email or username taken; `400` if any required field missing |
| POST | `/auth/login` | — | `{ email, password }` | `200 { token, user }` | `401` on bad credentials (same message for wrong email vs wrong password — don't try to distinguish) |
| GET | `/users/:id` | — | — | `200 User` | `404` if not found |
| PATCH | `/users/me` | Bearer | `{ displayName?, bio?, avatarUrl? }` | `200 User` | updates the authenticated user only |
| POST | `/users/:id/follow` | Bearer | — | `200/201 { following: true }` | `400` if trying to follow self; `404` if target doesn't exist; idempotent (following an already-followed user returns `200`, not an error) |
| DELETE | `/users/:id/follow` | Bearer | — | `200 { following: false }` | idempotent — unfollowing a non-followed user still returns `200` |

### post-service

| Method | Path | Auth | Body | Success | Notes |
|---|---|---|---|---|---|
| POST | `/posts/presign` | Bearer | `{ filename, contentType?, caption? }` | `201 { postId, uploadUrl, uploadObjectPath }` | creates a `Post` row with `status: "pending_upload"`; `uploadUrl` is a V4 signed GCS URL valid for ~15 minutes; `400` if `filename` missing |
| GET | `/posts/:id` | — | — | `200 Post` | `404` if not found; use this to poll status after upload (see §6) |
| GET | `/posts?authorId=` | — | — | `200 Post[]` | **only returns posts with `status: "published"`** — pending/processing/failed posts never show up here, so don't expect to see a post you just created until it finishes processing |
| DELETE | `/posts/:id` | Bearer | — | `204` | `403` if you're not the author; `404` if not found; also deletes the GCS object |

### timeline-service

| Method | Path | Auth | Query | Success | Notes |
|---|---|---|---|---|---|
| GET | `/timeline` | Bearer | `limit` (default 20, max 50), `cursor` (an entry `id`) | `200 { entries: TimelineEntry[], nextCursor: string \| null }` | cursor-based pagination — pass the previous response's `nextCursor` as the next request's `cursor`; `nextCursor: null` means you've reached the end |

### search-service

| Method | Path | Auth | Query | Success | Notes |
|---|---|---|---|---|---|
| GET | `/search` | — | `q` (required), `type` = `all` \| `users` \| `posts` (default `all`), `limit` (default 20, max 50) | `200 { users?: [...], posts?: [...] }` | `400` if `q` missing/blank; fuzzy/typo-tolerant match via Postgres trigram similarity, not a literal substring match, so result relevance can feel approximate on short queries |

## 6. The create-post flow (important — this is a two-step, asynchronous upload)

There is no single "upload a post" endpoint. The flow is:

1. `POST /posts/presign` with `{ filename, contentType, caption }` → get back `{ postId, uploadUrl }`. This already creates the Post row (status `pending_upload`).
2. The browser does a **raw `PUT` directly to `uploadUrl`** (a signed GCS URL, not one of the four service hosts) with the image file as the body and a `Content-Type` header matching what was passed as `contentType` in step 1 — these must match or GCS will reject the signed URL.
3. Image processing happens **asynchronously** in the background (GCS notification → Pub/Sub → a worker resizes/validates/converts to JPEG, max 2048px, 20MB input cap). There is no webhook or websocket back to the client. The frontend must **poll `GET /posts/:postId`** until `status` becomes `"published"` (now has `imageUrl`) or `"failed"`.
4. Show the user a "processing…" state (e.g. a spinner tile in their own feed) between step 2 and the poll resolving. Recommend polling every 1–2s with a reasonable timeout/backoff, and showing a retry/error state on `"failed"`.

**Gap / open question:** there's no dedicated endpoint for uploading an avatar image — `avatarUrl` on `PATCH /users/me` is just a plain string field. The post-image pipeline (presign → GCS → processing) is not reused for avatars. Simplest frontend option: treat avatar as "paste an image URL" rather than a file picker, unless the user wants to ask for an avatar-upload endpoint to be added to the backend first.

## 7. Screens to build

1. **Register / Login** — forms per §5; store token + user on success; redirect to feed.
2. **Home feed** (`GET /timeline`, authenticated) — infinite-scroll or "load more" using cursor pagination; each item shows author avatar/username (denormalized, no extra fetch needed), image, caption, relative timestamp.
3. **Create post** — file picker + optional caption → presign → direct PUT to GCS → poll until published; show processing/failed states.
4. **Profile page** (`GET /users/:id` + `GET /posts?authorId=:id`) — avatar, displayName, username, bio, grid of that user's published posts, Follow/Unfollow button (hidden on your own profile) wired to the follow endpoints.
5. **Edit profile** (`PATCH /users/me`) — displayName, bio, avatarUrl fields.
6. **Search** — a query box plus a users/posts/all filter, hitting `GET /search`; render user results and post results distinctly since their shapes differ.
7. Standard supporting states: loading, empty ("no posts yet", "no results"), 401 → redirect to login, 404 for a profile/post that doesn't exist.

## 8. Things intentionally out of scope (don't build, nothing to call)

Likes, comments, notifications, DMs, stories, explore/discover algorithm beyond search, post editing (caption can't be changed after creation — only delete+recreate), multi-image posts, avatar upload pipeline, email verification/password reset, pagination on `GET /posts?authorId=` (it returns the full list, unpaginated), and any "who do I follow / who follows me" list endpoint (the follow graph is write-only from the client's perspective — there's no `GET /users/:id/followers` or `/following`).
