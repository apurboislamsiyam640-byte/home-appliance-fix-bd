'use strict';
const express = require('express');
const { query } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { wrap, pagination } = require('../utils');

const router = express.Router();
router.use(requireAuth);

/** GET /api/notifications - includes new-user broadcast rows */
router.get(
  '/',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const { rows } = await query(
      `SELECT * FROM notifications WHERE user_id = $1
       ORDER BY created_at DESC LIMIT $2 OFFSET $3`,
      [req.user.id, limit, offset]
    );
    const { rows: unread } = await query(
      'SELECT count(*)::int AS unread FROM notifications WHERE user_id = $1 AND is_read = FALSE',
      [req.user.id]
    );
    return res.json({ notifications: rows, unread: unread[0].unread });
  })
);

/** PATCH /api/notifications/:id/read */
router.patch(
  '/:id/read',
  wrap(async (req, res) => {
    await query('UPDATE notifications SET is_read = TRUE WHERE id = $1 AND user_id = $2', [
      Number(req.params.id) || 0,
      req.user.id,
    ]);
    return res.json({ ok: true });
  })
);

/** PATCH /api/notifications/read-all */
router.patch(
  '/read-all',
  wrap(async (req, res) => {
    await query('UPDATE notifications SET is_read = TRUE WHERE user_id = $1', [req.user.id]);
    return res.json({ ok: true });
  })
);

module.exports = router;
