'use strict';
const express = require('express');
const { query } = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const { wrap, badRequest, pagination } = require('../utils');
const { notifyUser } = require('../services/notifications');

const router = express.Router();
router.use(requireAuth);

/** GET /api/shop/items?category=&search=&seller_id= */
router.get(
  '/items',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const where = ['i.is_active = TRUE'];
    const params = [];
    if (req.query.category) {
      params.push(req.query.category);
      where.push(`i.category = $${params.length}`);
    }
    if (req.query.seller_id) {
      params.push(Number(req.query.seller_id) || 0);
      where.push(`i.seller_id = $${params.length}`);
    }
    if (req.query.search) {
      params.push(`%${req.query.search}%`);
      where.push(`i.title ILIKE $${params.length}`);
    }
    params.push(limit, offset);
    const { rows } = await query(
      `SELECT i.*, u.name AS seller_name, u.avatar_url AS seller_avatar
       FROM shop_items i JOIN users u ON u.id = i.seller_id
       WHERE ${where.join(' AND ')} ORDER BY i.created_at DESC
       LIMIT $${params.length - 1} OFFSET $${params.length}`,
      params
    );
    return res.json({ items: rows });
  })
);

/** POST /api/shop/items - technician/admin sellers only */
router.post(
  '/items',
  requireRole('technician', 'admin'),
  wrap(async (req, res) => {
    const b = req.body || {};
    const title = String(b.title || '').trim();
    const price = Number(b.price);
    if (!title || !(price >= 0)) return badRequest(res, 'title and non-negative price are required');
    const { rows } = await query(
      `INSERT INTO shop_items (seller_id, title, description, category, price, stock, image_url)
       VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING *`,
      [req.user.id, title, b.description || '', b.category || null, price,
       Math.max(Number(b.stock) || 0, 0), b.image_url || null]
    );
    return res.status(201).json({ item: rows[0] });
  })
);

/** PATCH /api/shop/items/:id - own item or admin */
router.patch(
  '/items/:id',
  wrap(async (req, res) => {
    const b = req.body || {};
    const fields = [];
    const params = [];
    for (const key of ['title', 'description', 'category', 'price', 'stock', 'image_url', 'is_active']) {
      if (b[key] !== undefined) {
        params.push(b[key]);
        fields.push(`${key} = $${params.length}`);
      }
    }
    if (!fields.length) return badRequest(res, 'nothing to update');
    params.push(Number(req.params.id) || 0, req.user.id, req.user.role);
    const { rows } = await query(
      `UPDATE shop_items SET ${fields.join(', ')}, updated_at = now()
       WHERE id = $${params.length - 2} AND (seller_id = $${params.length - 1} OR $${params.length} = 'admin')
       RETURNING *`,
      params
    );
    if (!rows[0]) return res.status(404).json({ error: 'Item not found or not yours' });
    return res.json({ item: rows[0] });
  })
);

/** DELETE /api/shop/items/:id - soft delete (is_active = false) */
router.delete(
  '/items/:id',
  wrap(async (req, res) => {
    const { rowCount } = await query(
      `UPDATE shop_items SET is_active = FALSE, updated_at = now()
       WHERE id = $1 AND (seller_id = $2 OR $3 = 'admin')`,
      [Number(req.params.id) || 0, req.user.id, req.user.role]
    );
    if (!rowCount) return res.status(404).json({ error: 'Item not found or not yours' });
    return res.json({ ok: true });
  })
);

/**
 * POST /api/shop/orders  Body: { item_id, quantity }
 * NOTE: no payment is taken - orders start 'pending'. See README placeholders.
 */
router.post(
  '/orders',
  wrap(async (req, res) => {
    const itemId = Number((req.body || {}).item_id);
    const quantity = Math.max(Number((req.body || {}).quantity) || 1, 1);
    const { rows: items } = await query(
      'SELECT * FROM shop_items WHERE id = $1 AND is_active = TRUE',
      [itemId || 0]
    );
    const item = items[0];
    if (!item) return res.status(404).json({ error: 'Item not found' });
    if (item.stock < quantity) return res.status(409).json({ error: 'Not enough stock' });

    const { rows } = await query(
      `INSERT INTO orders (buyer_id, item_id, quantity, total)
       VALUES ($1,$2,$3,$4) RETURNING *`,
      [req.user.id, item.id, quantity, Number(item.price) * quantity]
    );
    await query('UPDATE shop_items SET stock = stock - $1 WHERE id = $2', [quantity, item.id]);
    notifyUser(item.seller_id, 'order', 'নতুন অর্ডার', item.title, { order_id: rows[0].id })
      .catch(() => {});
    return res.status(201).json({ order: rows[0] });
  })
);

/** GET /api/shop/orders?as=buyer|seller */
router.get(
  '/orders',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const asSeller = req.query.as === 'seller';
    const { rows } = await query(
      `SELECT o.*, i.title AS item_title, i.image_url AS item_image
       FROM orders o JOIN shop_items i ON i.id = o.item_id
       WHERE ${asSeller ? 'i.seller_id' : 'o.buyer_id'} = $1
       ORDER BY o.created_at DESC LIMIT $2 OFFSET $3`,
      [req.user.id, limit, offset]
    );
    return res.json({ orders: rows });
  })
);

/** PATCH /api/shop/orders/:id  Body: { status } - seller/admin, buyer may cancel */
router.patch(
  '/orders/:id',
  wrap(async (req, res) => {
    const status = String((req.body || {}).status || '');
    if (!['pending', 'confirmed', 'delivered', 'cancelled'].includes(status)) {
      return badRequest(res, 'invalid status');
    }
    const { rows } = await query(
      `UPDATE orders o SET status = $1, updated_at = now()
       FROM shop_items i
       WHERE o.item_id = i.id AND o.id = $2
         AND (i.seller_id = $3 OR $4 = 'admin' OR (o.buyer_id = $3 AND $1 = 'cancelled'))
       RETURNING o.*`,
      [status, Number(req.params.id) || 0, req.user.id, req.user.role]
    );
    if (!rows[0]) return res.status(404).json({ error: 'Order not found or not allowed' });
    return res.json({ order: rows[0] });
  })
);

/** POST /api/shop/bookings  Body: { technician_id, service, description?, address?, scheduled_at? } */
router.post(
  '/bookings',
  wrap(async (req, res) => {
    const b = req.body || {};
    const technicianId = Number(b.technician_id);
    const service = String(b.service || '').trim();
    if (!technicianId || technicianId === req.user.id || !service) {
      return badRequest(res, 'technician_id and service are required');
    }
    const { rows: tech } = await query(
      "SELECT id FROM users WHERE id = $1 AND role = 'technician' AND is_active = TRUE",
      [technicianId]
    );
    if (!tech[0]) return res.status(404).json({ error: 'Technician not found' });
    const { rows } = await query(
      `INSERT INTO bookings (customer_id, technician_id, service, description, address, scheduled_at)
       VALUES ($1,$2,$3,$4,$5,$6) RETURNING *`,
      [req.user.id, technicianId, service, b.description || '', b.address || null,
       b.scheduled_at || null]
    );
    notifyUser(technicianId, 'booking', 'নতুন বুকিং', service, { booking_id: rows[0].id })
      .catch(() => {});
    return res.status(201).json({ booking: rows[0] });
  })
);

/** GET /api/shop/bookings?as=customer|technician */
router.get(
  '/bookings',
  wrap(async (req, res) => {
    const { limit, offset } = pagination(req);
    const column = req.query.as === 'technician' ? 'b.technician_id' : 'b.customer_id';
    const { rows } = await query(
      `SELECT b.*, cu.name AS customer_name, tu.name AS technician_name
       FROM bookings b
       JOIN users cu ON cu.id = b.customer_id
       JOIN users tu ON tu.id = b.technician_id
       WHERE ${column} = $1 ORDER BY b.created_at DESC LIMIT $2 OFFSET $3`,
      [req.user.id, limit, offset]
    );
    return res.json({ bookings: rows });
  })
);

/** PATCH /api/shop/bookings/:id  Body: { status, price? } */
router.patch(
  '/bookings/:id',
  wrap(async (req, res) => {
    const b = req.body || {};
    const status = String(b.status || '');
    if (!['pending', 'accepted', 'done', 'cancelled'].includes(status)) {
      return badRequest(res, 'invalid status');
    }
    const { rows } = await query(
      `UPDATE bookings SET status = $1,
              price = COALESCE($2, price), updated_at = now()
       WHERE id = $3 AND (technician_id = $4 OR customer_id = $4 OR $5 = 'admin')
       RETURNING *`,
      [status, b.price != null ? Number(b.price) : null,
       Number(req.params.id) || 0, req.user.id, req.user.role]
    );
    if (!rows[0]) return res.status(404).json({ error: 'Booking not found or not allowed' });
    return res.json({ booking: rows[0] });
  })
);

module.exports = router;
