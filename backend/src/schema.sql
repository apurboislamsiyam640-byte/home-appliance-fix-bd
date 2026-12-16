-- Home Appliance Fix BD schema. Auto-applied on boot (src/db.js initSchema).
-- Idempotent: safe to run on every start. No seed data, no secrets.

CREATE TABLE IF NOT EXISTS users (
  id            BIGSERIAL PRIMARY KEY,
  role          TEXT NOT NULL DEFAULT 'user' CHECK (role IN ('user','technician','admin')),
  name          TEXT NOT NULL,
  email         TEXT UNIQUE,
  phone         TEXT UNIQUE,
  password_hash TEXT NOT NULL,
  avatar_url    TEXT,
  bio           TEXT,
  district      TEXT,
  area          TEXT,
  is_online     BOOLEAN NOT NULL DEFAULT FALSE,
  is_active     BOOLEAN NOT NULL DEFAULT TRUE,
  last_seen_at  TIMESTAMPTZ,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (email IS NOT NULL OR phone IS NOT NULL)
);

CREATE TABLE IF NOT EXISTS technician_profiles (
  user_id          BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  trade            TEXT,               -- e.g. 'AC', 'Fridge', 'Electrician'
  skills           TEXT[] NOT NULL DEFAULT '{}',
  service_areas    TEXT[] NOT NULL DEFAULT '{}',
  experience_years INT NOT NULL DEFAULT 0,
  hourly_rate      NUMERIC(12,2),
  rating           NUMERIC(3,2) NOT NULL DEFAULT 0,
  jobs_done        INT NOT NULL DEFAULT 0,
  is_verified      BOOLEAN NOT NULL DEFAULT FALSE,
  is_available     BOOLEAN NOT NULL DEFAULT TRUE
);

-- Feed ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS posts (
  id         BIGSERIAL PRIMARY KEY,
  author_id  BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  body       TEXT NOT NULL DEFAULT '',
  image_url  TEXT,
  category   TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_posts_created ON posts(created_at DESC);

CREATE TABLE IF NOT EXISTS post_reactions (
  post_id    BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  user_id    BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  reaction   TEXT NOT NULL CHECK (reaction IN ('like','love','haha','wow','sad')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, user_id)
);

CREATE TABLE IF NOT EXISTS comments (
  id         BIGSERIAL PRIMARY KEY,
  post_id    BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  author_id  BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  body       TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_comments_post ON comments(post_id, created_at);

CREATE TABLE IF NOT EXISTS post_shares (
  post_id    BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  user_id    BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, user_id)
);

-- Friends ------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS friend_requests (
  id           BIGSERIAL PRIMARY KEY,
  requester_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  addressee_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status       TEXT NOT NULL DEFAULT 'pending'
               CHECK (status IN ('pending','accepted','declined')),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (requester_id <> addressee_id),
  UNIQUE (requester_id, addressee_id)
);

CREATE TABLE IF NOT EXISTS friendships (
  user_low   BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  user_high  BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_low, user_high),
  CHECK (user_low < user_high)
);

-- Notifications ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS notifications (
  id         BIGSERIAL PRIMARY KEY,
  user_id    BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  type       TEXT NOT NULL,            -- new_user | friend_request | message | order | booking | system
  title      TEXT NOT NULL,
  body       TEXT NOT NULL DEFAULT '',
  data       JSONB NOT NULL DEFAULT '{}'::jsonb,
  is_read    BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_notifications_user ON notifications(user_id, created_at DESC);

-- DM / groups --------------------------------------------------------------
CREATE TABLE IF NOT EXISTS conversations (
  id         BIGSERIAL PRIMARY KEY,
  type       TEXT NOT NULL CHECK (type IN ('dm','group')),
  title      TEXT,
  created_by BIGINT REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS conversation_members (
  conversation_id BIGINT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  user_id         BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  last_read_at    TIMESTAMPTZ,
  joined_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (conversation_id, user_id)
);

CREATE TABLE IF NOT EXISTS messages (
  id              BIGSERIAL PRIMARY KEY,
  conversation_id BIGINT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  sender_id       BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  body            TEXT NOT NULL DEFAULT '',
  attachment_url  TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_messages_conv ON messages(conversation_id, created_at);

-- Shop / orders / bookings ---------------------------------------------------
CREATE TABLE IF NOT EXISTS shop_items (
  id          BIGSERIAL PRIMARY KEY,
  seller_id   BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title       TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  category    TEXT,
  price       NUMERIC(12,2) NOT NULL CHECK (price >= 0),
  stock       INT NOT NULL DEFAULT 0 CHECK (stock >= 0),
  image_url   TEXT,
  is_active   BOOLEAN NOT NULL DEFAULT TRUE,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS orders (
  id         BIGSERIAL PRIMARY KEY,
  buyer_id   BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  item_id    BIGINT NOT NULL REFERENCES shop_items(id) ON DELETE RESTRICT,
  quantity   INT NOT NULL DEFAULT 1 CHECK (quantity > 0),
  total      NUMERIC(12,2) NOT NULL,
  status     TEXT NOT NULL DEFAULT 'pending'
             CHECK (status IN ('pending','confirmed','delivered','cancelled')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS bookings (
  id            BIGSERIAL PRIMARY KEY,
  customer_id   BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  technician_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  service       TEXT NOT NULL,
  description   TEXT NOT NULL DEFAULT '',
  address       TEXT,
  scheduled_at  TIMESTAMPTZ,
  price         NUMERIC(12,2),
  status        TEXT NOT NULL DEFAULT 'pending'
                CHECK (status IN ('pending','accepted','done','cancelled')),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (customer_id <> technician_id)
);

-- Presence history -----------------------------------------------------------
-- One row per online session: opened on register/login/presence-online,
-- closed (offline_at set) on logout/presence-offline. offline_at IS NULL
-- means "session still open" (app may have been killed without logout -
-- check users.last_seen_at for staleness). Written by src/services/presence.js,
-- read by GET /api/admin/presence and /api/admin/users/:id/presence.
CREATE TABLE IF NOT EXISTS presence_sessions (
  id         BIGSERIAL PRIMARY KEY,
  user_id    BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  online_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  offline_at TIMESTAMPTZ,
  source     TEXT,                     -- register | login | presence
  CHECK (offline_at IS NULL OR offline_at >= online_at)
);
CREATE INDEX IF NOT EXISTS idx_presence_user
  ON presence_sessions(user_id, online_at DESC);
-- At most one open session per user.
CREATE UNIQUE INDEX IF NOT EXISTS idx_presence_one_open
  ON presence_sessions(user_id) WHERE offline_at IS NULL;

-- Admin: ads settings (single row, id = 1) -----------------------------------
CREATE TABLE IF NOT EXISTS ads_settings (
  id          INT PRIMARY KEY CHECK (id = 1),
  enabled     BOOLEAN NOT NULL DEFAULT FALSE,
  placements  JSONB NOT NULL DEFAULT '{}'::jsonb,
  direct_link JSONB NOT NULL DEFAULT '{"enabled":false,"url":"","label":""}'::jsonb,
  updated_by  BIGINT REFERENCES users(id) ON DELETE SET NULL,
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
INSERT INTO ads_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

-- Admin: app settings (single row, id = 1) -----------------------------------
-- Everything the app needs at startup without an APK update, served publicly
-- by GET /api/config and edited via GET/PUT /api/admin/settings.
--   theme         { mode: light|dark|system, primary_color, secondary_color,
--                   background_color, ... } (free-form keys, app interprets)
--   icon_url      app/logo icon image URL (plain URL, no upload endpoint)
--   texts         { app_name, welcome_title, welcome_subtitle, ... }
--                   free-form keys; use e.g. app_name_bn / app_name_en for i18n
--   banner        { enabled, title, body, image_url } single promo banner
--   notice        { enabled, title, body } announcement bar/dialog
--   ad_placements per-section ads: { dashboard|feed|messenger|shop|profile:
--                   { enabled, interval, ... } } - kept in sync with
--                   ads_settings.placements by the admin routes
--   settings      free-form misc admin settings JSON; known keys:
--                   developer_credit, whatsapp_url, telegram_url
CREATE TABLE IF NOT EXISTS app_settings (
  id            INT PRIMARY KEY CHECK (id = 1),
  theme         JSONB NOT NULL DEFAULT '{}'::jsonb,
  icon_url      TEXT,
  texts         JSONB NOT NULL DEFAULT '{"app_name":"Home Appliance Fix BD"}'::jsonb,
  banner        JSONB NOT NULL DEFAULT '{"enabled":false,"title":"","body":"","image_url":""}'::jsonb,
  notice        JSONB NOT NULL DEFAULT '{"enabled":false,"title":"","body":""}'::jsonb,
  ad_placements JSONB NOT NULL DEFAULT '{
    "dashboard": {"enabled": false, "interval": 0},
    "feed":      {"enabled": false, "interval": 5},
    "messenger": {"enabled": false, "interval": 0},
    "shop":      {"enabled": false, "interval": 5},
    "profile":   {"enabled": false, "interval": 0}
  }'::jsonb,
  settings      JSONB NOT NULL DEFAULT '{"developer_credit":"Cumilla Elite Cooling Refrigeration 🚀✅💥","whatsapp_url":"","telegram_url":""}'::jsonb,
  updated_by    BIGINT REFERENCES users(id) ON DELETE SET NULL,
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- Backfill columns if an earlier partial app_settings ever existed.
ALTER TABLE app_settings ADD COLUMN IF NOT EXISTS theme JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE app_settings ADD COLUMN IF NOT EXISTS icon_url TEXT;
ALTER TABLE app_settings ADD COLUMN IF NOT EXISTS texts JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE app_settings ADD COLUMN IF NOT EXISTS banner JSONB NOT NULL DEFAULT '{"enabled":false,"title":"","body":"","image_url":""}'::jsonb;
ALTER TABLE app_settings ADD COLUMN IF NOT EXISTS notice JSONB NOT NULL DEFAULT '{"enabled":false,"title":"","body":""}'::jsonb;
ALTER TABLE app_settings ADD COLUMN IF NOT EXISTS ad_placements JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE app_settings ADD COLUMN IF NOT EXISTS settings JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE app_settings ADD COLUMN IF NOT EXISTS updated_by BIGINT REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE app_settings ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();
INSERT INTO app_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

-- Admin: banners (image cards per section, served active-only in /api/config)
CREATE TABLE IF NOT EXISTS banners (
  id          BIGSERIAL PRIMARY KEY,
  image_url   TEXT NOT NULL DEFAULT '',
  title       TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '',
  placement   TEXT NOT NULL DEFAULT 'dashboard'
              CHECK (placement IN ('dashboard','feed','messenger','shop','profile')),
  link_url    TEXT,
  sort_order  INT NOT NULL DEFAULT 0,
  is_active   BOOLEAN NOT NULL DEFAULT TRUE,
  created_by  BIGINT REFERENCES users(id) ON DELETE SET NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_banners_placement
  ON banners(placement, is_active, sort_order, created_at DESC);

-- Admin: app icons (logo/icon choices; exactly one may be active) ------------
-- The active icon wins in GET /api/config (icon/icon_url + app_icon), with
-- app_settings.icon_url as fallback when no icon is active. Setting an icon
-- active via the admin routes deactivates the previous one.
CREATE TABLE IF NOT EXISTS app_icons (
  id         BIGSERIAL PRIMARY KEY,
  name       TEXT NOT NULL DEFAULT '',
  image_url  TEXT NOT NULL DEFAULT '',
  is_active  BOOLEAN NOT NULL DEFAULT FALSE,
  sort_order INT NOT NULL DEFAULT 0,
  created_by BIGINT REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_app_icons_one_active
  ON app_icons(is_active) WHERE is_active = TRUE;

-- AI help log (for later review of offline-KB misses) -------------------------
CREATE TABLE IF NOT EXISTS ai_logs (
  id         BIGSERIAL PRIMARY KEY,
  user_id    BIGINT REFERENCES users(id) ON DELETE SET NULL,
  question   TEXT NOT NULL,
  answer     TEXT NOT NULL,
  source     TEXT NOT NULL,            -- provider | offline-kb | offline-kb-fallback
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
