'use strict';
const express = require('express');
const { query } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { wrap, badRequest, pagination } = require('../utils');
const { notifyUser } = require('../services/notifications');

const router = express.Router();
router.use(requireAuth);

async function isMember(conversationId, userId) {
  const { rows } = await query(
    'SELECT 1 FROM conversation_members WHERE conversation_id = $1 AND user_id = $2',
    [conversationId, userId]
  );
  return Boolean(rows[0]);
}

/** POST /api/messages/dm  Body: { user_id } - get-or-create 1:1 conversation */
router.post(
  '/dm',
  wrap(async (req, res) => {
    const otherId = Number((req.body || {}).user_id);
    if (!otherId || otherId === req.user.id) return badRequest(res, 'valid user_id is required');
    const { rows: target } = await query(
      'SELECT id FROM users WHERE id = $1 AND is_active = TRUE',
      [otherId]
    );
    if (!target[0]) return res.status(404).json({ error: 'User not found' });

    const { rows: existing } = await query(
      `SELECT c.id FROM conversations c
       JOIN conversation_members m1 ON m1.conversation_id = c.id AND m1.user_id = $1
       JOIN conversation_members m2 ON m2.conversation_id = c.id AND m2.user_id = $2
       WHERE c.type = 'dm'
         AND (SELECT count(*) FROM conversation_members m WHERE m.conversation_id = c.id) = 2
       LIMIT 1`,
      [req.user.id, otherId]
    );
    if (existing[0]) return res.json({ conversation_id: existing[0].id, created: false });

    const { rows } = await query(
      "INSERT INTO conversations (type, created_by) VALUES ('dm', $1) RETURNING id",
      [req.user.id]
    );
    await query(
      'INSERT INTO conversation_members (conversation_id, user_id) VALUES ($1,$2),($1,$3)',
      [rows[0].id, req.user.id, otherId]
    );
    return res.status(201).json({ conversation_id: rows[0].id, created: true });
  })
);

/** POST /api/messages/groups  Body: { title, member_ids: [] } */
router.post(
  '/groups',
  wrap(async (req, res) => {
    const b = req.body || {};
    const title = String(b.title || '').trim();
    if (!title) return badRequest(res, 'title is required');
    const memberIds = [...new Set((Array.isArray(b.member_ids) ? b.member_ids : []).map(Number))]
      .filter((id) => id && id !== req.user.id);

    const { rows } = await query(
      "INSERT INTO conversations (type, title, created_by) VALUES ('group', $1, $2) RETURNING id",
      [title, req.user.id]
    );
    const conversationId = rows[0].id;
    await query('INSERT INTO conversation_members (conversation_id, user_id) VALUES ($1,$2)', [
      conversationId,
      req.user.id,
    ]);
    if (memberIds.length) {
      await query(
        `INSERT INTO conversation_members (conversation_id, user_id)
         SELECT $1, id FROM users WHERE id = ANY($2::bigint[]) AND is_active = TRUE
         ON CONFLICT DO NOTHING`,
        [conversationId, memberIds]
      );
    }
    return res.status(201).json({ conversation_id: conversationId });
  })
);

/** POST /api/messages/groups/:id/members  Body: { user_id } */
router.post(
  '/groups/:id/members',
  wrap(async (req, res) => {
    const conversationId = Number(req.params.id) || 0;
    if (!(await isMember(conversationId, req.user.id))) {
      return res.status(403).json({ error: 'Not a member of this conversation' });
    }
    const userId = Number((req.body || {}).user_id);
    if (!userId) return badRequest(res, 'user_id is required');
    await query(
      `INSERT INTO conversation_members (conversation_id, user_id)
       SELECT $1, id FROM users WHERE id = $2 AND is_active = TRUE
       ON CONFLICT DO NOTHING`,
      [conversationId, userId]
    );
    return res.json({ ok: true });
  })
);

/** GET /api/messages/conversations - mine, with last message + unread count */
router.get(
  '/conversations',
  wrap(async (req, res) => {
    const { rows } = await query(
      `SELECT c.id, c.type, c.title, c.created_at,
         (SELECT json_agg(json_build_object('id', u.id, 'name', u.name,
                    'avatar_url', u.avatar_url, 'is_online', u.is_online))
          FROM conversation_members m JOIN users u ON u.id = m.user_id
          WHERE m.conversation_id = c.id) AS members,
         (SELECT m.body FROM messages m WHERE m.conversation_id = c.id
          ORDER BY m.created_at DESC LIMIT 1) AS last_message,
         (SELECT max(m.created_at) FROM messages m WHERE m.conversation_id = c.id) AS last_message_at,
         (SELECT count(*)::int FROM messages m
          WHERE m.conversation_id = c.id AND m.sender_id <> $1
            AND (cm.last_read_at IS NULL OR m.created_at > cm.last_read_at)) AS unread
       FROM conversations c
       JOIN conversation_members cm ON cm.conversation_id = c.id AND cm.user_id = $1
       ORDER BY last_message_at DESC NULLS LAST, c.created_at DESC`,
      [req.user.id]
    );
    return res.json({ conversations: rows });
  })
);

/** GET /api/messages/conversations/:id/messages */
router.get(
  '/conversations/:id/messages',
  wrap(async (req, res) => {
    const conversationId = Number(req.params.id) || 0;
    if (!(await isMember(conversationId, req.user.id))) {
      return res.status(403).json({ error: 'Not a member of this conversation' });
    }
    const { limit, offset } = pagination(req);
    const { rows } = await query(
      `SELECT m.*, u.name AS sender_name, u.avatar_url AS sender_avatar
       FROM messages m JOIN users u ON u.id = m.sender_id
       WHERE m.conversation_id = $1 ORDER BY m.created_at DESC LIMIT $2 OFFSET $3`,
      [conversationId, limit, offset]
    );
    await query(
      'UPDATE conversation_members SET last_read_at = now() WHERE conversation_id = $1 AND user_id = $2',
      [conversationId, req.user.id]
    );
    return res.json({ messages: rows.reverse() });
  })
);

/** POST /api/messages/conversations/:id/messages  Body: { body, attachment_url? } */
router.post(
  '/conversations/:id/messages',
  wrap(async (req, res) => {
    const conversationId = Number(req.params.id) || 0;
    if (!(await isMember(conversationId, req.user.id))) {
      return res.status(403).json({ error: 'Not a member of this conversation' });
    }
    const b = req.body || {};
    const body = String(b.body || '').trim();
    if (!body && !b.attachment_url) return badRequest(res, 'body or attachment_url is required');
    const { rows } = await query(
      `INSERT INTO messages (conversation_id, sender_id, body, attachment_url)
       VALUES ($1,$2,$3,$4) RETURNING *`,
      [conversationId, req.user.id, body, b.attachment_url || null]
    );
    // Notify other members (in-app row; push is a stub). TODO: realtime socket.
    const { rows: others } = await query(
      'SELECT user_id FROM conversation_members WHERE conversation_id = $1 AND user_id <> $2',
      [conversationId, req.user.id]
    );
    for (const o of others) {
      notifyUser(o.user_id, 'message', 'নতুন মেসেজ', body.slice(0, 120), {
        conversation_id: conversationId,
        from_user_id: req.user.id,
      }).catch(() => {});
    }
    return res.status(201).json({ message: rows[0] });
  })
);

module.exports = router;
