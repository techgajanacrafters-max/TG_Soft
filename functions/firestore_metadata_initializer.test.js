const assert = require("node:assert/strict");
const { createHash, randomUUID } = require("node:crypto");
const admin = require("firebase-admin");
const { getFirestore } = require("firebase-admin/firestore");
const { after, test } = require("node:test");
const { initializeFirestoreMetadata } = require("./firestore_metadata_initializer");

const app = admin.initializeApp({ projectId: "demo-tgsoft" });
const db = getFirestore(app);

after(async () => {
  await app.delete();
});

test("initializer rebuilds employee and product metadata only from emulator records", async () => {
  const suffix = randomUUID();
  const ownerUid = `owner-${suffix}`;
  const shopId = `shop-${suffix}`;
  const employeeId = `employee-${suffix}`;
  const productId = `product-${suffix}`;
  const identityKey = createHash("sha256")
    .update(`${shopId}\0code:test-1`, "utf8")
    .digest("hex");

  await db.collection("business_owners").doc(ownerUid).set({ shopId });
  await db.collection("employees").doc(employeeId).set({
    shopId,
    adminId: ownerUid,
    attendancePin: "007",
    phone: "123-456-7890",
  });
  await db.collection("products").doc(productId).set({
    shopId,
    name: "Test product",
    code: " TEST-1 ",
  });

  try {
    const report = await initializeFirestoreMetadata({ db });
    assert.equal(report.shops, 1);
    assert.equal(report.employees, 1);
    assert.equal(report.products, 1);
    assert.equal(
      (await db.doc(`shops/${shopId}/usage_counters/employees`).get())
        .get("employeeCount"),
      1,
    );
    assert.equal(
      (await db.doc(`shops/${shopId}/usage_counters/products`).get())
        .get("productCount"),
      1,
    );
    assert.equal(
      (await db.doc(`shops/${shopId}/employee_identity_keys/pin-007`).get())
        .get("employeeId"),
      employeeId,
    );
    assert.equal(
      (await db.doc(`shops/${shopId}/employee_identity_keys/phone-1234567890`).get())
        .get("employeeId"),
      employeeId,
    );
    assert.equal(
      (await db.collection("products").doc(productId).get()).get("identityKey"),
      identityKey,
    );
    assert.equal(
      (await db.doc(`shops/${shopId}/product_identity_keys/${identityKey}`).get())
        .get("productId"),
      productId,
    );
  } finally {
    await db.recursiveDelete(db.collection("shops").doc(shopId));
    await Promise.all([
      db.collection("business_owners").doc(ownerUid).delete(),
      db.collection("employees").doc(employeeId).delete(),
      db.collection("products").doc(productId).delete(),
    ]);
  }
});
