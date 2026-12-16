'use strict';
const { query } = require('../db');
const config = require('../config');

/**
 * Notification service.
 *
 * In-app rows are real. Push delivery is a STUB: no FCM/APNs is wired up yet,
 * so `sendPush` only logs. See README "Honest placeholders".
 */
async function notifyUser(userId, type, title, body, data) {
  await query(
    'INSERT INTO notifications (user_id, type, title, body, data) VALUES ($1,$2,$3,$4,$5)',
    [userId, type, title, body || '', JSON.stringify(data || {})]
  );
  sendPush(userId, title, body);
}

function sendPush(userId, title, body) {
  // TODO(push): integrate FCM once FCM_SERVER_KEY / service account exists.
  console.log(`[push-stub] to user ${userId}: ${title} - ${body || ''}`);
}

/**
 * New-user broadcast stub: every other active user gets an in-app
 * "new member joined" notification. Called from auth register; failures are
 * swallowed by the caller so registration never fails because of this.
 * At scale this should move to a queue / fan-out job - fine for a skeleton.
 */
async function broadcastNewUser(newUser) {
  const roleLabel = newUser.role === 'technician' ? 'নতুন টেকনিশিয়ান' : 'নতুন সদস্য';
  const { rowCount } = await query(
    `INSERT INTO notifications (user_id, type, title, body, data)
     SELECT id, 'new_user', $1, $2, $3::jsonb
     FROM users WHERE id <> $4 AND is_active = TRUE`,
    [
      `${roleLabel} যোগ দিয়েছেন`,
      `${newUser.name} ${config.appName}-তে যোগ দিয়েছেন`,
      JSON.stringify({ new_user_id: newUser.id, role: newUser.role }),
      newUser.id,
    ]
  );
  console.log(`[notify] new-user broadcast to ${rowCount} users (push is a stub)`);
  return rowCount;
}

/**
 * Admin broadcast: one in-app notification row per recipient.
 * Recipients are active users, optionally narrowed by role ('user' |
 * 'technician' | 'admin') and/or an explicit userIds list; excludeUserId
 * (the sending admin) never receives their own broadcast.
 * Push delivery is still the sendPush stub - rows only, see README.
 * Returns the recipient count.
 */
async function broadcastNotification({ title, body, type, data, role, userIds, excludeUserId }) {
  const params = [type || 'system', title, body || '', JSON.stringify(data || {})];
  const where = ['is_active = TRUE'];
  if (role) {
    params.push(role);
    where.push(`role = $${params.length}`);
  }
  if (Array.isArray(userIds) && userIds.length) {
    params.push(userIds);
    where.push(`id = ANY($${params.length}::bigint[])`);
  }
  if (excludeUserId) {
    params.push(excludeUserId);
    where.push(`id <> $${params.length}`);
  }
  const { rowCount } = await query(
    `INSERT INTO notifications (user_id, type, title, body, data)
     SELECT id, $1, $2, $3, $4::jsonb FROM users WHERE ${where.join(' AND ')}`,
    params
  );
  console.log(`[notify] admin broadcast to ${rowCount} users (push is a stub)`);
  return rowCount;
}

module.exports = { notifyUser, broadcastNewUser, broadcastNotification, sendPush };
