const { Router } = require('express');
const { authMiddleware } = require('@postcards/auth');
const userController = require('../controllers/user.controller');
const followController = require('../controllers/follow.controller');
const asyncHandler = require('../middleware/asyncHandler');

const router = Router();

router.get('/:id', asyncHandler(userController.getById));
router.patch('/me', authMiddleware, asyncHandler(userController.updateMe));
router.post('/:id/follow', authMiddleware, asyncHandler(followController.follow));
router.delete('/:id/follow', authMiddleware, asyncHandler(followController.unfollow));

module.exports = router;
