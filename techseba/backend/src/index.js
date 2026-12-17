'use strict';
const express = require('express');
const cors = require('cors');
const rateLimit = require('express-rate-limit');
const config = require('./config');
const { initSchema } = require('./db');

const app = express();

app.use(
  cors({
    origin:
      config.corsOrigin === '*'
        ? true
        : config.corsOrigin.split(',').map((s) => s.trim()),
  })
);
app.use(express.json({ limit: '1mb' }));

app.get('/health', (req, res) =>
  res.json({ ok: true, service: 'home-appliance-fix-bd-backend', app: config.appName, time: new Date().toISOString() })
);

const authLimiter = rateLimit({ windowMs: 15 * 60 * 1000, max: 100 });
const aiLimiter = rateLimit({ windowMs: 60 * 1000, max: 20 });

app.use('/api/auth', authLimiter, require('./routes/auth'));
app.use('/api/users', require('./routes/users'));
app.use('/api/feed', require('./routes/feed'));
app.use('/api/friends', require('./routes/friends'));
app.use('/api/notifications', require('./routes/notifications'));
app.use('/api/messages', require('./routes/messages'));
app.use('/api/shop', require('./routes/shop'));
app.use('/api/ai', aiLimiter, require('./routes/ai'));
// Mounted at /api: GET /api/config and GET /api/ads are public read-only;
// everything under /api/admin/* requires an admin JWT.
app.use('/api', require('./routes/admin'));

app.use((req, res) => res.status(404).json({ error: 'Not found' }));

// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  console.error('[error]', err.message);
  res.status(err.status || 500).json({ error: err.status ? err.message : 'Server error' });
});

async function start() {
  try {
    await initSchema();
  } catch (err) {
    // Boot anyway so /health answers; DB routes will surface the error.
    console.error('[db] schema init failed:', err.message);
  }
  app.listen(config.port, () => {
    console.log(`${config.appName} backend listening on :${config.port}`);
    if (!config.ai.apiKey || !config.ai.apiUrl) {
      console.log('[ai] AI_API_KEY/AI_API_URL not set - offline knowledge base only');
    }
  });
}

if (require.main === module) start();

module.exports = app;
