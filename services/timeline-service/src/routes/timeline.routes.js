const { Router } = require('express');
const { authMiddleware } = require('@postcards/auth');
const timelineController = require('../controllers/timeline.controller');
const asyncHandler = require('../middleware/asyncHandler');

const router = Router();

router.get('/', authMiddleware, asyncHandler(timelineController.getMyTimeline));

module.exports = router;
