'use strict';
const express = require('express');
const { query } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { wrap, badRequest } = require('../utils');
const { notifyUser } = require('../services/notifications');

const router = express.Router();
router.use(requireAuth);

const pair = (a, b) => (a < b ? [a, b] : [b, a]);

/** GET /api/friends - accepted friends */
router.get(
  '/',
  wrap(async (req, res) => {
    const { rows } = await query(
      `SELECT u.id, u.name, u.role, u.avatar_url, u.is_online, u.district, u.area
       FROM friendships f
       JOIN users u ON u.id = CASE WHEN f.user_low = $1 THEN f.user_high ELSE f.user_low END
       WHERE f.user_low = $1 OR f.user_high = $1
       ORDER BY u.is_online DESC, u.name`,
      [req.user.id]
    );
    return res.json({ friends: rows });
  })
);

/** POST /api/friends/requests  Body: { addressee_id } */
router.post(
  '/requests',
  wrap(async (req, res) => {
    const addresseeId = Number((req.body || {}).addressee_id);
    if (!addresseeId || addresseeId === req.user.id) {
      return badRequest(res, 'valid addressee_id is required');
    }
    const { rows: target } = await query(
      'SELECT id, name FROM users WHERE id = $1 AND is_active = TRUE',
      [addresseeId]
    );
    if (!target[0]) return res.status(404).json({ error: 'User not found' });

    const [low, high] = pair(req.user.id, addresseeId);
    const { rows: existing } = await query(
      'SELECT 1 FROM friendships WHERE user_low = $1 AND user_high = $2',
      [low, high]
    );
    if (existing[0]) return res.status(409).json({ error: 'Already friends' });

    let request;
    try {
      const { rows } = await query(
        `INSERT INTO friend_requests (requester_id, addressee_id) VALUES ($1,$2)
         ON CONFLICT (requester_id, addressee_id)
         DO UPDATE SET status = 'pending', updated_at = now()
         RETURNING *`,
        [req.user.id, addresseeId]
      );
      request = rows[0];
    } catch (err) {
      throw err;
    }
    notifyUser(addresseeId, 'friend_request', 'নতুন ফ্রেন্ড রিকোয়েস্ট', '', {
      request_id: request.id,
      from_user_id: req.user.id,
    }).catch(() => {});
    return res.status(201).json({ request });
  })
);

/** GET /api/friends/requests?direction=incoming|outgoing */
router.get(
  '/requests',
  wrap(async (req, res) => {
    const outgoing = req.query.direction === 'outgoing';
    const { rows } = await query(
      `SELECT fr.*, u.name AS other_name, u.avatar_url AS other_avatar, u.role AS other_role
       FROM friend_requests fr
       JOIN users u ON u.id = ${outgoing ? 'fr.addressee_id' : 'fr.requester_id'}
       WHERE ${outgoing ? 'fr.requester_id' : 'fr.addressee_id'} = $1 AND fr.status = 'pending'
       ORDER BY fr.created_at DESC`,
      [req.user.id]
    );
    return res.json({ requests: rows });
  })
);

/** PATCH /api/friends/requests/:id  Body: { action: 'accept'|'decline' } */
router.patch(
  '/requests/:id',
  wrap(async (req, res) => {
    const action = String((req.body || {}).action || '');
    if (!['accept', 'decline'].includes(action)) {
      return badRequest(res, "action must be 'accept' or 'decline'");
    }
    const { rows } = await query(
      `UPDATE friend_requests SET status = $1, updated_at = now()
       WHERE id = $2 AND addressee_id = $3 AND status = 'pending' RETURNING *`,
      [action === 'accept' ? 'accepted' : 'declined', Number(req.params.id) || 0, req.user.id]
    );
    if (!rows[0]) return res.status(404).json({ error: 'Pending request not found' });

    if (action === 'accept') {
      const [low, high] = pair(rows[0].requester_id, rows[0].addressee_id);
      await query(
        'INSERT INTO friendships (user_low, user_high) VALUES ($1,$2) ON CONFLICT DO NOTHING',
        [low, high]
      );
      notifyUser(rows[0].requester_id, 'friend_request', 'ফ্রেন্ড রিকোয়েস্ট গ্রহণ করা হয়েছে', '', {
        from_user_id: req.user.id,
      }).catch(() => {});
    }
    return res.json({ request: rows[0] });
  })
);

/** DELETE /api/friends/:userId - unfriend */
router.delete(
  '/:userId',
  wrap(async (req, res) => {
    const [low, high] = pair(req.user.id, Number(req.params.userId) || 0);
    await query('DELETE FROM friendships WHERE user_low = $1 AND user_high = $2', [low, high]);
    return res.json({ ok: true });
  })
);

module.exports = router;
