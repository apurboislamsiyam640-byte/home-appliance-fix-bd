'use strict';
const express = require('express');
const bcrypt = require('bcryptjs');
const crypto = require('crypto');
const { query } = require('../db');
const { signToken, requireAuth } = require('../middleware/auth');
const { wrap, badRequest, publicUser } = require('../utils');
const { broadcastNewUser } = require('../services/notifications');
const { markOnline, markOffline } = require('../services/presence');
const config = require('../config');

const router = express.Router();

/**
 * POST /api/auth/register
 * Body: { name, email?, phone?, password, role: 'user'|'technician',
 *         district?, area?, trade?, skills?, service_areas?, experience_years? }
 * Admin: only the exact ADMIN_EMAIL env address registers as admin.
 */
router.post(
  '/register',
  wrap(async (req, res) => {
    const b = req.body || {};
    const name = String(b.name || '').trim();
    const email = b.email ? String(b.email).trim().toLowerCase() : null;
    const phone = b.phone ? String(b.phone).trim() : null;
    const password = String(b.password || '');
    const role = email && config.adminEmail && email === config.adminEmail ? 'admin' : (b.role === 'technician' ? 'technician' : 'user');

    if (!name) return badRequest(res, 'name is required');
    if (!email && !phone) return badRequest(res, 'email or phone is required');
    if (password.length < 6) return badRequest(res, 'password must be at least 6 characters');

    const passwordHash = await bcrypt.hash(password, 10);
    let user;
    try {
      const { rows } = await query(
        `INSERT INTO users (role, name, email, phone, password_hash, district, area, is_online, last_seen_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,TRUE,now()) RETURNING *`,
        [role, name, email, phone, passwordHash, b.district || null, b.area || null]
      );
      user = rows[0];
    } catch (err) {
      if (err.code === '23505') return res.status(409).json({ error: 'Email or phone already registered' });
      throw err;
    }

    if (role === 'technician') {
      await query(
        `INSERT INTO technician_profiles (user_id, trade, skills, service_areas, experience_years, hourly_rate)
         VALUES ($1,$2,$3,$4,$5,$6)`,
        [
          user.id,
          b.trade || null,
          Array.isArray(b.skills) ? b.skills : [],
          Array.isArray(b.service_areas) ? b.service_areas : [],
          Number(b.experience_years) || 0,
          b.hourly_rate != null ? Number(b.hourly_rate) : null,
        ]
      );
    }

    // Registered already online: open the first presence session.
    await markOnline(user.id, 'register');

    // New-user notification broadcast (stub push, real in-app rows).
    broadcastNewUser(user).catch((err) =>
      console.error('[notify] broadcast failed:', err.message)
    );

    return res.status(201).json({ token: signToken(user), user: publicUser(user) });
  })
);

/** POST /api/auth/login  Body: { identifier (email or phone), password } */
router.post(
  '/login',
  wrap(async (req, res) => {
    const identifier = String((req.body || {}).identifier || '').trim().toLowerCase();
    const password = String((req.body || {}).password || '');
    if (!identifier || !password) return badRequest(res, 'identifier and password are required');

    const { rows } = await query(
      'SELECT * FROM users WHERE lower(email) = $1 OR phone = $1 LIMIT 1',
      [identifier]
    );
    const user = rows[0];
    if (!user || !(await bcrypt.compare(password, user.password_hash))) {
      return res.status(401).json({ error: 'Invalid credentials' });
    }
    if (!user.is_active) return res.status(403).json({ error: 'Account is disabled' });

    await markOnline(user.id, 'login');
    return res.json({ token: signToken(user), user: publicUser(user) });
  })
);

/** GET /api/auth/me */
router.get(
  '/me',
  requireAuth,
  wrap(async (req, res) => {
    const { rows } = await query(
      `SELECT u.*, tp.trade, tp.skills, tp.service_areas, tp.experience_years,
              tp.hourly_rate, tp.rating, tp.jobs_done, tp.is_verified, tp.is_available
       FROM users u LEFT JOIN technician_profiles tp ON tp.user_id = u.id
       WHERE u.id = $1`,
      [req.user.id]
    );
    if (!rows[0]) return res.status(404).json({ error: 'User not found' });
    return res.json({ user: publicUser(rows[0]) });
  })
);

/** POST /api/auth/logout - stateless JWT; just marks presence offline. */
router.post(
  '/logout',
  requireAuth,
  wrap(async (req, res) => {
    await markOffline(req.user.id);
    return res.json({ ok: true });
  })
);

/** POST /api/auth/admin-reset - one-time, only when ADMIN_RESET_TOKEN env is set.
 * Header x-reset-token must match. Deletes the ADMIN_EMAIL account so the
 * owner can re-register. Remove the env var immediately after use. */
router.post(
  '/admin-reset',
  wrap(async (req, res) => {
    const expected = process.env.ADMIN_RESET_TOKEN || '';
    const given = String(req.headers['x-reset-token'] || '');
    if (!expected || !config.adminEmail) return res.status(404).json({ error: 'Not found' });
    const a = Buffer.from(given), b = Buffer.from(expected);
    if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
      return res.status(403).json({ error: 'Forbidden' });
    }
    const { rowCount } = await query('DELETE FROM users WHERE lower(email) = $1', [config.adminEmail]);
    return res.json({ ok: true, deleted: rowCount });
  })
);

module.exports = router;
