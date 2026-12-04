const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const admin = require("firebase-admin");
const { FieldValue, getFirestore } = require("firebase-admin/firestore");
const { HttpsError } = require("firebase-functions/v2/https");
const { after, test } = require("node:test");

const { createAdminPinHandlers } = require("./admin_pin_handlers");

const app = admin.initializeApp({ projectId: "demo-tgsoft" });
const db = getFirestore(app);

after(async () => {
  await app.delete();
});

async function createOwner() {
  const uid = `owner-${randomUUID()}`;
  const shopId = `shop-${randomUUID()}`;
  await db.collection("business_owners").doc(uid).set({ shopId });
  return { uid, shopId };
}

function request(uid, data, authTime = Math.floor(Date.now() / 1000)) {
  return {
    auth: { uid, token: { auth_time: authTime } },
    data,
  };
}

function createHandlers(database = db) {
  return createAdminPinHandlers({ db: database, FieldValue, HttpsError });
}

test("default, reset, and latest PIN survive separate verifier instances", async () => {
  const owner = await createOwner();
  const initialHandlers = createHandlers();

  assert.deepEqual(
    await initialHandlers.verifyAdminPin(
      request(owner.uid, { pin: "1234" }),
    ),
    { valid: true },
  );

  assert.deepEqual(
    await initialHandlers.setAdminPin(
      request(owner.uid, { pin: "5678" }),
    ),
    { success: true },
  );
  assert.deepEqual(
    await initialHandlers.verifyAdminPin(
      request(owner.uid, { pin: "1234" }),
    ),
    { valid: false },
  );
  assert.deepEqual(
    await initialHandlers.verifyAdminPin(
      request(owner.uid, { pin: "5678" }),
    ),
    { valid: true },
  );

  await initialHandlers.setAdminPin(request(owner.uid, { pin: "9999" }));
  const restartedHandlers = createHandlers();
  assert.deepEqual(
    await restartedHandlers.verifyAdminPin(
      request(owner.uid, { pin: "1234" }),
    ),
    { valid: false },
  );
  assert.deepEqual(
    await restartedHandlers.verifyAdminPin(
      request(owner.uid, { pin: "5678" }),
    ),
    { valid: false },
  );
  assert.deepEqual(
    await restartedHandlers.verifyAdminPin(
      request(owner.uid, { pin: "9999" }),
    ),
    { valid: true },
  );

  const storedSecret = (
    await db.collection("admin_pin_secrets").doc(owner.shopId).get()
  ).data();
  assert.equal(typeof storedSecret.salt, "string");
  assert.equal(typeof storedSecret.hash, "string");
  assert.equal("pin" in storedSecret, false);
});

test("failed PIN reset leaves the configured PIN unchanged", async () => {
  const owner = await createOwner();
  const handlers = createHandlers();
  await handlers.setAdminPin(request(owner.uid, { pin: "5678" }));

  const failingDatabase = {
    collection: (name) => db.collection(name),
    runTransaction: async () => {
      throw new Error("Simulated transaction failure.");
    },
  };
  const failingHandlers = createHandlers(failingDatabase);
  await assert.rejects(
    failingHandlers.setAdminPin(request(owner.uid, { pin: "9999" })),
    /Simulated transaction failure/,
  );

  const verifier = createHandlers();
  assert.deepEqual(
    await verifier.verifyAdminPin(request(owner.uid, { pin: "5678" })),
    { valid: true },
  );
  assert.deepEqual(
    await verifier.verifyAdminPin(request(owner.uid, { pin: "9999" })),
    { valid: false },
  );
});

test("malformed configured PIN records fail closed instead of using 1234", async () => {
  const owner = await createOwner();
  await db.collection("admin_pin_secrets").doc(owner.shopId).set({});

  const handlers = createHandlers();
  assert.deepEqual(
    await handlers.verifyAdminPin(request(owner.uid, { pin: "1234" })),
    { valid: false },
  );
});

test("Firestore read failures do not fall back to the default PIN", async () => {
  const owner = await createOwner();
  const failingReadDatabase = {
    collection: (name) => {
      if (name === "admin_pin_secrets") {
        return {
          doc: () => ({
            get: async () => {
              throw new Error("Simulated secret read failure.");
            },
          }),
        };
      }
      return db.collection(name);
    },
    runTransaction: (...args) => db.runTransaction(...args),
  };

  await assert.rejects(
    createHandlers(failingReadDatabase).verifyAdminPin(
      request(owner.uid, { pin: "1234" }),
    ),
    /Simulated secret read failure/,
  );
});

test("Owner authorization and recent re-authentication are required", async () => {
  const owner = await createOwner();
  const adminUid = `admin-${randomUUID()}`;
  await db.collection("admins").doc(adminUid).set({ shopId: owner.shopId });
  await db.collection("business_owners").doc(owner.shopId).set({
    shopId: owner.shopId,
  });

  const handlers = createHandlers();
  await assert.rejects(
    handlers.verifyAdminPin({ auth: null, data: { pin: "1234" } }),
    (error) => error.code === "unauthenticated",
  );
  await assert.rejects(
    handlers.verifyAdminPin(request(adminUid, { pin: "1234" })),
    (error) => error.code === "permission-denied",
  );
  await assert.rejects(
    handlers.setAdminPin(
      request(
        owner.uid,
        { pin: "5678" },
        Math.floor(Date.now() / 1000) - 301,
      ),
    ),
    (error) => error.code === "unauthenticated",
  );
});

test("rate limiting locks after five invalid attempts and reset clears the lock", async () => {
  const owner = await createOwner();
  const handlers = createHandlers();

  for (let attempt = 0; attempt < 5; attempt++) {
    assert.deepEqual(
      await handlers.verifyAdminPin(request(owner.uid, { pin: "0000" })),
      { valid: false },
    );
  }
  await assert.rejects(
    handlers.verifyAdminPin(request(owner.uid, { pin: "1234" })),
    (error) => error.code === "resource-exhausted",
  );

  await handlers.setAdminPin(request(owner.uid, { pin: "5678" }));
  assert.deepEqual(
    await handlers.verifyAdminPin(request(owner.uid, { pin: "5678" })),
    { valid: true },
  );
});
