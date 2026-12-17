'use strict';
const app = require('../src/index');
const { initSchema } = require('../src/db');
let ready;
module.exports = async (req, res) => {
  ready ??= initSchema().catch((e) => { console.error('[db] init', e.message); ready = null; });
  await ready;
  return app(req, res);
};
