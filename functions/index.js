const { onCall, onRequest, HttpsError } = require('firebase-functions/v2/https');
const {
  onDocumentCreated,
  onDocumentUpdated,
} = require('firebase-functions/v2/firestore');
const { defineSecret } = require('firebase-functions/params');
const logger = require('firebase-functions/logger');
const admin = require('firebase-admin');
const { fareFor } = require('./rates');
const { verifySignature, readPaidEvent } = require('./lib');

admin.initializeApp();
const db = admin.firestore();

// Singapore is the closest region. Create the Firestore database there too.
const REGION = 'asia-southeast1';
const PAYMONGO_KEY = defineSecret('PAYMONGO_SECRET_KEY');
const PAYMONGO_WEBHOOK = defineSecret('PAYMONGO_WEBHOOK_SECRET');

// Payment methods the customer can choose. Each must be enabled in the
// PayMongo dashboard (Settings > Payment Methods).
const METHODS = { gcash: ['gcash'], maya: ['paymaya'], card: ['card'] };
const LABEL = { sakay: 'Sakay', pabili: 'Pabili', padala: 'Padala' };

async function roleOf(uid) {
  const snap = await db.collection('users').doc(uid).get();
  return snap.exists ? snap.data().role : null;
}

/** Starts a PayMongo checkout for one of the customer's bookings. */
exports.createPayment = onCall(
  { region: REGION, secrets: [PAYMONGO_KEY] },
  async (req) => {
    if (!req.auth) throw new HttpsError('unauthenticated', 'Please sign in.');
    const { bookingId, method } = req.data || {};
    if (typeof bookingId !== 'string' || !METHODS[method]) {
      throw new HttpsError('invalid-argument', 'Unknown booking or method.');
    }
    const ref = db.collection('bookings').doc(bookingId);
    const snap = await ref.get();
    if (!snap.exists) throw new HttpsError('not-found', 'Booking not found.');
    const b = snap.data();
    if (b.customer_id !== req.auth.uid) {
      throw new HttpsError('permission-denied', 'Not your booking.');
    }
    if (!['pending', 'accepted'].includes(b.status)) {
      throw new HttpsError('failed-precondition', 'This booking is closed.');
    }
    if (b.payment_status === 'paid') {
      throw new HttpsError('already-exists', 'Already paid.');
    }
    // Never charge a price the server's own rates do not agree with.
    if (fareFor(b.service, b.km) !== b.fare) {
      throw new HttpsError('failed-precondition', 'Fare does not match rates.');
    }
    if (b.fare < 20) {
      throw new HttpsError('failed-precondition', 'Fare is below the minimum.');
    }
    const project = process.env.GCLOUD_PROJECT;
    const res = await fetch('https://api.paymongo.com/v1/checkout_sessions', {
      method: 'POST',
      headers: {
        accept: 'application/json',
        'content-type': 'application/json',
        authorization:
          'Basic ' + Buffer.from(PAYMONGO_KEY.value() + ':').toString('base64'),
      },
      body: JSON.stringify({
        data: {
          attributes: {
            line_items: [
              {
                name: `GelloRide ${LABEL[b.service]}`,
                amount: b.fare * 100,
                currency: 'PHP',
                quantity: 1,
              },
            ],
            payment_method_types: METHODS[method],
            description: `${b.pickup} to ${b.dropoff}`.slice(0, 200),
            reference_number: bookingId,
            metadata: { booking_id: bookingId },
            send_email_receipt: false,
            success_url: `https://${project}.web.app/paid.html`,
            cancel_url: `https://${project}.web.app/cancelled.html`,
          },
        },
      }),
    });
    const json = await res.json().catch(() => ({}));
    if (!res.ok) {
      logger.error('PayMongo rejected the checkout', res.status, json);
      throw new HttpsError('internal', 'Could not start the payment.');
    }
    await ref.update({
      paymongo_session_id: json.data.id,
      payment_status: 'unpaid',
    });
    return { url: json.data.attributes.checkout_url };
  },
);

/** PayMongo calls this when a customer finishes paying. */
exports.paymongoWebhook = onRequest(
  { region: REGION, secrets: [PAYMONGO_WEBHOOK] },
  async (req, res) => {
    if (req.method !== 'POST') return void res.status(405).send('POST only');
    const ok = verifySignature(
      req.rawBody.toString('utf8'),
      req.get('Paymongo-Signature'),
      PAYMONGO_WEBHOOK.value(),
      Math.floor(Date.now() / 1000),
    );
    if (!ok) return void res.status(400).send('Bad signature');

    const paid = readPaidEvent(req.body);
    if (!paid) return void res.status(200).send('Ignored');

    const ref = db.collection('bookings').doc(paid.bookingId);
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) return logger.warn('Paid unknown booking', paid);
      const b = snap.data();
      if (b.payment_status === 'paid') return;
      if (paid.amount !== b.fare * 100) {
        logger.error('Paid amount does not match the fare', paid, b.fare);
        return tx.update(ref, { payment_status: 'review' });
      }
      tx.update(ref, {
        payment_status: 'paid',
        paid_at: admin.firestore.FieldValue.serverTimestamp(),
        paymongo_session_id: paid.sessionId,
      });
    });
    res.status(200).send('OK');
  },
);

/** Lets an admin make someone a driver (or back to customer). */
exports.setUserRole = onCall({ region: REGION }, async (req) => {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Please sign in.');
  if ((await roleOf(req.auth.uid)) !== 'admin') {
    throw new HttpsError('permission-denied', 'Admins only.');
  }
  const email = String((req.data || {}).email || '').trim().toLowerCase();
  const role = (req.data || {}).role;
  if (!email || !['driver', 'customer'].includes(role)) {
    throw new HttpsError('invalid-argument', 'Email and role are needed.');
  }
  let user;
  try {
    user = await admin.auth().getUserByEmail(email);
  } catch (_) {
    throw new HttpsError(
      'not-found',
      'No account with that email. Ask them to sign up in the app first.',
    );
  }
  if ((await roleOf(user.uid)) === 'admin') {
    throw new HttpsError('failed-precondition', 'That person is an admin.');
  }
  await db
    .collection('users')
    .doc(user.uid)
    .set({ role, full_name: user.displayName || '' }, { merge: true });
  return { name: user.displayName || email };
});

/** Alerts online drivers about a new booking. */
exports.onBookingCreated = onDocumentCreated(
  { region: REGION, document: 'bookings/{id}' },
  async (event) => {
    const b = event.data.data();
    await admin.messaging().send({
      topic: 'drivers',
      notification: {
        title: `New ${LABEL[b.service] || 'booking'}: ₱${b.fare}`,
        body: `${b.pickup} to ${b.dropoff}`.slice(0, 150),
      },
      android: { priority: 'high' },
      data: { booking_id: event.params.id },
    });
  },
);

/** Tells the customer (and rider) when something changes. */
exports.onBookingUpdated = onDocumentUpdated(
  { region: REGION, document: 'bookings/{id}' },
  async (event) => {
    const before = event.data.before.data();
    const after = event.data.after.data();
    const send = (topic, title, body) =>
      admin
        .messaging()
        .send({ topic, notification: { title, body }, android: { priority: 'high' } })
        .catch((e) => logger.warn('Notification failed', e.message));
    const customer = `customer_${after.customer_id}`;
    if (before.status !== after.status) {
      if (after.status === 'accepted') {
        await send(customer, 'Rider on the way', 'Open GelloRide to track your rider.');
      } else if (after.status === 'completed') {
        await send(customer, 'Trip completed', 'Thanks for riding! Please rate your rider.');
      } else if (after.status === 'cancelled' && after.driver_id) {
        await send(`driver_${after.driver_id}`, 'Booking cancelled', `${after.pickup} to ${after.dropoff}`.slice(0, 150));
      }
    }
    if (before.payment_status !== 'paid' && after.payment_status === 'paid') {
      await send(customer, 'Payment received', `₱${after.fare} paid online. Salamat!`);
      if (after.driver_id) {
        await send(`driver_${after.driver_id}`, 'Booking paid online', `₱${after.fare} was paid. Do not collect cash.`);
      }
    }
  },
);
