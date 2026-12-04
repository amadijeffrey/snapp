-- CreateExtension
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- CreateTable
CREATE TABLE "SearchableUser" (
    "id" TEXT NOT NULL,
    "username" TEXT NOT NULL,
    "displayName" TEXT,
    "avatarUrl" TEXT,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "SearchableUser_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SearchablePost" (
    "id" TEXT NOT NULL,
    "authorId" TEXT NOT NULL,
    "authorUsername" TEXT,
    "caption" TEXT,
    "imageUrl" TEXT NOT NULL,
    "postCreatedAt" TIMESTAMP(3) NOT NULL,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "SearchablePost_pkey" PRIMARY KEY ("id")
);

-- Trigram indexes for fuzzy matching (the % operator and similarity()
-- function used in search.controller.js). Not expressible in schema.prisma's
-- index syntax, so added by hand to this migration.
CREATE INDEX "SearchableUser_username_trgm_idx" ON "SearchableUser" USING GIN ("username" gin_trgm_ops);
CREATE INDEX "SearchableUser_displayName_trgm_idx" ON "SearchableUser" USING GIN ("displayName" gin_trgm_ops);
CREATE INDEX "SearchablePost_caption_trgm_idx" ON "SearchablePost" USING GIN ("caption" gin_trgm_ops);
