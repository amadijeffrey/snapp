const { Router } = require('express');
const { authMiddleware } = require('@postcards/auth');
const postController = require('../controllers/post.controller');
const asyncHandler = require('../middleware/asyncHandler');

const router = Router();

router.post('/presign', authMiddleware, asyncHandler(postController.presign));
router.get('/:id', asyncHandler(postController.getById));
router.get('/', asyncHandler(postController.listByAuthor));
router.delete('/:id', authMiddleware, asyncHandler(postController.remove));

module.exports = router;
