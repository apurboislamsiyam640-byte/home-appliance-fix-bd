'use strict';
const express = require('express');
const { query } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { wrap, pagination, publicUser } = require('../utils');
const { setPresence } = require('../services/presence');

const router = express.Router();
router.use(requireAuth);

const PROFILE_SELECT = `
  SELECT u.id, u.role, u.name, u.avatar_url, u.bio, u.district, u.area,
         u.is_online, u.last_seen_at, u.created_at,
         tp.trade, tp.skills, tp.service_areas, tp.experience_years,
         tp.hourly_rate, tp.rating, tp.jobs_done, tp.is_verified, tp.is_available
  FROM users u LEFT JOIN technician_profiles tp ON tp.user_id = u.id`;

/** GET /api/users?role=technician&search=&district=&online=1 */
router.get(
  '/',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const where = ['u.is_active = TRUE'];
    const params = [];
    if (['user', 'technician'].includes(req.query.role)) {
      params.push(req.query.role);
      where.push(`u.role = $${params.length}`);
    }
    if (req.query.district) {
      params.push(req.query.district);
      where.push(`u.district = $${params.length}`);
    }
    if (req.query.online === '1') where.push('u.is_online = TRUE');
    if (req.query.search) {
      params.push(`%${req.query.search}%`);
      where.push(`(u.name ILIKE $${params.length} OR tp.trade ILIKE $${params.length})`);
    }
    params.push(limit, offset);
    const { rows } = await query(
      `${PROFILE_SELECT} WHERE ${where.join(' AND ')}
       ORDER BY u.is_online DESC, u.created_at DESC
       LIMIT $${params.length - 1} OFFSET $${params.length}`,
      params
    );
    return res.json({ users: rows });
  })
);

/** GET /api/users/me - own full profile (incl. email/phone) */
router.get(
  '/me',
  wrap(async (req, res) => {
    const { rows } = await query('SELECT * FROM users WHERE id = $1', [req.user.id]);
    if (!rows[0]) return res.status(404).json({ error: 'User not found' });
    return res.json({ user: publicUser(rows[0]) });
  })
);

/** PATCH /api/users/me - profile + technician fields */
router.patch(
  '/me',
  wrap(async (req, res) => {
    const b = req.body || {};
    const fields = [];
    const params = [];
    for (const key of ['name', 'avatar_url', 'bio', 'district', 'area']) {
      if (b[key] !== undefined) {
        params.push(b[key]);
        fields.push(`${key} = $${params.length}`);
      }
    }
    if (fields.length) {
      params.push(req.user.id);
      await query(
        `UPDATE users SET ${fields.join(', ')}, updated_at = now() WHERE id = $${params.length}`,
        params
      );
    }
    if (req.user.role === 'technician') {
      await query(
        `INSERT INTO technician_profiles (user_id) VALUES ($1) ON CONFLICT (user_id) DO NOTHING`,
        [req.user.id]
      );
      const tFields = [];
      const tParams = [];
      for (const key of ['trade', 'skills', 'service_areas', 'experience_years', 'hourly_rate', 'is_available']) {
        if (b[key] !== undefined) {
          tParams.push(b[key]);
          tFields.push(`${key} = $${tParams.length}`);
        }
      }
      if (tFields.length) {
        tParams.push(req.user.id);
        await query(
          `UPDATE technician_profiles SET ${tFields.join(', ')} WHERE user_id = $${tParams.length}`,
          tParams
        );
      }
    }
    const { rows } = await query(`${PROFILE_SELECT} WHERE u.id = $1`, [req.user.id]);
    return res.json({ user: rows[0] });
  })
);

/** PATCH /api/users/me/presence  Body: { is_online: boolean } */
router.patch(
  '/me/presence',
  wrap(async (req, res) => {
    await setPresence(req.user.id, Boolean((req.body || {}).is_online), 'presence');
    return res.json({ ok: true });
  })
);

/** GET /api/users/:id - public profile */
router.get(
  '/:id',
  wrap(async (req, res) => {
    const { rows } = await query(`${PROFILE_SELECT} WHERE u.id = $1 AND u.is_active = TRUE`, [
      Number(req.params.id) || 0,
    ]);
    if (!rows[0]) return res.status(404).json({ error: 'User not found' });
    return res.json({ user: rows[0] });
  })
);

module.exports = router;
