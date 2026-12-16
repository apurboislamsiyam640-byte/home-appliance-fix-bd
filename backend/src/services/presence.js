'use strict';
const { query } = require('../db');

/**
 * Presence + history. Every online/offline transition updates
 * users.is_online/last_seen_at AND presence_sessions (online_at/offline_at),
 * so admin can see when a user/technician came online and went offline.
 *
 * markOnline is idempotent: if a session is already open (e.g. login while
 * already online, or app killed without logout) it only refreshes
 * last_seen_at instead of opening a duplicate session.
 * markOffline closes every open session for the user.
 */
async function markOnline(userId, source) {
  await query('UPDATE users SET is_online = TRUE, last_seen_at = now() WHERE id = $1', [userId]);
  await query(
    `INSERT INTO presence_sessions (user_id, source) VALUES ($1, $2)
     ON CONFLICT (user_id) WHERE offline_at IS NULL DO NOTHING`,
    [userId, source || 'presence']
  );
}

async function markOffline(userId) {
  await query('UPDATE users SET is_online = FALSE, last_seen_at = now() WHERE id = $1', [userId]);
  await query(
    'UPDATE presence_sessions SET offline_at = now() WHERE user_id = $1 AND offline_at IS NULL',
    [userId]
  );
}

async function setPresence(userId, isOnline, source) {
  if (isOnline) return markOnline(userId, source);
  return markOffline(userId);
}

module.exports = { markOnline, markOffline, setPresence };
