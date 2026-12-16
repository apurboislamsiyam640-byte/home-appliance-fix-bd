'use strict';
const express = require('express');
const config = require('../config');
const { query } = require('../db');
const { requireAuth } = require('../middleware/auth');
const { wrap, badRequest } = require('../utils');
const { offlineAnswer, SAFETY_WARNING } = require('../ai/knowledgeBase');

const router = express.Router();
router.use(requireAuth);

/**
 * Call an OpenAI-compatible chat-completions endpoint.
 * Only used when BOTH AI_API_KEY and AI_API_URL are configured.
 * Returns the answer text, or null on any failure (caller falls back offline).
 */
async function providerAnswer(question) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 15000);
  try {
    const res = await fetch(config.ai.apiUrl, {
      method: 'POST',
      signal: controller.signal,
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${config.ai.apiKey}`,
      },
      body: JSON.stringify({
        model: config.ai.model || undefined,
        messages: [
          {
            role: 'system',
            content:
              'You are the Home Appliance Fix BD AI helper for home-appliance repair in Bangladesh. ' +
              'Answer in simple Bangla (mix English terms where natural). ' +
              'Error-code meanings vary by brand/model - ask for brand and model. ' +
              'Always include a safety warning: disconnect power first, never open ' +
              'sealed/refrigerant/mains parts, call a technician when unsure.',
          },
          { role: 'user', content: question },
        ],
      }),
    });
    if (!res.ok) {
      console.error(`[ai] provider HTTP ${res.status}`);
      return null;
    }
    const data = await res.json();
    const text =
      data && data.choices && data.choices[0] && data.choices[0].message
        ? data.choices[0].message.content
        : null;
    return text ? String(text).trim() : null;
  } catch (err) {
    console.error('[ai] provider call failed:', err.message);
    return null;
  } finally {
    clearTimeout(timer);
  }
}

/**
 * POST /api/ai/help  Body: { question }
 * With AI_API_KEY + AI_API_URL set: provider answer (safety warning appended).
 * Without them (or provider failure): offline knowledge-base answer.
 */
router.post(
  '/help',
  wrap(async (req, res) => {
    const question = String((req.body || {}).question || '').trim();
    if (!question) return badRequest(res, 'question is required');
    if (question.length > 2000) return badRequest(res, 'question is too long');

    let answer;
    let source;
    let meta = {};

    if (config.ai.apiKey && config.ai.apiUrl) {
      const fromProvider = await providerAnswer(question);
      if (fromProvider) {
        answer = `${fromProvider}\n\n${SAFETY_WARNING}`;
        source = 'provider';
      }
    }
    if (!answer) {
      const offline = offlineAnswer(question);
      answer = offline.answer;
      meta = { appliance: offline.appliance, error_code: offline.error_code };
      source =
        config.ai.apiKey && config.ai.apiUrl ? 'offline-kb-fallback' : 'offline-kb';
    }

    // Best-effort log; never fail the answer because logging failed.
    query('INSERT INTO ai_logs (user_id, question, answer, source) VALUES ($1,$2,$3,$4)', [
      req.user.id,
      question,
      answer,
      source,
    ]).catch(() => {});

    return res.json({ answer, source, ...meta });
  })
);

module.exports = router;
