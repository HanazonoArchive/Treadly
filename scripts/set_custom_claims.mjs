#!/usr/bin/env node
/**
 * Assigns Firebase Auth Custom Claims (`role: "admin" | "staff" | "customer"`)
 * for Treadly accounts so both the Flutter app and Firestore Security Rules
 * verify roles from signed JWT tokens rather than email addresses.
 *
 * Prerequisites:
 *   npm install --no-save firebase-admin
 *   export GOOGLE_APPLICATION_CREDENTIALS=/path/to/service-account.json
 *
 * Usage:
 *   node scripts/set_custom_claims.mjs admin admin@treadly.com
 *   node scripts/set_custom_claims.mjs staff tech@treadly.com
 *   node scripts/set_custom_claims.mjs customer user@example.com
 */

import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

const VALID_ROLES = new Set(['admin', 'staff', 'customer']);

const [, , rawRole, rawEmail] = process.argv;
const role = rawRole?.trim().toLowerCase();
const email = rawEmail?.trim().toLowerCase();

if (!role || !email || !VALID_ROLES.has(role)) {
  console.error(
    'Usage: node scripts/set_custom_claims.mjs <admin|staff|customer> <email>',
  );
  process.exit(1);
}

initializeApp({
  credential: applicationDefault(),
  projectId: 'treadly-9dd72',
});

const auth = getAuth();
const db = getFirestore();

const user = await auth.getUserByEmail(email);
const claims =
  role === 'customer'
    ? { role: 'customer', admin: false, staff: false }
    : { role, admin: role === 'admin', staff: role === 'staff' };

await auth.setCustomUserClaims(user.uid, claims);

await db.collection('users').doc(user.uid).set(
  {
    user_id: user.uid,
    auth_uid: user.uid,
    email,
    role,
    status: 'active',
  },
  { merge: true },
);

console.log(
  `Set custom claims for ${email} (uid=${user.uid}): ${JSON.stringify(claims)}`,
);
console.log(
  'The user must sign out and sign back in (or refresh their ID token) for the new claims to take effect.',
);
