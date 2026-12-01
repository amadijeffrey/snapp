const { Router } = require('express');
const authController = require('../controllers/auth.controller');
const asyncHandler = require('../middleware/asyncHandler');

const router = Router();

router.post('/register', asyncHandler(authController.register));
router.post('/login', asyncHandler(authController.login));

module.exports = router;
