'use strict';
const express = require('express');
const { query } = require('../db');
const { requireAuth, requireAdmin } = require('../middleware/auth');
const { wrap, badRequest, pagination } = require('../utils');
const { notifyUser, broadcastNotification } = require('../services/notifications');
const config = require('../config');

const router = express.Router();

/** App sections that can carry ads and banners. */
const SECTIONS = ['dashboard', 'feed', 'messenger', 'shop', 'profile'];
const ORDER_STATUSES = ['pending', 'confirmed', 'delivered', 'cancelled'];
const BOOKING_STATUSES = ['pending', 'accepted', 'done', 'cancelled'];
const DEFAULT_PLACEMENTS = {
  dashboard: { enabled: false, interval: 0 },
  feed: { enabled: false, interval: 5 },
  messenger: { enabled: false, interval: 0 },
  shop: { enabled: false, interval: 5 },
  profile: { enabled: false, interval: 0 },
};
const DEFAULT_SETTINGS = {
  theme: {},
  icon_url: null,
  texts: { app_name: config.appName },
  banner: { enabled: false, title: '', body: '', image_url: '' },
  notice: { enabled: false, title: '', body: '' },
  ad_placements: DEFAULT_PLACEMENTS,
  settings: {
    developer_credit: 'Cumilla Elite Cooling Refrigeration 🚀✅💥',
    whatsapp_url: '',
    telegram_url: '',
  },
};

const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const cleanStr = (v, max) => String(v == null ? '' : v).trim().slice(0, max || 500);

/**
 * Validate + normalise ad placements: every section always present as
 * { enabled, interval, ...extra keys preserved }. `base` (stored value) is
 * merged under `input`, so a partial update only changes named sections.
 * Returns { value } or { error }.
 */
function normalizePlacements(input, base) {
  const out = {};
  for (const section of SECTIONS) {
    out[section] = { ...DEFAULT_PLACEMENTS[section], ...((base || {})[section] || {}) };
  }
  if (input === undefined) return { value: out };
  if (!isObj(input)) return { error: 'placements must be an object keyed by section' };
  for (const [section, cfg] of Object.entries(input)) {
    if (!SECTIONS.includes(section)) {
      return { error: `unknown ad section "${section}" (valid: ${SECTIONS.join(', ')})` };
    }
    if (!isObj(cfg)) return { error: `placements.${section} must be an object` };
    out[section] = { ...out[section], ...cfg };
  }
  for (const section of SECTIONS) {
    out[section].enabled = Boolean(out[section].enabled);
    out[section].interval = Math.max(parseInt(out[section].interval, 10) || 0, 0);
  }
  return { value: out };
}

async function getAppSettings() {
  await query('INSERT INTO app_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING');
  const { rows } = await query('SELECT * FROM app_settings WHERE id = 1');
  return rows[0] || { ...DEFAULT_SETTINGS };
}

async function getAdsSettings() {
  await query('INSERT INTO ads_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING');
  const { rows } = await query('SELECT * FROM ads_settings WHERE id = 1');
  return rows[0] || { enabled: false, placements: {}, direct_link: {} };
}

/** Banner row for API output: `active` mirrors the is_active column. */
const pubBanner = (row) => (row ? { ...row, active: row.is_active } : row);

/** Online counts split by role (users = customers, role 'user'). */
async function onlineCounts() {
  const { rows } = await query(`
    SELECT
      count(*) FILTER (WHERE is_online)::int AS online_total,
      count(*) FILTER (WHERE is_online AND role = 'user')::int AS online_users,
      count(*) FILTER (WHERE is_online AND role = 'technician')::int AS online_technicians,
      count(*) FILTER (WHERE is_online AND role = 'admin')::int AS online_admins,
      count(*)::int AS total,
      count(*) FILTER (WHERE role = 'user')::int AS users_total,
      count(*) FILTER (WHERE role = 'technician')::int AS technicians_total
    FROM users`);
  return rows[0];
}

// ---------------------------------------------------------------------------
// Public (no auth): app startup config + legacy ads config
// ---------------------------------------------------------------------------

/**
 * GET /api/config - public startup config for the app:
 * theme, icon, texts, banner/notice, active banners grouped by placement,
 * and ad placements per section. Admin edits via /api/admin/settings,
 * /api/admin/banners and /api/admin/ads; no APK update needed.
 */
router.get(
  '/config',
  wrap(async (req, res) => {
    const [settings, ads, bannersRes] = await Promise.all([
      getAppSettings(),
      getAdsSettings(),
      query(
        `SELECT id, image_url, title, description, placement, link_url, sort_order, is_active
         FROM banners WHERE is_active = TRUE
         ORDER BY placement, sort_order ASC, created_at DESC`
      ),
    ]);
    const { rows: iconRows } = await query(
      `SELECT id, name, image_url, is_active, sort_order
       FROM app_icons ORDER BY sort_order ASC, created_at DESC`
    );
    const appIcons = iconRows.map(pubBanner);
    const activeIcon = appIcons.find((i) => i.is_active) || null;
    const iconUrl = (activeIcon && activeIcon.image_url) || settings.icon_url || null;
    const banners = Object.fromEntries(SECTIONS.map((s) => [s, []]));
    for (const b of bannersRes.rows) {
      if (banners[b.placement]) banners[b.placement].push(pubBanner(b));
    }
    return res.json({
      config: {
        theme: settings.theme || {},
        icon_url: iconUrl,
        icon: iconUrl,
        app_icon: activeIcon,
        app_icons: appIcons,
        texts: { app_name: config.appName, ...(settings.texts || {}) },
        banner: settings.banner || DEFAULT_SETTINGS.banner,
        notice: settings.notice || DEFAULT_SETTINGS.notice,
        settings: { ...DEFAULT_SETTINGS.settings, ...(settings.settings || {}) },
        developer_credit:
          (settings.settings || {}).developer_credit || DEFAULT_SETTINGS.settings.developer_credit,
        whatsapp_url: (settings.settings || {}).whatsapp_url || '',
        telegram_url: (settings.settings || {}).telegram_url || '',
        banners,
        ads: {
          enabled: Boolean(ads.enabled),
          placements: normalizePlacements(undefined, settings.ad_placements).value,
          direct_link: ads.direct_link || {},
        },
        updated_at: settings.updated_at || null,
      },
    });
  })
);

/** GET /api/ads - public read-only ads config (legacy; /api/config has it too) */
router.get(
  '/ads',
  wrap(async (req, res) => {
    const ads = await getAdsSettings();
    const settings = await getAppSettings();
    return res.json({
      ads: {
        enabled: Boolean(ads.enabled),
        placements: normalizePlacements(undefined, settings.ad_placements).value,
        direct_link: ads.direct_link || {},
        updated_at: ads.updated_at || null,
      },
    });
  })
);

// Everything below is admin only.
router.use('/admin', requireAuth, requireAdmin);

// ---------------------------------------------------------------------------
// Stats / online counts
// ---------------------------------------------------------------------------

/** GET /api/admin/stats - totals + online counts split users/technicians */
router.get(
  '/admin/stats',
  wrap(async (req, res) => {
    const { rows } = await query(`
      SELECT
        (SELECT count(*)::int FROM users) AS users_total,
        (SELECT count(*)::int FROM users WHERE role = 'technician') AS technicians,
        (SELECT count(*)::int FROM users WHERE role = 'user') AS customers,
        (SELECT count(*)::int FROM users WHERE is_online = TRUE) AS online_now,
        (SELECT count(*)::int FROM users WHERE is_online = TRUE AND role = 'user') AS online_users,
        (SELECT count(*)::int FROM users WHERE is_online = TRUE AND role = 'technician') AS online_technicians,
        (SELECT count(*)::int FROM users WHERE is_online = TRUE AND role = 'admin') AS online_admins,
        (SELECT count(*)::int FROM presence_sessions WHERE offline_at IS NULL) AS open_presence_sessions,
        (SELECT count(*)::int FROM users WHERE created_at >= now() - interval '7 days') AS new_users_7d,
        (SELECT count(*)::int FROM posts) AS posts,
        (SELECT count(*)::int FROM comments) AS comments,
        (SELECT count(*)::int FROM messages) AS messages,
        (SELECT count(*)::int FROM shop_items WHERE is_active = TRUE) AS shop_items,
        (SELECT count(*)::int FROM orders) AS orders,
        (SELECT count(*)::int FROM orders WHERE status = 'pending') AS orders_pending,
        (SELECT count(*)::int FROM bookings) AS bookings,
        (SELECT count(*)::int FROM bookings WHERE status = 'pending') AS bookings_pending,
        (SELECT count(*)::int FROM bookings WHERE status = 'done') AS bookings_done,
        (SELECT count(*)::int FROM banners WHERE is_active = TRUE) AS banners_active,
        (SELECT count(*)::int FROM ai_logs) AS ai_questions
    `);
    return res.json({ stats: rows[0] });
  })
);

// ---------------------------------------------------------------------------
// Users / technicians: list + search, detail with job counts, presence, DM
// ---------------------------------------------------------------------------

/**
 * GET /api/admin/users?search=&role=&online=1|0&is_active=1|0
 * Search matches name, email, phone, district, area or exact user ID.
 * Each row carries id, is_online, last_seen_at and jobs done/not done;
 * response also carries global online counts (total / users / technicians).
 */
router.get(
  '/admin/users',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const where = ['TRUE'];
    const params = [];
    if (['user', 'technician', 'admin'].includes(req.query.role)) {
      params.push(req.query.role);
      where.push(`u.role = $${params.length}`);
    }
    if (req.query.online === '1' || req.query.online === '0') {
      params.push(req.query.online === '1');
      where.push(`u.is_online = $${params.length}`);
    }
    if (req.query.is_active === '1' || req.query.is_active === '0') {
      params.push(req.query.is_active === '1');
      where.push(`u.is_active = $${params.length}`);
    }
    if (req.query.search) {
      const term = String(req.query.search).trim();
      params.push(`%${term}%`);
      const like = `$${params.length}`;
      let clause =
        `(u.name ILIKE ${like} OR u.email ILIKE ${like} OR u.phone ILIKE ${like}` +
        ` OR u.district ILIKE ${like} OR u.area ILIKE ${like}`;
      if (/^\d+$/.test(term)) {
        params.push(Number(term));
        clause += ` OR u.id = $${params.length}`;
      }
      where.push(`${clause})`);
    }
    params.push(limit, offset);
    const [{ rows }, counts] = await Promise.all([
      query(
        `SELECT u.id, u.role, u.name, u.email, u.phone, u.avatar_url, u.district, u.area,
                u.is_online, u.is_active, u.last_seen_at, u.created_at,
                tp.trade, tp.is_verified, tp.is_available, tp.rating,
                (SELECT count(*)::int FROM bookings b
                  WHERE b.technician_id = u.id AND b.status = 'done') AS jobs_done,
                (SELECT count(*)::int FROM bookings b
                  WHERE b.technician_id = u.id AND b.status <> 'done') AS jobs_not_done
         FROM users u LEFT JOIN technician_profiles tp ON tp.user_id = u.id
         WHERE ${where.join(' AND ')}
         ORDER BY u.is_online DESC, u.last_seen_at DESC NULLS LAST, u.created_at DESC
         LIMIT $${params.length - 1} OFFSET $${params.length}`,
        params
      ),
      onlineCounts(),
    ]);
    return res.json({ users: rows, counts });
  })
);

/**
 * GET /api/admin/users/:id - full detail:
 * profile + technician fields, is_online/last_seen_at, job counts
 * (done / not done with pending/accepted/cancelled breakdown), customer-side
 * counts, presence summary, and recent bookings/orders with the linked
 * customer/technician/buyer/seller IDs and names.
 */
router.get(
  '/admin/users/:id',
  wrap(async (req, res) => {
    const id = Number(req.params.id) || 0;
    const { rows } = await query(
      `SELECT u.id, u.role, u.name, u.email, u.phone, u.avatar_url, u.bio,
              u.district, u.area, u.is_online, u.is_active, u.last_seen_at,
              u.created_at, u.updated_at,
              tp.trade, tp.skills, tp.service_areas, tp.experience_years,
              tp.hourly_rate, tp.rating, tp.jobs_done AS profile_jobs_done,
              tp.is_verified, tp.is_available
       FROM users u LEFT JOIN technician_profiles tp ON tp.user_id = u.id
       WHERE u.id = $1`,
      [id]
    );
    const user = rows[0];
    if (!user) return res.status(404).json({ error: 'User not found' });

    const [{ rows: counts }, { rows: recentBookings }, { rows: recentOrders }] =
      await Promise.all([
        query(
          `SELECT
             (SELECT count(*)::int FROM bookings WHERE technician_id = $1) AS jobs_total,
             (SELECT count(*)::int FROM bookings WHERE technician_id = $1 AND status = 'done') AS jobs_done,
             (SELECT count(*)::int FROM bookings WHERE technician_id = $1 AND status = 'pending') AS jobs_pending,
             (SELECT count(*)::int FROM bookings WHERE technician_id = $1 AND status = 'accepted') AS jobs_accepted,
             (SELECT count(*)::int FROM bookings WHERE technician_id = $1 AND status = 'cancelled') AS jobs_cancelled,
             (SELECT count(*)::int FROM bookings WHERE customer_id = $1) AS bookings_as_customer,
             (SELECT count(*)::int FROM bookings WHERE customer_id = $1 AND status = 'done') AS bookings_as_customer_done,
             (SELECT count(*)::int FROM bookings WHERE customer_id = $1 AND status <> 'done') AS bookings_as_customer_not_done,
             (SELECT count(*)::int FROM orders WHERE buyer_id = $1) AS orders_as_buyer,
             (SELECT count(*)::int FROM orders o JOIN shop_items i ON i.id = o.item_id
               WHERE i.seller_id = $1) AS orders_as_seller,
             (SELECT count(*)::int FROM shop_items WHERE seller_id = $1 AND is_active = TRUE) AS shop_items,
             (SELECT count(*)::int FROM posts WHERE author_id = $1) AS posts,
             (SELECT count(*)::int FROM comments WHERE author_id = $1) AS comments,
             (SELECT count(*)::int FROM friendships WHERE user_low = $1 OR user_high = $1) AS friends,
             (SELECT count(*)::int FROM presence_sessions WHERE user_id = $1) AS presence_sessions,
             (SELECT COALESCE(sum(extract(epoch FROM (COALESCE(offline_at, now()) - online_at))), 0)::bigint
                FROM presence_sessions WHERE user_id = $1) AS total_online_seconds,
             (SELECT max(online_at) FROM presence_sessions WHERE user_id = $1) AS last_online_at,
             (SELECT max(offline_at) FROM presence_sessions WHERE user_id = $1) AS last_offline_at,
             (SELECT min(online_at) FROM presence_sessions
               WHERE user_id = $1 AND offline_at IS NULL) AS current_session_since`,
          [id]
        ),
        query(
          `SELECT b.id, b.service, b.status, b.price, b.scheduled_at, b.created_at,
                  b.customer_id, cu.name AS customer_name, cu.phone AS customer_phone,
                  b.technician_id, tu.name AS technician_name, tu.phone AS technician_phone
           FROM bookings b
           JOIN users cu ON cu.id = b.customer_id
           JOIN users tu ON tu.id = b.technician_id
           WHERE b.customer_id = $1 OR b.technician_id = $1
           ORDER BY b.created_at DESC LIMIT 10`,
          [id]
        ),
        query(
          `SELECT o.id, o.quantity, o.total, o.status, o.created_at,
                  o.buyer_id AS customer_id, bu.name AS customer_name, bu.phone AS customer_phone,
                  i.id AS item_id, i.title AS item_title,
                  i.seller_id, su.name AS seller_name, su.phone AS seller_phone
           FROM orders o
           JOIN shop_items i ON i.id = o.item_id
           JOIN users bu ON bu.id = o.buyer_id
           JOIN users su ON su.id = i.seller_id
           WHERE o.buyer_id = $1 OR i.seller_id = $1
           ORDER BY o.created_at DESC LIMIT 10`,
          [id]
        ),
      ]);
    const c = counts[0];
    return res.json({
      user,
      jobs: {
        total: c.jobs_total,
        done: c.jobs_done,
        not_done: c.jobs_total - c.jobs_done,
        pending: c.jobs_pending,
        accepted: c.jobs_accepted,
        cancelled: c.jobs_cancelled,
        profile_jobs_done: user.profile_jobs_done,
      },
      counts: {
        bookings_as_customer: c.bookings_as_customer,
        bookings_as_customer_done: c.bookings_as_customer_done,
        bookings_as_customer_not_done: c.bookings_as_customer_not_done,
        orders_as_buyer: c.orders_as_buyer,
        orders_as_seller: c.orders_as_seller,
        shop_items: c.shop_items,
        posts: c.posts,
        comments: c.comments,
        friends: c.friends,
      },
      presence: {
        is_online: user.is_online,
        last_seen_at: user.last_seen_at,
        sessions: c.presence_sessions,
        total_online_seconds: Number(c.total_online_seconds),
        last_online_at: c.last_online_at,
        last_offline_at: c.last_offline_at,
        current_session_since: c.current_session_since,
      },
      recent: { bookings: recentBookings, orders: recentOrders },
    });
  })
);

/** PATCH /api/admin/users/:id  Body: { is_active?, role? } */
router.patch(
  '/admin/users/:id',
  wrap(async (req, res) => {
    const b = req.body || {};
    const fields = [];
    const params = [];
    if (b.is_active !== undefined) {
      params.push(Boolean(b.is_active));
      fields.push(`is_active = $${params.length}`);
    }
    if (b.role !== undefined) {
      if (!['user', 'technician', 'admin'].includes(b.role)) return badRequest(res, 'invalid role');
      params.push(b.role);
      fields.push(`role = $${params.length}`);
    }
    if (!fields.length) return badRequest(res, 'nothing to update');
    params.push(Number(req.params.id) || 0);
    const { rows } = await query(
      `UPDATE users SET ${fields.join(', ')}, updated_at = now()
       WHERE id = $${params.length}
       RETURNING id, role, name, email, phone, is_online, is_active, last_seen_at`,
      params
    );
    if (!rows[0]) return res.status(404).json({ error: 'User not found' });
    if (rows[0].role === 'technician') {
      await query(
        'INSERT INTO technician_profiles (user_id) VALUES ($1) ON CONFLICT DO NOTHING',
        [rows[0].id]
      );
    }
    return res.json({ user: rows[0] });
  })
);

/**
 * POST /api/admin/users/:id/message  (alias: POST /api/admin/message {user_id})
 * Body: { body, attachment_url? }
 * Sends a DM from the admin to that user (get-or-create 1:1 conversation,
 * same as /api/messages/dm) and drops them an in-app notification.
 */
async function adminMessage(req, res) {
  const b = req.body || {};
  const targetId = Number(req.params.id || b.user_id) || 0;
  const body = cleanStr(b.body, 4000);
  if (!targetId) return badRequest(res, 'user id is required');
  if (targetId === req.user.id) return badRequest(res, 'cannot message yourself');
  if (!body && !b.attachment_url) return badRequest(res, 'body or attachment_url is required');

  const { rows: target } = await query('SELECT id, name FROM users WHERE id = $1', [targetId]);
  if (!target[0]) return res.status(404).json({ error: 'User not found' });

  const { rows: existing } = await query(
    `SELECT c.id FROM conversations c
     JOIN conversation_members m1 ON m1.conversation_id = c.id AND m1.user_id = $1
     JOIN conversation_members m2 ON m2.conversation_id = c.id AND m2.user_id = $2
     WHERE c.type = 'dm'
       AND (SELECT count(*) FROM conversation_members m WHERE m.conversation_id = c.id) = 2
     LIMIT 1`,
    [req.user.id, targetId]
  );
  let conversationId = existing[0] && existing[0].id;
  if (!conversationId) {
    const { rows } = await query(
      "INSERT INTO conversations (type, created_by) VALUES ('dm', $1) RETURNING id",
      [req.user.id]
    );
    conversationId = rows[0].id;
    await query(
      'INSERT INTO conversation_members (conversation_id, user_id) VALUES ($1,$2),($1,$3)',
      [conversationId, req.user.id, targetId]
    );
  }
  const { rows: msg } = await query(
    `INSERT INTO messages (conversation_id, sender_id, body, attachment_url)
     VALUES ($1,$2,$3,$4) RETURNING *`,
    [conversationId, req.user.id, body, b.attachment_url || null]
  );
  notifyUser(targetId, 'message', 'Admin থেকে মেসেজ', body.slice(0, 120), {
    conversation_id: conversationId,
    from_user_id: req.user.id,
    from_admin: true,
  }).catch(() => {});
  return res.status(201).json({ conversation_id: conversationId, message: msg[0] });
}
router.post('/admin/users/:id/message', wrap(adminMessage));
router.post('/admin/message', wrap(adminMessage));

// ---------------------------------------------------------------------------
// Presence history (online_at / offline_at sessions)
// ---------------------------------------------------------------------------

const PRESENCE_SELECT = `
  SELECT ps.id, ps.user_id, u.name AS user_name, u.role AS user_role,
         u.phone AS user_phone, u.email AS user_email,
         u.is_online, u.last_seen_at,
         ps.online_at, ps.offline_at, ps.source,
         (ps.offline_at IS NULL) AS is_open,
         extract(epoch FROM (COALESCE(ps.offline_at, now()) - ps.online_at))::bigint
           AS duration_seconds
  FROM presence_sessions ps JOIN users u ON u.id = ps.user_id`;

/**
 * GET /api/admin/presence?search=&role=&online=1|0&user_id=
 * All presence sessions, newest first. Search matches name/email/phone/ID.
 * online=1 = currently-open sessions only, online=0 = closed sessions.
 */
router.get(
  '/admin/presence',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const where = ['TRUE'];
    const params = [];
    if (['user', 'technician', 'admin'].includes(req.query.role)) {
      params.push(req.query.role);
      where.push(`u.role = $${params.length}`);
    }
    if (req.query.online === '1') where.push('ps.offline_at IS NULL');
    if (req.query.online === '0') where.push('ps.offline_at IS NOT NULL');
    if (req.query.user_id) {
      params.push(Number(req.query.user_id) || 0);
      where.push(`ps.user_id = $${params.length}`);
    }
    if (req.query.search) {
      const term = String(req.query.search).trim();
      params.push(`%${term}%`);
      const like = `$${params.length}`;
      let clause = `(u.name ILIKE ${like} OR u.email ILIKE ${like} OR u.phone ILIKE ${like}`;
      if (/^\d+$/.test(term)) {
        params.push(Number(term));
        clause += ` OR u.id = $${params.length}`;
      }
      where.push(`${clause})`);
    }
    params.push(limit, offset);
    const [{ rows }, counts] = await Promise.all([
      query(
        `${PRESENCE_SELECT} WHERE ${where.join(' AND ')}
         ORDER BY ps.online_at DESC
         LIMIT $${params.length - 1} OFFSET $${params.length}`,
        params
      ),
      onlineCounts(),
    ]);
    return res.json({
      sessions: rows.map((r) => ({ ...r, duration_seconds: Number(r.duration_seconds) })),
      counts,
    });
  })
);

/** GET /api/admin/users/:id/presence - one user's online/offline history + summary */
router.get(
  '/admin/users/:id/presence',
  wrap(async (req, res) => {
    const id = Number(req.params.id) || 0;
    const { rows: userRows } = await query(
      'SELECT id, role, name, email, phone, is_online, last_seen_at FROM users WHERE id = $1',
      [id]
    );
    if (!userRows[0]) return res.status(404).json({ error: 'User not found' });
    const { limit, offset } = pagination(req);
    const [{ rows }, { rows: summary }] = await Promise.all([
      query(
        `${PRESENCE_SELECT} WHERE ps.user_id = $1
         ORDER BY ps.online_at DESC LIMIT $2 OFFSET $3`,
        [id, limit, offset]
      ),
      query(
        `SELECT count(*)::int AS sessions,
                COALESCE(sum(extract(epoch FROM (COALESCE(offline_at, now()) - online_at))), 0)::bigint
                  AS total_online_seconds,
                max(online_at) AS last_online_at,
                max(offline_at) AS last_offline_at,
                min(online_at) FILTER (WHERE offline_at IS NULL) AS current_session_since
         FROM presence_sessions WHERE user_id = $1`,
        [id]
      ),
    ]);
    return res.json({
      user: userRows[0],
      summary: {
        ...summary[0],
        total_online_seconds: Number(summary[0].total_online_seconds),
      },
      sessions: rows.map((r) => ({ ...r, duration_seconds: Number(r.duration_seconds) })),
    });
  })
);

// ---------------------------------------------------------------------------
// App settings (theme / icon / texts / banner / notice / ad placements)
// ---------------------------------------------------------------------------

/** GET /api/admin/settings - full stored settings row */
router.get(
  '/admin/settings',
  wrap(async (req, res) => {
    const settings = await getAppSettings();
    return res.json({
      settings: {
        ...settings,
        settings: { ...DEFAULT_SETTINGS.settings, ...(settings.settings || {}) },
        ad_placements: normalizePlacements(undefined, settings.ad_placements).value,
      },
    });
  })
);

/**
 * PUT|PATCH /api/admin/settings
 * Body (all optional, partial): { theme?, icon_url?, texts?, banner?,
 *   notice?, ad_placements?, settings?,
 *   developer_credit?, whatsapp_url?, telegram_url? }
 * developer_credit/whatsapp_url/telegram_url are convenience top-level
 * fields stored in the settings JSON (also settable via settings:{...}).
 * JSON objects (theme/texts/banner/notice/settings) are shallow-merged into
 * the stored value, ad_placements is merged per section, icon_url replaces
 * (send "" or null to clear). ad_placements also syncs ads_settings.
 */
async function updateSettings(req, res) {
  const b = req.body || {};
  for (const key of ['theme', 'texts', 'banner', 'notice', 'settings']) {
    if (b[key] !== undefined && !isObj(b[key])) return badRequest(res, `${key} must be an object`);
  }
  if (b.icon_url !== undefined && b.icon_url !== null && typeof b.icon_url !== 'string') {
    return badRequest(res, 'icon_url must be a string or null');
  }
  // Convenience top-level contact/credit fields, stored in settings JSON.
  for (const key of ['developer_credit', 'whatsapp_url', 'telegram_url']) {
    if (b[key] !== undefined) {
      if (typeof b[key] !== 'string') return badRequest(res, `${key} must be a string`);
      b.settings = { ...(b.settings || {}), [key]: cleanStr(b[key], 2048) };
    }
  }
  const current = await getAppSettings();
  let placements = null;
  if (b.ad_placements !== undefined) {
    const norm = normalizePlacements(b.ad_placements, current.ad_placements);
    if (norm.error) return badRequest(res, norm.error);
    placements = norm.value;
  }
  const merged = (key) =>
    b[key] !== undefined ? JSON.stringify({ ...(current[key] || {}), ...b[key] }) : null;
  const { rows } = await query(
    `UPDATE app_settings SET
       theme = COALESCE($1::jsonb, theme),
       icon_url = CASE WHEN $2::boolean THEN $3 ELSE icon_url END,
       texts = COALESCE($4::jsonb, texts),
       banner = COALESCE($5::jsonb, banner),
       notice = COALESCE($6::jsonb, notice),
       ad_placements = COALESCE($7::jsonb, ad_placements),
       settings = COALESCE($8::jsonb, settings),
       updated_by = $9, updated_at = now()
     WHERE id = 1 RETURNING *`,
    [
      merged('theme'),
      b.icon_url !== undefined,
      b.icon_url ? cleanStr(b.icon_url, 2048) : null,
      merged('texts'),
      merged('banner'),
      merged('notice'),
      placements ? JSON.stringify(placements) : null,
      merged('settings'),
      req.user.id,
    ]
  );
  if (placements) {
    await query(
      `UPDATE ads_settings SET placements = $1::jsonb, updated_by = $2, updated_at = now()
       WHERE id = 1`,
      [JSON.stringify(placements), req.user.id]
    );
  }
  return res.json({
    settings: {
      ...rows[0],
      settings: { ...DEFAULT_SETTINGS.settings, ...(rows[0].settings || {}) },
      ad_placements: normalizePlacements(undefined, rows[0].ad_placements).value,
    },
  });
}
router.put('/admin/settings', wrap(updateSettings));
router.patch('/admin/settings', wrap(updateSettings));

// ---------------------------------------------------------------------------
// Banners CRUD
// ---------------------------------------------------------------------------

function bannerInput(b, partial) {
  const out = {};
  if (b.image_url !== undefined) out.image_url = cleanStr(b.image_url, 2048);
  if (b.title !== undefined) out.title = cleanStr(b.title, 200);
  if (b.description !== undefined) out.description = cleanStr(b.description, 1000);
  if (b.link_url !== undefined) out.link_url = b.link_url ? cleanStr(b.link_url, 2048) : null;
  if (b.placement !== undefined) {
    if (!SECTIONS.includes(b.placement)) {
      return { error: `placement must be one of: ${SECTIONS.join(', ')}` };
    }
    out.placement = b.placement;
  }
  if (b.sort_order !== undefined) out.sort_order = parseInt(b.sort_order, 10) || 0;
  const active = b.is_active !== undefined ? b.is_active : b.active;
  if (active !== undefined) out.is_active = Boolean(active);
  if (!partial && !out.image_url && !out.title) {
    return { error: 'image_url or title is required' };
  }
  return { value: out };
}

/** GET /api/admin/banners?placement=&active=1|0 */
router.get(
  '/admin/banners',
  wrap(async (req, res) => {
    const where = ['TRUE'];
    const params = [];
    if (req.query.placement) {
      if (!SECTIONS.includes(req.query.placement)) {
        return badRequest(res, `placement must be one of: ${SECTIONS.join(', ')}`);
      }
      params.push(req.query.placement);
      where.push(`placement = $${params.length}`);
    }
    if (req.query.active === '1' || req.query.active === '0') {
      params.push(req.query.active === '1');
      where.push(`is_active = $${params.length}`);
    }
    const { rows } = await query(
      `SELECT * FROM banners WHERE ${where.join(' AND ')}
       ORDER BY placement, sort_order ASC, created_at DESC`,
      params
    );
    return res.json({ banners: rows.map(pubBanner) });
  })
);

/** POST /api/admin/banners { image_url, title, description, placement, link_url?, sort_order?, is_active? } */
router.post(
  '/admin/banners',
  wrap(async (req, res) => {
    const { value, error } = bannerInput(req.body || {}, false);
    if (error) return badRequest(res, error);
    const { rows } = await query(
      `INSERT INTO banners (image_url, title, description, placement, link_url, sort_order, is_active, created_by)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING *`,
      [
        value.image_url || '',
        value.title || '',
        value.description || '',
        value.placement || 'dashboard',
        value.link_url || null,
        value.sort_order || 0,
        value.is_active !== undefined ? value.is_active : true,
        req.user.id,
      ]
    );
    return res.status(201).json({ banner: pubBanner(rows[0]) });
  })
);

/** PATCH /api/admin/banners/:id - partial update */
router.patch(
  '/admin/banners/:id',
  wrap(async (req, res) => {
    const { value, error } = bannerInput(req.body || {}, true);
    if (error) return badRequest(res, error);
    const fields = [];
    const params = [];
    for (const [key, val] of Object.entries(value)) {
      params.push(val);
      fields.push(`${key} = $${params.length}`);
    }
    if (!fields.length) return badRequest(res, 'nothing to update');
    params.push(Number(req.params.id) || 0);
    const { rows } = await query(
      `UPDATE banners SET ${fields.join(', ')}, updated_at = now()
       WHERE id = $${params.length} RETURNING *`,
      params
    );
    if (!rows[0]) return res.status(404).json({ error: 'Banner not found' });
    return res.json({ banner: pubBanner(rows[0]) });
  })
);

/** DELETE /api/admin/banners/:id */
router.delete(
  '/admin/banners/:id',
  wrap(async (req, res) => {
    const { rowCount } = await query('DELETE FROM banners WHERE id = $1', [
      Number(req.params.id) || 0,
    ]);
    if (!rowCount) return res.status(404).json({ error: 'Banner not found' });
    return res.json({ ok: true });
  })
);

// ---------------------------------------------------------------------------
// App icons CRUD (one active icon; served in /api/config)
// ---------------------------------------------------------------------------

function iconInput(b, partial) {
  const out = {};
  if (b.name !== undefined) out.name = cleanStr(b.name, 200);
  if (b.image_url !== undefined) out.image_url = cleanStr(b.image_url, 2048);
  if (b.sort_order !== undefined) out.sort_order = parseInt(b.sort_order, 10) || 0;
  const active = b.is_active !== undefined ? b.is_active : b.active;
  if (active !== undefined) out.is_active = Boolean(active);
  if (!partial && !out.image_url && !out.name) {
    return { error: 'image_url or name is required' };
  }
  return { value: out };
}

/** GET /api/admin/app-icons (alias /api/admin/icons) */
async function listIcons(req, res) {
  const { rows } = await query(
    'SELECT * FROM app_icons ORDER BY sort_order ASC, created_at DESC'
  );
  return res.json({ app_icons: rows.map(pubBanner) });
}
router.get('/admin/app-icons', wrap(listIcons));
router.get('/admin/icons', wrap(listIcons));

/**
 * POST /api/admin/app-icons { name, image_url, is_active?, sort_order? }
 * is_active:true makes this the active icon (previous active is turned off).
 */
async function createIcon(req, res) {
  const { value, error } = iconInput(req.body || {}, false);
  if (error) return badRequest(res, error);
  if (value.is_active) {
    await query('UPDATE app_icons SET is_active = FALSE, updated_at = now() WHERE is_active = TRUE');
  }
  const { rows } = await query(
    `INSERT INTO app_icons (name, image_url, is_active, sort_order, created_by)
     VALUES ($1,$2,$3,$4,$5) RETURNING *`,
    [value.name || '', value.image_url || '', Boolean(value.is_active),
     value.sort_order || 0, req.user.id]
  );
  return res.status(201).json({ app_icon: pubBanner(rows[0]) });
}
router.post('/admin/app-icons', wrap(createIcon));
router.post('/admin/icons', wrap(createIcon));

/** PATCH /api/admin/app-icons/:id - partial; is_active:true switches the active icon */
async function updateIcon(req, res) {
  const { value, error } = iconInput(req.body || {}, true);
  if (error) return badRequest(res, error);
  const fields = [];
  const params = [];
  for (const [key, val] of Object.entries(value)) {
    params.push(val);
    fields.push(`${key} = $${params.length}`);
  }
  if (!fields.length) return badRequest(res, 'nothing to update');
  if (value.is_active) {
    await query(
      'UPDATE app_icons SET is_active = FALSE, updated_at = now() WHERE is_active = TRUE AND id <> $1',
      [Number(req.params.id) || 0]
    );
  }
  params.push(Number(req.params.id) || 0);
  const { rows } = await query(
    `UPDATE app_icons SET ${fields.join(', ')}, updated_at = now()
     WHERE id = $${params.length} RETURNING *`,
    params
  );
  if (!rows[0]) return res.status(404).json({ error: 'App icon not found' });
  return res.json({ app_icon: pubBanner(rows[0]) });
}
router.patch('/admin/app-icons/:id', wrap(updateIcon));
router.patch('/admin/icons/:id', wrap(updateIcon));

/** DELETE /api/admin/app-icons/:id */
async function deleteIcon(req, res) {
  const { rowCount } = await query('DELETE FROM app_icons WHERE id = $1', [
    Number(req.params.id) || 0,
  ]);
  if (!rowCount) return res.status(404).json({ error: 'App icon not found' });
  return res.json({ ok: true });
}
router.delete('/admin/app-icons/:id', wrap(deleteIcon));
router.delete('/admin/icons/:id', wrap(deleteIcon));

// ---------------------------------------------------------------------------
// Broadcast notification
// ---------------------------------------------------------------------------

/**
 * POST /api/admin/notifications/broadcast
 * Body: { title, body?, type?='system', data?, role?: 'user'|'technician'|'admin',
 *         user_ids?: [] }
 * In-app notification row for every active recipient (sender excluded).
 * Push is still a stub - rows only.
 */
router.post(
  '/admin/notifications/broadcast',
  wrap(async (req, res) => {
    const b = req.body || {};
    const title = cleanStr(b.title, 200);
    if (!title) return badRequest(res, 'title is required');
    if (b.role !== undefined && !['user', 'technician', 'admin'].includes(b.role)) {
      return badRequest(res, 'role must be user, technician or admin');
    }
    if (b.data !== undefined && !isObj(b.data)) return badRequest(res, 'data must be an object');
    const userIds = Array.isArray(b.user_ids)
      ? [...new Set(b.user_ids.map(Number).filter(Boolean))]
      : null;
    const recipients = await broadcastNotification({
      title,
      body: cleanStr(b.body, 2000),
      type: cleanStr(b.type, 50) || 'system',
      data: b.data || {},
      role: b.role || null,
      userIds: userIds && userIds.length ? userIds : null,
      excludeUserId: req.user.id,
    });
    return res.status(201).json({ ok: true, recipients });
  })
);

// ---------------------------------------------------------------------------
// Orders / bookings (with customer linkage) + status control
// ---------------------------------------------------------------------------

/**
 * GET /api/admin/orders?status=&search=&customer_id=&seller_id=
 * Search: customer/seller name or phone, item title, or exact order/customer ID.
 * Rows carry customer_id (= buyer_id) and seller_id with names/phones,
 * customer/seller is_online + last_seen_at.
 */
router.get(
  '/admin/orders',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const where = ['TRUE'];
    const params = [];
    if (req.query.status) {
      if (!ORDER_STATUSES.includes(req.query.status)) return badRequest(res, 'invalid status');
      params.push(req.query.status);
      where.push(`o.status = $${params.length}`);
    }
    const customerId = Number(req.query.customer_id || req.query.buyer_id) || 0;
    if (customerId) {
      params.push(customerId);
      where.push(`o.buyer_id = $${params.length}`);
    }
    if (Number(req.query.seller_id)) {
      params.push(Number(req.query.seller_id));
      where.push(`i.seller_id = $${params.length}`);
    }
    if (req.query.search) {
      const term = String(req.query.search).trim();
      params.push(`%${term}%`);
      const like = `$${params.length}`;
      let clause =
        `(bu.name ILIKE ${like} OR bu.phone ILIKE ${like} OR su.name ILIKE ${like}` +
        ` OR su.phone ILIKE ${like} OR i.title ILIKE ${like}`;
      if (/^\d+$/.test(term)) {
        params.push(Number(term));
        clause += ` OR o.id = $${params.length} OR o.buyer_id = $${params.length}`;
      }
      where.push(`${clause})`);
    }
    params.push(limit, offset);
    const { rows } = await query(
      `SELECT o.id, o.quantity, o.total, o.status, o.created_at, o.updated_at,
              o.buyer_id AS customer_id, o.buyer_id,
              bu.name AS customer_name, bu.phone AS customer_phone,
              bu.email AS customer_email, bu.is_online AS customer_is_online,
              bu.last_seen_at AS customer_last_seen_at,
              i.id AS item_id, i.title AS item_title, i.image_url AS item_image,
              i.price AS item_price, i.seller_id,
              su.name AS seller_name, su.phone AS seller_phone,
              su.is_online AS seller_is_online, su.last_seen_at AS seller_last_seen_at
       FROM orders o
       JOIN shop_items i ON i.id = o.item_id
       JOIN users bu ON bu.id = o.buyer_id
       JOIN users su ON su.id = i.seller_id
       WHERE ${where.join(' AND ')}
       ORDER BY o.created_at DESC
       LIMIT $${params.length - 1} OFFSET $${params.length}`,
      params
    );
    return res.json({ orders: rows });
  })
);

/** PATCH /api/admin/orders/:id { status } - notifies the customer */
router.patch(
  '/admin/orders/:id',
  wrap(async (req, res) => {
    const status = String((req.body || {}).status || '');
    if (!ORDER_STATUSES.includes(status)) return badRequest(res, 'invalid status');
    const { rows } = await query(
      `UPDATE orders SET status = $1, updated_at = now() WHERE id = $2
       RETURNING id, buyer_id AS customer_id, buyer_id, item_id, quantity, total, status, created_at, updated_at`,
      [status, Number(req.params.id) || 0]
    );
    if (!rows[0]) return res.status(404).json({ error: 'Order not found' });
    notifyUser(rows[0].customer_id, 'order', 'অর্ডারের অবস্থা বদলেছে', `Status: ${status}`, {
      order_id: rows[0].id,
      status,
    }).catch(() => {});
    return res.json({ order: rows[0] });
  })
);

/**
 * GET /api/admin/bookings?status=&search=&customer_id=&technician_id=
 * Search: customer/technician name or phone, service, or exact booking/user ID.
 * Rows carry customer_id and technician_id with names/phones/online/last_seen.
 */
router.get(
  '/admin/bookings',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const where = ['TRUE'];
    const params = [];
    if (req.query.status) {
      if (!BOOKING_STATUSES.includes(req.query.status)) return badRequest(res, 'invalid status');
      params.push(req.query.status);
      where.push(`b.status = $${params.length}`);
    }
    if (Number(req.query.customer_id)) {
      params.push(Number(req.query.customer_id));
      where.push(`b.customer_id = $${params.length}`);
    }
    if (Number(req.query.technician_id)) {
      params.push(Number(req.query.technician_id));
      where.push(`b.technician_id = $${params.length}`);
    }
    if (req.query.search) {
      const term = String(req.query.search).trim();
      params.push(`%${term}%`);
      const like = `$${params.length}`;
      let clause =
        `(cu.name ILIKE ${like} OR cu.phone ILIKE ${like} OR tu.name ILIKE ${like}` +
        ` OR tu.phone ILIKE ${like} OR b.service ILIKE ${like}`;
      if (/^\d+$/.test(term)) {
        params.push(Number(term));
        clause +=
          ` OR b.id = $${params.length} OR b.customer_id = $${params.length}` +
          ` OR b.technician_id = $${params.length}`;
      }
      where.push(`${clause})`);
    }
    params.push(limit, offset);
    const { rows } = await query(
      `SELECT b.id, b.service, b.description, b.address, b.scheduled_at, b.price,
              b.status, b.created_at, b.updated_at,
              b.customer_id, cu.name AS customer_name, cu.phone AS customer_phone,
              cu.email AS customer_email, cu.is_online AS customer_is_online,
              cu.last_seen_at AS customer_last_seen_at,
              b.technician_id, tu.name AS technician_name, tu.phone AS technician_phone,
              tu.email AS technician_email, tu.is_online AS technician_is_online,
              tu.last_seen_at AS technician_last_seen_at
       FROM bookings b
       JOIN users cu ON cu.id = b.customer_id
       JOIN users tu ON tu.id = b.technician_id
       WHERE ${where.join(' AND ')}
       ORDER BY b.created_at DESC
       LIMIT $${params.length - 1} OFFSET $${params.length}`,
      params
    );
    return res.json({ bookings: rows });
  })
);

/** PATCH /api/admin/bookings/:id { status, price? } - notifies customer + technician */
router.patch(
  '/admin/bookings/:id',
  wrap(async (req, res) => {
    const b = req.body || {};
    const status = String(b.status || '');
    if (!BOOKING_STATUSES.includes(status)) return badRequest(res, 'invalid status');
    const { rows } = await query(
      `UPDATE bookings SET status = $1, price = COALESCE($2, price), updated_at = now()
       WHERE id = $3 RETURNING *`,
      [status, b.price != null ? Number(b.price) : null, Number(req.params.id) || 0]
    );
    if (!rows[0]) return res.status(404).json({ error: 'Booking not found' });
    for (const uid of [rows[0].customer_id, rows[0].technician_id]) {
      notifyUser(uid, 'booking', 'বুকিংয়ের অবস্থা বদলেছে', `Status: ${status}`, {
        booking_id: rows[0].id,
        status,
      }).catch(() => {});
    }
    return res.json({ booking: rows[0] });
  })
);

// ---------------------------------------------------------------------------
// Feed moderation
// ---------------------------------------------------------------------------

/** GET /api/admin/feed?search=&category=&author_id= */
router.get(
  '/admin/feed',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const where = ['TRUE'];
    const params = [];
    if (req.query.category) {
      params.push(req.query.category);
      where.push(`p.category = $${params.length}`);
    }
    if (Number(req.query.author_id)) {
      params.push(Number(req.query.author_id));
      where.push(`p.author_id = $${params.length}`);
    }
    if (req.query.search) {
      params.push(`%${String(req.query.search).trim()}%`);
      where.push(`(p.body ILIKE $${params.length} OR u.name ILIKE $${params.length})`);
    }
    params.push(limit, offset);
    const { rows } = await query(
      `SELECT p.*, u.name AS author_name, u.avatar_url AS author_avatar, u.role AS author_role,
              u.is_online AS author_is_online, u.last_seen_at AS author_last_seen_at,
              (SELECT count(*)::int FROM comments c WHERE c.post_id = p.id) AS comment_count,
              (SELECT count(*)::int FROM post_shares s WHERE s.post_id = p.id) AS share_count,
              (SELECT count(*)::int FROM post_reactions r WHERE r.post_id = p.id) AS reaction_count
       FROM posts p JOIN users u ON u.id = p.author_id
       WHERE ${where.join(' AND ')}
       ORDER BY p.created_at DESC
       LIMIT $${params.length - 1} OFFSET $${params.length}`,
      params
    );
    return res.json({ posts: rows });
  })
);

/** DELETE /api/admin/feed/:id - moderation delete (cascades comments/reactions) */
router.delete(
  '/admin/feed/:id',
  wrap(async (req, res) => {
    const { rowCount } = await query('DELETE FROM posts WHERE id = $1', [
      Number(req.params.id) || 0,
    ]);
    if (!rowCount) return res.status(404).json({ error: 'Post not found' });
    return res.json({ ok: true });
  })
);

/** GET /api/admin/feed/:id/comments */
router.get(
  '/admin/feed/:id/comments',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const { rows } = await query(
      `SELECT c.*, u.name AS author_name, u.avatar_url AS author_avatar, u.role AS author_role
       FROM comments c JOIN users u ON u.id = c.author_id
       WHERE c.post_id = $1 ORDER BY c.created_at ASC LIMIT $2 OFFSET $3`,
      [Number(req.params.id) || 0, limit, offset]
    );
    return res.json({ comments: rows });
  })
);

/** DELETE /api/admin/comments/:id - moderation delete */
router.delete(
  '/admin/comments/:id',
  wrap(async (req, res) => {
    const { rowCount } = await query('DELETE FROM comments WHERE id = $1', [
      Number(req.params.id) || 0,
    ]);
    if (!rowCount) return res.status(404).json({ error: 'Comment not found' });
    return res.json({ ok: true });
  })
);

// ---------------------------------------------------------------------------
// Ads settings (legacy endpoint; placements synced with app_settings)
// ---------------------------------------------------------------------------

/** GET /api/admin/ads */
router.get(
  '/admin/ads',
  wrap(async (req, res) => {
    const [ads, settings] = await Promise.all([getAdsSettings(), getAppSettings()]);
    return res.json({
      ads: {
        ...ads,
        placements: normalizePlacements(undefined, settings.ad_placements).value,
      },
    });
  })
);

/**
 * PUT /api/admin/ads
 * Body: { enabled?, placements?: { dashboard|feed|messenger|shop|profile:
 *         {enabled, interval} }, direct_link?: { enabled, url, label } }
 * placements is merged per section and synced to app_settings.ad_placements
 * (what /api/config serves).
 */
router.put(
  '/admin/ads',
  wrap(async (req, res) => {
    const b = req.body || {};
    if (b.direct_link !== undefined && !isObj(b.direct_link)) {
      return badRequest(res, 'direct_link must be an object');
    }
    let placements = null;
    if (b.placements !== undefined) {
      const current = await getAppSettings();
      const norm = normalizePlacements(b.placements, current.ad_placements);
      if (norm.error) return badRequest(res, norm.error);
      placements = norm.value;
    }
    await getAdsSettings(); // ensure the singleton row exists
    const { rows } = await query(
      `UPDATE ads_settings SET
         enabled = COALESCE($1, enabled),
         placements = COALESCE($2::jsonb, placements),
         direct_link = COALESCE($3::jsonb, direct_link),
         updated_by = $4, updated_at = now()
       WHERE id = 1 RETURNING *`,
      [
        b.enabled !== undefined ? Boolean(b.enabled) : null,
        placements ? JSON.stringify(placements) : null,
        b.direct_link !== undefined ? JSON.stringify(b.direct_link) : null,
        req.user.id,
      ]
    );
    if (placements) {
      await query(
        `UPDATE app_settings SET ad_placements = $1::jsonb, updated_by = $2, updated_at = now()
         WHERE id = 1`,
        [JSON.stringify(placements), req.user.id]
      );
    }
    return res.json({ ads: rows[0] });
  })
);

module.exports = router;
