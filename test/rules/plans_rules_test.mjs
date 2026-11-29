// Security rules for the "Make it last" plan: users/{uid}/plans/current.
// LOCAL Firestore emulator only:
//
//   firebase emulators:exec --only firestore --project demo-pennywise "node test/rules/plans_rules_test.mjs"
//
// The "demo-" project id keeps the emulator from ever reaching a real
// project. No npm packages: plain REST calls with unsigned emulator tokens.

const HOST = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
const PROJECT = process.env.GCLOUD_PROJECT || 'demo-pennywise';
const DOCS = `projects/${PROJECT}/databases/(default)/documents`;
const BASE = `http://${HOST}/v1/${DOCS}`;
// Every commit carries the edit claim the app makes.
import { autoClaim } from './limit.mjs';
autoClaim({ BASE, DOCS });

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
const token = (uid) =>
  `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    sub: uid, user_id: uid, aud: PROJECT,
    iss: `https://securetoken.google.com/${PROJECT}`,
    iat: 1, exp: 9999999999, auth_time: 1, email: `${uid}@example.com`,
    firebase: { sign_in_provider: 'google.com' },
  })}.`;

function value(v) {
  if (v === null) return { nullValue: null };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(value) } };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'string') return { stringValue: v };
  throw new Error(`unsupported ${v}`);
}
const fields = (o) => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, value(v)]));
const headers = (uid) => ({
  'Content-Type': 'application/json',
  ...(uid ? { Authorization: `Bearer ${token(uid)}` } : {}),
});

async function write(uid, path, data, { stamp = ['updatedAt'] } = {}) {
  const res = await fetch(`${BASE}:commit`, {
    method: 'POST',
    headers: headers(uid),
    body: JSON.stringify({
      writes: [{
        update: { name: `${DOCS}/${path}`, fields: fields(data) },
        updateTransforms: stamp.map((f) => ({ fieldPath: f, setToServerValue: 'REQUEST_TIME' })),
      }],
    }),
  });
  await res.text();
  return res.ok;
}

async function read(uid, path) {
  const res = await fetch(`${BASE}/${path}`, { headers: headers(uid) });
  await res.text();
  return res.ok;
}

async function remove(uid, path) {
  const res = await fetch(`${BASE}/${path}`, { method: 'DELETE', headers: headers(uid) });
  await res.text();
  return res.ok;
}

let failures = 0;
function expect(name, actual, wanted) {
  const ok = actual === wanted;
  if (!ok) failures++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}`);
}

const P = 'users/pia/plans/current';
const good = { incomeIds: ['mpesa_SKA1', 'abc123'], endDay: '2026-12-31' };

expect('owner saves a plan', await write('pia', P, good), true);
expect('owner changes it', await write('pia', P, { ...good, endDay: '2027-01-15' }), true);
expect('owner reads it', await read('pia', P), true);
expect('someone else can\'t read it', await read('max', P), false);
expect('someone else can\'t write it', await write('max', P, good), false);
expect('signed out can\'t write it', await write(null, P, good), false);
expect('only "current"', await write('pia', 'users/pia/plans/other', good), false);
expect('needs an income', await write('pia', P, { ...good, incomeIds: [] }), false);
expect('at most 30 incomes', await write('pia', P, { ...good, incomeIds: Array.from({ length: 31 }, (_, i) => `t${i}`) }), false);
expect('30 incomes is fine', await write('pia', P, { ...good, incomeIds: Array.from({ length: 30 }, (_, i) => `t${i}`) }), true);
expect('end day must be YYYY-MM-DD', await write('pia', P, { ...good, endDay: '31/12/2026' }), false);
expect('no month 13', await write('pia', P, { ...good, endDay: '2026-13-01' }), false);
expect('no amounts or other fields', await write('pia', P, { ...good, amount: 5000 }), false);
expect('incomeIds must be a list', await write('pia', P, { ...good, incomeIds: 'abc' }), false);
expect('updatedAt must be the server time', await write('pia', P, { ...good, updatedAt: 'now' }, { stamp: [] }), false);
expect('someone else can\'t delete it', await remove('max', P), false);
expect('owner stops (deletes) it', await remove('pia', P), true);

console.log(failures === 0 ? '\nAll plan rules tests passed.' : `\n${failures} FAILED`);
process.exit(failures === 0 ? 0 : 1);
