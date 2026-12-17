# Home Appliance Fix BD Backend (skeleton)

Express + PostgreSQL backend for **Home Appliance Fix BD**, following the same proven pattern as
CART3R (Express, `pg`, bcryptjs, JWT, schema auto-setup on boot) but **fully
separate**: own database, own env, own deploy. Nothing here touches CART3R.

Status: **skeleton**. Routes below are implemented against the schema, but this
has not been deployed and has not been tested against a live database or the
app yet. Do not claim features work for users until that happens.

## Run locally

```bash
cp .env.example .env   # fill DATABASE_URL + JWT_SECRET
npm install
npm start              # schema.sql is applied automatically (idempotent)
```

Without `DATABASE_URL` the server still boots and `GET /health` answers, but
DB-backed `/api/*` routes return 503 (auth checks still run first). That is only for smoke-testing.

Check syntax of every file: `npm run check`

## Environment

See `.env.example` (no secrets in it). Required for real use:
`DATABASE_URL`, `JWT_SECRET` (mandatory in production), `PORT`,
`CORS_ORIGIN`. Optional: `AI_API_KEY`, `AI_API_URL`, `AI_MODEL`, `APP_NAME` (default
`Home Appliance Fix BD`; also the default `texts.app_name` in `/api/config`).

## Routes

All `/api/*` routes except auth register/login, `GET /api/config`,
`GET /api/ads` and `/health` require `Authorization: Bearer <JWT>`.
`/api/admin/*` additionally requires an admin JWT.

### Auth — `/api/auth`
| Method | Path | Notes |
|---|---|---|
| POST | `/register` | `{name, email?, phone?, password, role:'user'\|'technician', district?, area?, trade?, skills?, service_areas?, experience_years?, hourly_rate?}` → `{token, user}`. Triggers new-user broadcast. Admin is never created here. |
| POST | `/login` | `{identifier (email or phone), password}` → `{token, user}` |
| GET | `/me` | Own profile incl. technician fields |
| POST | `/logout` | Marks presence offline (JWT itself is stateless) |

### Users / profile — `/api/users`
| GET | `/` | List/search: `?role=technician&search=&district=&online=1` |
| GET | `/me` | Own full profile |
| PATCH | `/me` | Profile + technician fields |
| PATCH | `/me/presence` | `{is_online}` — opens/closes a `presence_sessions` row (see Presence below) |
| GET | `/:id` | Public profile |

### Feed — `/api/feed`
| GET | `/` | Posts with reaction counts, `my_reaction`, comment/share counts (`?category=`) |
| POST | `/` | `{body, image_url?, category?}` |
| GET | `/:id` | Single post |
| DELETE | `/:id` | Own post or admin |
| PUT | `/:id/reactions` | `{reaction: like\|love\|haha\|wow\|sad}` (5 reactions, upsert) |
| DELETE | `/:id/reactions` | Remove my reaction |
| GET / POST | `/:id/comments` | List / add `{body}` |
| POST | `/:id/share` | One share per user; returns `share_count` |

### Friends — `/api/friends`
| GET | `/` | Accepted friends |
| POST | `/requests` | `{addressee_id}` (notifies addressee) |
| GET | `/requests?direction=incoming\|outgoing` | Pending requests |
| PATCH | `/requests/:id` | `{action:'accept'\|'decline'}` |
| DELETE | `/:userId` | Unfriend |

### Notifications — `/api/notifications`
| GET | `/` | Mine + unread count (includes new-user broadcast rows) |
| PATCH | `/:id/read`, `/read-all` | Mark read |

**New-user broadcast (stub):** on register, every other active user gets an
in-app `new_user` notification row (`src/services/notifications.js`). Push
delivery is **not** wired — `sendPush` only logs.

### DM / groups — `/api/messages`
| POST | `/dm` | `{user_id}` get-or-create 1:1 conversation |
| POST | `/groups` | `{title, member_ids[]}` |
| POST | `/groups/:id/members` | `{user_id}` (members only) |
| GET | `/conversations` | Mine, with members, last message, unread count |
| GET / POST | `/conversations/:id/messages` | List (marks read) / send `{body, attachment_url?}` |

No realtime socket yet — clients poll; other members get an in-app
notification row per message.

### Shop / orders / bookings — `/api/shop`
| GET | `/items` | `?category=&search=&seller_id=` |
| POST | `/items` | Technician/admin only |
| PATCH / DELETE | `/items/:id` | Own item or admin; delete = soft (`is_active=false`) |
| POST | `/orders` | `{item_id, quantity}` — stock checked/decremented, **no payment taken**, status `pending` |
| GET | `/orders?as=buyer\|seller` | |
| PATCH | `/orders/:id` | `{status: pending\|confirmed\|delivered\|cancelled}` seller/admin; buyer may cancel |
| POST | `/bookings` | `{technician_id, service, description?, address?, scheduled_at?}` |
| GET | `/bookings?as=customer\|technician` | |
| PATCH | `/bookings/:id` | `{status: pending\|accepted\|done\|cancelled, price?}` |

### App config (public) — `GET /api/config`
No auth. Everything the app needs at startup, editable from admin without an
APK update → `{config: {theme, icon_url, icon, texts, banner, notice,
settings, banners, ads: {enabled, placements, direct_link}, updated_at}}`.

- `developer_credit` (default `Cumilla Elite Cooling Refrigeration 🚀✅💥`),
  `whatsapp_url`, `telegram_url`: contact/credit fields, also inside
  `settings`. Admin-editable via `PUT /api/admin/settings` (top-level fields
  or `settings: {...}`).
- `theme` / `texts` / `settings`: free-form JSON objects from `app_settings`
  (e.g. theme `{mode, primary_color, ...}`, texts `{app_name, welcome_title,
  ...}` — use `*_bn`/`*_en` keys for i18n; the app interprets the keys).
- `icon_url` (also returned as `icon`): the **active app icon's** image URL,
  falling back to the settings `icon_url`, or `null`. `app_icon` is the active
  icon row (or `null`) and `app_icons` lists every icon
  (`{id, name, image_url, is_active, active, sort_order}`).
- `banner` `{enabled,title,body,image_url}` and `notice` `{enabled,title,body}`:
  single promo banner / announcement.
- `banners`: **active** banner cards grouped by placement —
  `{dashboard: [...], feed: [...], messenger: [...], shop: [...], profile: [...]}`
  (each `{id, image_url, title, description, placement, link_url, sort_order,
  is_active, active}`).
- `ads.placements`: per-section ads for the same five sections, always all
  present as `{enabled, interval}` (extra keys preserved).

`GET /api/ads` (public, legacy) returns just `{ads: {enabled, placements,
direct_link, updated_at}}` with the same placements.

### Admin (admin JWT only)
| Method | Path | Notes |
|---|---|---|
| GET | `/api/admin/stats` | Totals + `online_now`, `online_users`, `online_technicians`, `online_admins`, `open_presence_sessions`, bookings done, active banners |
| GET | `/api/admin/users` | `?search=&role=&online=1\|0&is_active=1\|0`. Search: name/email/phone/district/area or exact user ID. Rows carry `id`, `is_online`, `last_seen_at`, technician `trade/rating`, `jobs_done`, `jobs_not_done`. Response also has `counts` (online total/users/technicians/admins + totals) |
| GET | `/api/admin/users/:id` | Detail: profile + technician fields, `is_online`/`last_seen_at`, `jobs {total, done, not_done, pending, accepted, cancelled, profile_jobs_done}`, `counts` (bookings as customer done/not-done, orders as buyer/seller, items, posts, comments, friends), `presence` summary, `recent` bookings/orders with linked customer/technician/buyer/seller IDs + names |
| PATCH | `/api/admin/users/:id` | `{is_active?, role?}` (deactivate instead of delete; no hard user delete) |
| POST | `/api/admin/users/:id/message` | `{body, attachment_url?}` — admin DM to that user (get-or-create 1:1 conversation + in-app notification). Alias: `POST /api/admin/message {user_id, body}` |
| GET | `/api/admin/presence` | All presence sessions, newest first: `?search=&role=&online=1\|0&user_id=` (search name/email/phone/ID). Rows: `user_id`, name/role/phone, `online_at`, `offline_at`, `source`, `is_open`, `duration_seconds`, `last_seen_at`; plus online `counts` |
| GET | `/api/admin/users/:id/presence` | One user's history + summary `{sessions, total_online_seconds, last_online_at, last_offline_at, current_session_since}` |
| GET | `/api/admin/settings` | Full `app_settings` row |
| PUT/PATCH | `/api/admin/settings` | Partial `{theme?, icon_url?, texts?, banner?, notice?, ad_placements?, settings?, developer_credit?, whatsapp_url?, telegram_url?}`. JSON objects shallow-merge, `ad_placements` merges per section (valid sections: dashboard/feed/messenger/shop/profile), `icon_url` replaces (`""`/`null` clears). Placements sync to `ads_settings` |
| GET | `/api/admin/banners` | `?placement=&active=1\|0`, ordered by placement/sort_order |
| POST | `/api/admin/banners` | `{image_url, title, description, placement, link_url?, sort_order?, is_active?}` (`active` accepted as alias; needs image_url or title) |
| PATCH / DELETE | `/api/admin/banners/:id` | Partial update / hard delete |
| GET / POST | `/api/admin/app-icons` | List / create `{name, image_url, is_active?, sort_order?}` — `is_active:true` makes it THE active icon (previous one turns off; one-active enforced in DB). Alias: `/api/admin/icons` |
| PATCH / DELETE | `/api/admin/app-icons/:id` | Partial update (set `is_active:true` to switch) / delete (config then falls back to settings `icon_url`) |
| POST | `/api/admin/notifications/broadcast` | `{title, body?, type?='system', data?, role?, user_ids?}` → in-app row for every active recipient (sender excluded), returns `{recipients}`. Push still a stub |
| GET | `/api/admin/orders` | `?status=&search=&customer_id=&seller_id=` (search customer/seller name/phone, item title, order/customer ID). Rows link `customer_id` (=`buyer_id`) + `seller_id` with names, phones, email, `customer_is_online`, `customer_last_seen_at` |
| PATCH | `/api/admin/orders/:id` | `{status}` — notifies the customer |
| GET | `/api/admin/bookings` | `?status=&search=&customer_id=&technician_id=` (search names/phones/service/IDs). Rows link `customer_id` + `technician_id` with names, phones, online, `last_seen_at` |
| PATCH | `/api/admin/bookings/:id` | `{status, price?}` — notifies customer + technician |
| GET | `/api/admin/feed` | Moderation list `?search=&category=&author_id=` with author + comment/share/reaction counts |
| DELETE | `/api/admin/feed/:id` | Delete post (cascades comments/reactions/shares) |
| GET | `/api/admin/feed/:id/comments` | Comments on a post |
| DELETE | `/api/admin/comments/:id` | Delete comment |
| GET / PUT | `/api/admin/ads` | `{enabled?, placements?, direct_link?{enabled,url,label}}` — placements merge per section and sync to `app_settings.ad_placements` (what `/api/config` serves) |

**Presence history:** `presence_sessions (user_id, online_at, offline_at,
source)` — a session opens on register/login/`PATCH /api/users/me/presence
{is_online:true}` and closes on logout/presence-offline
(`src/services/presence.js`, also maintains `users.is_online`/`last_seen_at`).
At most one open session per user (partial unique index); going online while
already online only refreshes `last_seen_at`. If the app is killed without
logout the session stays open (`offline_at` null) — judge staleness by
`last_seen_at`. There is no heartbeat/auto-expire yet.

First admin: register normally, then promote in SQL once —
`UPDATE users SET role='admin' WHERE email='...';` — then log in again
(the role lives in the JWT).

### AI help — `POST /api/ai/help`
Body `{question}` → `{answer, source, appliance?, error_code?}`.

- If **both** `AI_API_KEY` and `AI_API_URL` are set, it calls that
  OpenAI-compatible chat-completions endpoint (`AI_MODEL` optional) with a
  Bangla appliance-repair system prompt, 15s timeout. `source: "provider"`.
- If either is empty, it answers from the **offline knowledge base**
  (`src/ai/knowledgeBase.js`): AC / fridge / washing machine / microwave /
  IPS general checks + common error codes (AC E1–E6/F1/F2, fridge ER/FF/E1–E3,
  washing OE/UE/LE/DE/PE/FE/E1/E2, microwave E1/E5/H97/H98, IPS
  overload/low-battery/E1/E2), in Bangla. `source: "offline-kb"`.
- If the provider is configured but fails, it falls back to the KB:
  `source: "offline-kb-fallback"`.
- **Every** answer ends with a safety warning (disconnect power, never open
  sealed/refrigerant/mains parts, call a technician) and notes that error-code
  meanings vary by brand/model.
- Questions are logged to `ai_logs` (best-effort) to spot KB gaps later.

## Honest placeholders (NOT implemented)

- **LiveKit audio/video calls** — no token endpoint, no SDK. Needs
  `LIVEKIT_URL/API_KEY/API_SECRET` + a token route + app integration.
- **Payments** — orders/bookings record intent only; no bKash/Nagad/gateway,
  no money moves. Status changes are manual.
- **Push notifications** — in-app rows only; FCM/APNs not wired
  (`sendPush` logs). No device-token table yet.
- **AI provider** — configurable via env, but no provider/key is chosen or
  tested; offline KB is the default and its codes are common families, not
  brand-exact.
- **Realtime messaging** — no WebSocket; polling + notification rows.
- **Image upload** — `image_url`/`avatar_url`/`attachment_url`, banner
  `image_url` and settings `icon_url` are plain URL strings; no
  upload/storage endpoint. Admin must paste a hosted image URL.
- **Password reset / OTP** — not implemented.
- **Deploy** — not deployed anywhere; no `vercel.json`/`render.yaml` yet.

## Layout

```
src/index.js                 app, route mounting, rate limits, error handler
src/config.js                env config
src/db.js                    pg pool + schema auto-setup
src/schema.sql               idempotent schema (applied on boot)
src/middleware/auth.js       JWT sign/verify, requireRole/requireAdmin
src/services/notifications.js  in-app notify + new-user/admin broadcast + push stub
src/services/presence.js       online/offline transitions + presence_sessions history
src/ai/knowledgeBase.js      offline appliance/error-code answers (Bangla)
src/routes/                  auth, users, feed, friends, notifications,
                             messages, shop, admin, ai
```
