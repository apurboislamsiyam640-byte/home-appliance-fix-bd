'use strict';
const express = require('express');
const { query } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { wrap, badRequest, pagination } = require('../utils');

const router = express.Router();
router.use(requireAuth);

const REACTIONS = ['like', 'love', 'haha', 'wow', 'sad'];

const POST_SELECT = `
  SELECT p.*, u.name AS author_name, u.avatar_url AS author_avatar, u.role AS author_role,
    (SELECT count(*)::int FROM comments c WHERE c.post_id = p.id) AS comment_count,
    (SELECT count(*)::int FROM post_shares s WHERE s.post_id = p.id) AS share_count,
    COALESCE((SELECT json_object_agg(r.reaction, r.cnt) FROM (
       SELECT reaction, count(*)::int AS cnt FROM post_reactions
       WHERE post_id = p.id GROUP BY reaction) r), '{}'::json) AS reactions,
    (SELECT reaction FROM post_reactions WHERE post_id = p.id AND user_id = $1) AS my_reaction
  FROM posts p JOIN users u ON u.id = p.author_id`;

/** GET /api/feed?limit=&offset=&category= */
router.get(
  '/',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const params = [req.user.id];
    let where = '';
    if (req.query.category) {
      params.push(req.query.category);
      where = `WHERE p.category = $${params.length}`;
    }
    params.push(limit, offset);
    const { rows } = await query(
      `${POST_SELECT} ${where} ORDER BY p.created_at DESC
       LIMIT $${params.length - 1} OFFSET $${params.length}`,
      params
    );
    return res.json({ posts: rows });
  })
);

/** POST /api/feed  Body: { body, image_url?, category? } */
router.post(
  '/',
  wrap(async (req, res) => {
    const b = req.body || {};
    const body = String(b.body || '').trim();
    if (!body && !b.image_url) return badRequest(res, 'body or image_url is required');
    const { rows } = await query(
      'INSERT INTO posts (author_id, body, image_url, category) VALUES ($1,$2,$3,$4) RETURNING *',
      [req.user.id, body, b.image_url || null, b.category || null]
    );
    return res.status(201).json({ post: rows[0] });
  })
);

/** GET /api/feed/:id */
router.get(
  '/:id',
  wrap(async (req, res) => {
    const { rows } = await query(`${POST_SELECT} WHERE p.id = $2`, [
      req.user.id,
      Number(req.params.id) || 0,
    ]);
    if (!rows[0]) return res.status(404).json({ error: 'Post not found' });
    return res.json({ post: rows[0] });
  })
);

/** DELETE /api/feed/:id - own post or admin */
router.delete(
  '/:id',
  wrap(async (req, res) => {
    const { rowCount } = await query(
      'DELETE FROM posts WHERE id = $1 AND (author_id = $2 OR $3 = $4)',
      [Number(req.params.id) || 0, req.user.id, req.user.role, 'admin']
    );
    if (!rowCount) return res.status(404).json({ error: 'Post not found or not yours' });
    return res.json({ ok: true });
  })
);

/** PUT /api/feed/:id/reactions  Body: { reaction: like|love|haha|wow|sad } */
router.put(
  '/:id/reactions',
  wrap(async (req, res) => {
    const reaction = String((req.body || {}).reaction || '');
    if (!REACTIONS.includes(reaction)) {
      return badRequest(res, `reaction must be one of: ${REACTIONS.join(', ')}`);
    }
    const { rows: post } = await query('SELECT id FROM posts WHERE id = $1', [
      Number(req.params.id) || 0,
    ]);
    if (!post[0]) return res.status(404).json({ error: 'Post not found' });
    await query(
      `INSERT INTO post_reactions (post_id, user_id, reaction) VALUES ($1,$2,$3)
       ON CONFLICT (post_id, user_id) DO UPDATE SET reaction = EXCLUDED.reaction`,
      [post[0].id, req.user.id, reaction]
    );
    return res.json({ ok: true, reaction });
  })
);

/** DELETE /api/feed/:id/reactions */
router.delete(
  '/:id/reactions',
  wrap(async (req, res) => {
    await query('DELETE FROM post_reactions WHERE post_id = $1 AND user_id = $2', [
      Number(req.params.id) || 0,
      req.user.id,
    ]);
    return res.json({ ok: true });
  })
);

/** GET /api/feed/:id/comments */
router.get(
  '/:id/comments',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const { rows } = await query(
      `SELECT c.*, u.name AS author_name, u.avatar_url AS author_avatar
       FROM comments c JOIN users u ON u.id = c.author_id
       WHERE c.post_id = $1 ORDER BY c.created_at ASC LIMIT $2 OFFSET $3`,
      [Number(req.params.id) || 0, limit, offset]
    );
    return res.json({ comments: rows });
  })
);

/** POST /api/feed/:id/comments  Body: { body } */
router.post(
  '/:id/comments',
  wrap(async (req, res) => {
    const body = String((req.body || {}).body || '').trim();
    if (!body) return badRequest(res, 'body is required');
    const { rows: post } = await query('SELECT id FROM posts WHERE id = $1', [
      Number(req.params.id) || 0,
    ]);
    if (!post[0]) return res.status(404).json({ error: 'Post not found' });
    const { rows } = await query(
      'INSERT INTO comments (post_id, author_id, body) VALUES ($1,$2,$3) RETURNING *',
      [post[0].id, req.user.id, body]
    );
    return res.status(201).json({ comment: rows[0] });
  })
);

/** POST /api/feed/:id/share - one share per user per post, returns count */
router.post(
  '/:id/share',
  wrap(async (req, res) => {
    const { rows: post } = await query('SELECT id FROM posts WHERE id = $1', [
      Number(req.params.id) || 0,
    ]);
    if (!post[0]) return res.status(404).json({ error: 'Post not found' });
    await query(
      'INSERT INTO post_shares (post_id, user_id) VALUES ($1,$2) ON CONFLICT DO NOTHING',
      [post[0].id, req.user.id]
    );
    const { rows } = await query(
      'SELECT count(*)::int AS share_count FROM post_shares WHERE post_id = $1',
      [post[0].id]
    );
    return res.json({ ok: true, share_count: rows[0].share_count });
  })
);

module.exports = router;
