const { createHash } = require("node:crypto");

const { hashPin, isValidPin, verifyPin } = require("./pin_crypto");

const ATTEMPT_WINDOW_MS = 10 * 60 * 1000;
const LOCKOUT_MS = 60 * 1000;
const MAX_ATTEMPTS = 5;

function createAdminPinHandlers({ db, FieldValue, HttpsError }) {
  async function resolveOwner(request) {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign in to continue.");
    }

    const uid = request.auth.uid;
    const [ownerSnapshot, adminSnapshot] = await Promise.all([
      db.collection("business_owners").doc(uid).get(),
      db.collection("admins").doc(uid).get(),
    ]);
    if (!ownerSnapshot.exists || adminSnapshot.exists) {
      throw new HttpsError("permission-denied", "Owner access is required.");
    }

    const owner = ownerSnapshot.data() || {};
    const shopId =
      owner.shopId || owner.businessId || owner.ownerId || uid;
    if (typeof shopId !== "string" || shopId.length === 0) {
      throw new HttpsError(
        "failed-precondition",
        "Business assignment is missing.",
      );
    }
    return { uid, shopId };
  }

  function attemptDocumentId(uid, shopId) {
    return createHash("sha256")
      .update(`${uid}\u0000${shopId}`)
      .digest("hex");
  }

  async function reserveAttempt(reference) {
    const now = Date.now();
    return db.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(reference);
      const data = snapshot.data() || {};
      const lockedUntil = Number(data.lockedUntil || 0);
      if (lockedUntil > now) {
        throw new HttpsError(
          "resource-exhausted",
          "Too many incorrect PIN attempts. Please wait and try again.",
        );
      }

      const previousWindow = Number(data.windowStartedAt || 0);
      const isNewWindow =
        previousWindow === 0 || now - previousWindow >= ATTEMPT_WINDOW_MS;
      const attempts = isNewWindow ? 1 : Number(data.attempts || 0) + 1;
      transaction.set(reference, {
        attempts,
        windowStartedAt: isNewWindow ? now : previousWindow,
        lockedUntil: 0,
      });
      return attempts;
    });
  }

  async function recordFailedAttempt(reference) {
    await db.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(reference);
      const data = snapshot.data() || {};
      const attempts = Number(data.attempts || 0);
      if (attempts >= MAX_ATTEMPTS) {
        transaction.set(
          reference,
          { attempts: 0, lockedUntil: Date.now() + LOCKOUT_MS },
          { merge: true },
        );
      }
    });
  }

  async function clearAttempts(reference) {
    await reference.set(
      { attempts: 0, windowStartedAt: 0, lockedUntil: 0 },
      { merge: true },
    );
  }

  async function verifyAdminPin(request) {
    const { uid, shopId } = await resolveOwner(request);
    const pin = request.data && request.data.pin;
    if (!isValidPin(pin)) {
      throw new HttpsError("invalid-argument", "Enter a valid four-digit PIN.");
    }

    const attemptReference = db
      .collection("admin_pin_attempts")
      .doc(attemptDocumentId(uid, shopId));
    await reserveAttempt(attemptReference);

    const secretSnapshot = await db
      .collection("admin_pin_secrets")
      .doc(shopId)
      .get();
    const pinRecord = secretSnapshot.exists ? secretSnapshot.data() : null;
    const valid = await verifyPin(pin, pinRecord);
    if (!valid) {
      await recordFailedAttempt(attemptReference);
      return { valid: false };
    }

    await clearAttempts(attemptReference);
    return { valid: true };
  }

  async function setAdminPin(request) {
    const { uid, shopId } = await resolveOwner(request);
    const pin = request.data && request.data.pin;
    if (!isValidPin(pin)) {
      throw new HttpsError("invalid-argument", "Enter a valid four-digit PIN.");
    }

    const authTime = Number(request.auth.token.auth_time || 0);
    if (authTime === 0 || Date.now() / 1000 - authTime > 5 * 60) {
      throw new HttpsError(
        "unauthenticated",
        "Re-authenticate before changing the Admin PIN.",
      );
    }

    const hashedPin = await hashPin(pin);
    const secretReference = db.collection("admin_pin_secrets").doc(shopId);
    const attemptReference = db
      .collection("admin_pin_attempts")
      .doc(attemptDocumentId(uid, shopId));

    await db.runTransaction(async (transaction) => {
      transaction.set(secretReference, {
        ...hashedPin,
        updatedBy: uid,
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.set(attemptReference, {
        attempts: 0,
        windowStartedAt: 0,
        lockedUntil: 0,
      });
    });

    return { success: true };
  }

  return { setAdminPin, verifyAdminPin };
}

module.exports = { createAdminPinHandlers };
