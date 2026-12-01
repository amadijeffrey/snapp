-- CreateTable
CREATE TABLE "UserProfile" (
    "id" TEXT NOT NULL,
    "username" TEXT NOT NULL,
    "displayName" TEXT,
    "avatarUrl" TEXT,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "UserProfile_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "FollowEdge" (
    "id" TEXT NOT NULL,
    "followerId" TEXT NOT NULL,
    "followeeId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "FollowEdge_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "TimelineEntry" (
    "id" TEXT NOT NULL,
    "ownerId" TEXT NOT NULL,
    "postId" TEXT NOT NULL,
    "authorId" TEXT NOT NULL,
    "authorUsername" TEXT,
    "authorAvatarUrl" TEXT,
    "caption" TEXT,
    "imageUrl" TEXT NOT NULL,
    "postCreatedAt" TIMESTAMP(3) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "TimelineEntry_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "FollowEdge_followeeId_idx" ON "FollowEdge"("followeeId");

-- CreateIndex
CREATE UNIQUE INDEX "FollowEdge_followerId_followeeId_key" ON "FollowEdge"("followerId", "followeeId");

-- CreateIndex
CREATE INDEX "TimelineEntry_ownerId_postCreatedAt_idx" ON "TimelineEntry"("ownerId", "postCreatedAt");

-- CreateIndex
CREATE UNIQUE INDEX "TimelineEntry_ownerId_postId_key" ON "TimelineEntry"("ownerId", "postId");
