# Treadly

Treadly is a Flutter tire-catalog, ordering, and workshop-management app. Customers browse tires, filter by size or vehicle, place orders with simulated checkout, and chat with shop staff; staff handle orders, stock, and analytics in **Treadly Desk**; and an administrator moderates user reports in the **Admin Portal**.

**Who this is for:** This is a **class project only**, built for **CCE106/L (Applications Development and Emerging Technologies)** as a demo for a fictional shop (`Treadly Auto & Tire Center`). It is **not** deployed for a real tire shop.

## Screenshots

| Home Catalog | Search & Filters | Tire Sizing Studio | Product Specs |
| :---: | :---: | :---: | :---: |
| ![Home Catalog](docs/screenshots/01-home.png) | ![Search & Filters](docs/screenshots/02-search.png) | ![Tire Sizing Studio](docs/screenshots/03-sizing-studio.png) | ![Product Specs](docs/screenshots/04-product.png) |

## How Payments Work (Simulated)

All digital checkout flows in Treadly are **simulated** for class demonstration:

- **GCash (Simulated), Maya (Simulated), and Credit / Debit Card (Simulated):** No real payment gateway (such as PayMongo or Stripe), external API, or money transfer is connected. Confirming payment in the checkout bottom sheet records a simulated payment confirmation message in the order chat and updates the order status from `Unpaid` to `Placed` in Cloud Firestore.
- **Pay at Workshop Counter:** Records the customer's choice to pay in person at the fictional shop counter and moves the order to `Placed`.

## Features

**Customers**
- Tire catalog with search by size, brand, model, or compatible vehicle
- Category filters (`Set of 4`, `Performance`, `All-Season`, `SUV & 4x4`) and sorting
- Tire Sizing Studio: pick width, profile, and rim size on custom-drawn diagrams
- Product page with specs, live PHP conversion, and compatible vehicles
- Ordering with a Set of 4 discount (10%) and a ₱150 platform service fee
- Simulated checkout (`GCash`, `Maya`, `Card`) or `Pay at Workshop Counter`
- Order tracking (`Unpaid`, `Placed`, `Confirmed`, `Installed`, `Cancelled`) and per-order/open chat threads
- Profile photo upload (cropped to a 512x512 square on the device, uploaded to Cloudinary)

**Staff (`Treadly Desk`, requires Firebase Auth custom claim `role: "staff"`)**
- Live orders: claim, confirm, decline, chat, and mark orders as installed
- Inventory: update stock levels, prices, and tire specifications
- Analytics: revenue and unit metrics by timeframe or custom date range, with CSV and summary export
- Report abusive or trolling customer threads to the Admin Portal

**Admin (`Admin Portal`, requires Firebase Auth custom claim `role: "admin"`)**
- Review and resolve or dismiss staff-submitted user reports
- Block, unblock, or permanently terminate user accounts (and cancel open orders for terminated accounts)

## Tech Stack

- Flutter / Dart
- GetX for state management and routing
- Firebase Authentication (Email/Password + server-assigned Custom Claims for `staff` and `admin` roles)
- Cloud Firestore for `tires`, `users`, `inquiries`, and `reports`, protected by [`firestore.rules`](firestore.rules)
- SharedPreferences for local session and order caching
- Cloudinary for profile photos (unsigned upload preset)

## Security & Firebase Setup

[`android/app/google-services.json`](android/app/google-services.json) and [`lib/core/firebase_options.dart`](lib/core/firebase_options.dart) are included in the repository. Those client configuration files contain public Firebase project identifiers (which is normal for Firebase client apps); actual data protection is enforced server-side in [`firestore.rules`](firestore.rules):

- **Role enforcement via Custom Claims:** Staff and admin privileges in both [`firestore.rules`](firestore.rules) and [`AuthController`](lib/controllers/auth_controller.dart) are verified from Firebase Auth ID token custom claims (`role: "staff"` or `role: "admin"`), not from client-editable Firestore fields or unverified email checks.
- **Least-privilege collection rules:**
  - `tires`: public read for catalog browsing; write access restricted to active `staff` or `admin` claims.
  - `users`: users can only read/update their own active profile (and cannot change `role`, `status`, or moderation fields); staff can query staff directory names; `admin` manages user moderation (`block`, `unblock`, `terminate`).
  - `inquiries`: customers can only read/create/update their own threads with valid customer status transitions (`unpaid -> submitted`, or cancellation before installation) and immutable pricing; staff can manage unclaimed or self-claimed threads; `admin` can audit and cancel open threads during account termination.
  - `reports`: staff can submit `pending` reports; only `admin` can read, resolve, or dismiss reports.

### Deploying Rules & Assigning Staff/Admin Roles

1. Enable **Email/Password** under **Firebase Console > Authentication > Sign-in method**.
2. Create your staff and admin accounts under **Authentication > Users** (the app blocks `@treadly.com` self-signup in the UI, and Firestore rules deny staff/admin actions without custom claims).
3. Deploy the Firestore security rules:
   ```bash
   firebase deploy --only firestore:rules
   ```
4. Assign custom claims using the Firebase Admin SDK script ([`scripts/set_custom_claims.mjs`](scripts/set_custom_claims.mjs)):
   ```bash
   npm install --no-save firebase-admin
   # Set GOOGLE_APPLICATION_CREDENTIALS to your downloaded Firebase service account JSON (never commit it)
   node scripts/set_custom_claims.mjs admin admin@treadly.com
   node scripts/set_custom_claims.mjs staff tech@treadly.com
   ```
   Users must sign out and sign back in after claims are updated so their ID token refreshes.

## Getting Started

```bash
flutter pub get
flutter run -d chrome
```

The catalog loads from Firestore (`tires`). If Firestore is empty or offline, the app falls back to [`assets/data/tires.json`](assets/data/tires.json) (and only syncs bundled updates back to Firestore when signed in as `staff` or `admin`).

## Tests

```bash
flutter test
```

- `test/pricing_test.dart`: order pricing, Set of 4 discount, and platform fee
- `test/app_logic_test.dart`: order statuses, staff detection, search, and category filters
- `test/catalog_search_test.dart`: catalog dataset integrity, image uniqueness, and search normalization
- `test/image_compressor_test.dart`: 512x512 square avatar compression
- `test/analytics_test.dart`: sales metrics and conversion calculations
- `test/exchange_rate_test.dart`: USD/PHP exchange rate caching and fallback
- `test/profile_persistence_test.dart`: profile name and avatar persistence across restarts
- `test/professor_features_test.dart`: admin/staff role separation, custom-claim precedence, moderation, open chats, and date-range CSV exports

## Project Layout

```text
firestore.rules           Cloud Firestore security rules (custom-claim RBAC)
firebase.json             Firebase CLI config pointing to firestore.rules
firestore.indexes.json    Firestore index configuration
docs/screenshots/         App screenshots used in README
lib/
  controllers/            GetX controllers (auth, admin, orders/chat, search, settings, home)
  core/                   theme, Firebase options, pricing, image compression, shop metadata
  models/                 tire, order/inquiry, user record, moderation report
  services/               Firestore sync, tire repository, exchange rates, navigation
  views/                  customer screens, Treadly Desk, and Admin Portal
  widgets/                shared UI components and Tire Sizing Studio
assets/data/              bundled tire catalog (tires.json)
scripts/                  dataset scripts and set_custom_claims.mjs (Admin SDK helper)
test/                     unit tests
```
