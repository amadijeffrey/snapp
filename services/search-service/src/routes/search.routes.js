const { Router } = require('express');
const searchController = require('../controllers/search.controller');
const asyncHandler = require('../middleware/asyncHandler');

const router = Router();

router.get('/', asyncHandler(searchController.search));

module.exports = router;
