'use strict';

/**
 * Offline knowledge base for POST /api/ai/help when no AI provider is
 * configured (AI_API_KEY / AI_API_URL empty) or the provider call fails.
 *
 * Error-code meanings VARY by brand/model - every answer says so and asks
 * for brand + model. This is first-aid guidance, not a repair manual.
 */

const SAFETY_WARNING =
  '⚠️ নিরাপত্তা: কাজ শুরুর আগে মেইন সুইচ/প্লাগ বন্ধ করে বিদ্যুৎ বিচ্ছিন্ন করুন। ' +
  'সিল করা অংশ (কম্প্রেসর, গ্যাস লাইন, মাইক্রোওয়েভের ভেতরের অংশ, IPS-এর ব্যাটারি/ইনভার্টার বোর্ড) ' +
  'নিজে খুলবেন না - এগুলোতে প্রাণঘাতী ভোল্টেজ/চাপ থাকতে পারে। সন্দেহ হলে Home Appliance Fix BD টেকনিশিয়ান ডাকুন।';

const APPLIANCES = [
  { key: 'ac', label: 'AC (এসি)', words: ['ac', 'air condition', 'এসি', 'এয়ার কন্ডিশন'] },
  { key: 'fridge', label: 'Fridge (ফ্রিজ)', words: ['fridge', 'refrigerator', 'ফ্রিজ', 'রেফ্রিজারেটর'] },
  { key: 'washing', label: 'Washing Machine (ওয়াশিং মেশিন)', words: ['washing', 'washer', 'ওয়াশিং'] },
  { key: 'microwave', label: 'Microwave Oven (মাইক্রোওয়েভ)', words: ['microwave', 'oven', 'মাইক্রোওয়েভ', 'ওভেন'] },
  { key: 'ips', label: 'IPS / Inverter (আইপিএস)', words: ['ips', 'inverter', 'আইপিএস', 'ইনভার্টার'] },
];

// Common code families. Brand-specific - always confirm with the manual.
const ERROR_CODES = {
  ac: {
    E1: 'সাধারণত ইনডোর/আউটডোর কমিউনিকেশন বা সেন্সর ত্রুটি। পাওয়ার বন্ধ করে ৫ মিনিট পর চালু করে দেখুন; বারবার এলে PCB/কেবল চেক দরকার।',
    E2: 'সাধারণত তাপমাত্রা সেন্সর (thermistor) ত্রুটি। ফিল্টার পরিষ্কার করে দেখুন; না গেলে সেন্সর বদলাতে হতে পারে।',
    E3: 'সাধারণত ফ্যান মোটর ত্রুটি। ফ্যান ঘুরছে কিনা দেখুন, বাধা থাকলে সরান (পাওয়ার বন্ধ রেখে)।',
    E4: 'সাধারণত কম্প্রেসর/রেফ্রিজারেন্ট চাপের সমস্যা। নিজে গ্যাসের কাজ করবেন না - টেকনিশিয়ান ডাকুন।',
    E5: 'সাধারণত ওভারলোড/কারেন্ট বেশি। ভোল্টেজ স্থিতিশীল কিনা দেখুন, স্ট্যাবিলাইজার ব্যবহার করুন।',
    E6: 'সাধারণত কমিউনিকেশন ত্রুটি (ইনডোর-আউটডোর)। কানেকশন কেবল ঢিলা কিনা টেকনিশিয়ান দিয়ে চেক করান।',
    F1: 'সাধারণত রুম তাপমাত্রা সেন্সর ত্রুটি।',
    F2: 'সাধারণত কয়েল তাপমাত্রা সেন্সর ত্রুটি। ফিল্টার/কয়েল ময়লা থাকলে পরিষ্কার করুন।',
  },
  fridge: {
    ER: 'সাধারণত সেন্সর/ডিসপ্লে ত্রুটি। পাওয়ার বন্ধ করে আবার চালু করে দেখুন।',
    FF: 'সাধারণত ফ্রিজার ফ্যান ত্রুটি। বরফ জমে ফ্যান আটকে থাকতে পারে - ৮-১২ ঘণ্টা বন্ধ রেখে গলিয়ে দেখুন।',
    E1: 'সাধারণত তাপমাত্রা সেন্সর ত্রুটি।',
    E2: 'সাধারণত ডিফ্রস্ট সিস্টেম ত্রুটি। দরজা ঠিকমতো বন্ধ হচ্ছে কিনা দেখুন।',
    E3: 'সাধারণত কম্প্রেসর/কুলিং ত্রুটি - টেকনিশিয়ান ডাকুন, সিল করা অংশ খুলবেন না।',
  },
  washing: {
    OE: 'পানি বের হচ্ছে না (drain error)। ড্রেন পাইপ বাঁকা/বন্ধ কিনা ও ফিল্টার পরিষ্কার কিনা দেখুন।',
    UE: 'কাপড় অসমানভাবে জমেছে (unbalanced)। কাপড় ছড়িয়ে দিয়ে আবার চালান।',
    LE: 'মোটর লক/ওভারলোড। অতিরিক্ত কাপড় কমান; বারবার এলে মোটর চেক দরকার।',
    DE: 'দরজা ঠিকমতো বন্ধ হয়নি বা ডোর লক ত্রুটি। দরজা চেপে বন্ধ করে দেখুন।',
    PE: 'ওয়াটার লেভেল সেন্সর ত্রুটি। পানির চাপ/ইনলেট ফিল্টার দেখুন।',
    FE: 'অতিরিক্ত পানি ভরেছে। ইনলেট ভালভ বন্ধ করে টেকনিশিয়ান ডাকুন।',
    E1: 'সাধারণত পানি ঢুকছে না। কল খোলা আছে কিনা ও ইনলেট ফিল্টার দেখুন।',
    E2: 'সাধারণত পানি বের হচ্ছে না। ড্রেন পাইপ/ফিল্টার দেখুন।',
  },
  microwave: {
    E1: 'সাধারণত সেন্সর/কন্ট্রোল ত্রুটি। প্লাগ খুলে ৫ মিনিট পর আবার লাগিয়ে দেখুন।',
    E5: 'সাধারণত ইনভার্টার/পাওয়ার ত্রুটি। ভেতরের অংশ নিজে খুলবেন না - ক্যাপাসিটরে প্রাণঘাতী চার্জ থাকে।',
    H97: 'ম্যাগনেট্রন/ইনভার্টার ত্রুটি (কিছু ব্র্যান্ডে)। টেকনিশিয়ান ছাড়া খুলবেন না।',
    H98: 'ইনভার্টার ত্রুটি (কিছু ব্র্যান্ডে)। টেকনিশিয়ান ছাড়া খুলবেন না।',
  },
  ips: {
    OVERLOAD: 'লোড বেশি। কিছু লোড (ফ্যান/লাইট) বন্ধ করে IPS আবার চালু করুন; মোট ওয়াট IPS-এর ক্ষমতার মধ্যে রাখুন।',
    'LOW BATTERY': 'ব্যাটারি চার্জ কম। মেইন লাইনে চার্জ হতে দিন; বারবার হলে ব্যাটারির পানি/বয়স চেক করান।',
    E1: 'সাধারণত ব্যাটারি/চার্জিং ত্রুটি। ব্যাটারি টার্মিনাল ঢিলা/মরিচা আছে কিনা দেখুন (সাবধানে)।',
    E2: 'সাধারণত ওভারলোড/শর্ট সার্কিট। সব লোড বন্ধ করে একে একে চালু করে ত্রুটিপূর্ণ লাইন খুঁজুন।',
  },
};

const GENERAL_TIPS = {
  ac: 'প্রথমে দেখুন: ফিল্টার পরিষ্কার কিনা, রিমোটের মোড Cool কিনা, তাপমাত্রা ২৪-২৬°C, আউটডোর ইউনিটে বাধা আছে কিনা, ভোল্টেজ ঠিক আছে কিনা।',
  fridge: 'প্রথমে দেখুন: দরজার গ্যাসকেট ঠিকমতো লাগছে কিনা, পেছনে বাতাস চলাচলের জায়গা আছে কিনা, অতিরিক্ত বরফ জমেছে কিনা, থার্মোস্ট্যাট সেটিং।',
  washing: 'প্রথমে দেখুন: পানির কল খোলা কিনা, ড্রেন পাইপ বাঁকা কিনা, কাপড়ের পরিমাণ বেশি কিনা, দরজা ঠিকমতো বন্ধ কিনা।',
  microwave: 'প্রথমে দেখুন: দরজা ঠিকমতো বন্ধ কিনা, ভেতরে ধাতব পাত্র আছে কিনা (থাকলে সরান), পাওয়ার সকেট ঠিক আছে কিনা। ভেতরের অংশ কখনোই নিজে খুলবেন না।',
  ips: 'প্রথমে দেখুন: মোট লোড IPS-এর ক্ষমতার মধ্যে কিনা, ব্যাটারি টার্মিনাল পরিষ্কার ও শক্ত কিনা, ব্যাটারির পানির লেভেল (লেড-অ্যাসিড হলে)।',
};

function detectAppliance(text) {
  const lower = text.toLowerCase();
  for (const a of APPLIANCES) {
    const hit = a.words.some((w) => {
      // Latin words need boundaries so "machine" doesn't match "ac";
      // Bangla words match as substrings.
      if (/^[\x00-\x7F]+$/.test(w)) {
        return new RegExp(`\\b${w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`).test(lower);
      }
      return lower.includes(w);
    });
    if (hit) return a;
  }
  return null;
}

function detectErrorCode(text) {
  const upper = text.toUpperCase();
  if (/OVERLOAD|ওভারলোড/.test(upper)) return 'OVERLOAD';
  if (/LOW\s*BATTERY|লো ব্যাটারি/.test(upper)) return 'LOW BATTERY';
  const m = upper.match(/\b([A-Z]{1,2}\d{1,2}|ER|FF|OE|UE|LE|DE|PE|FE)\b/);
  return m ? m[1] : null;
}

/**
 * @param {string} question
 * @returns {{answer: string, appliance: string|null, error_code: string|null}}
 */
function offlineAnswer(question) {
  const text = String(question || '');
  const appliance = detectAppliance(text);
  const code = detectErrorCode(text);
  const parts = [];

  if (appliance && code && ERROR_CODES[appliance.key][code]) {
    parts.push(
      `${appliance.label}-এ "${code}" এরর কোড: ${ERROR_CODES[appliance.key][code]}`
    );
    parts.push(
      'মনে রাখবেন: এরর কোডের অর্থ ব্র্যান্ড/মডেল অনুযায়ী বদলায়। সঠিক উত্তরের জন্য ব্র্যান্ড ও মডেল নম্বর জানান।'
    );
  } else if (appliance) {
    parts.push(`${appliance.label} সমস্যা: ${GENERAL_TIPS[appliance.key]}`);
    if (code) {
      parts.push(
        `"${code}" কোডটি আমার অফলাইন তালিকায় নেই - ব্র্যান্ড ও মডেল জানালে টেকনিশিয়ান সঠিক অর্থ বলতে পারবেন।`
      );
    } else {
      parts.push('ডিসপ্লেতে কোনো এরর কোড দেখালে সেটি, আর ব্র্যান্ড/মডেল জানান।');
    }
  } else {
    parts.push(
      'আমি AC, ফ্রিজ, ওয়াশিং মেশিন, মাইক্রোওয়েভ ও IPS-এর সাধারণ সমস্যা ও এরর কোডে সাহায্য করতে পারি। ' +
        'কোন যন্ত্র, ব্র্যান্ড/মডেল, আর ডিসপ্লেতে এরর কোড থাকলে সেটি লিখুন।'
    );
  }

  parts.push(SAFETY_WARNING);
  return {
    answer: parts.join('\n\n'),
    appliance: appliance ? appliance.key : null,
    error_code: code,
  };
}

module.exports = { offlineAnswer, SAFETY_WARNING };
