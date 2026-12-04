const assert = require("node:assert/strict");
const { createHash, randomUUID } = require("node:crypto");
const admin = require("firebase-admin");
const { Timestamp, getFirestore } = require("firebase-admin/firestore");
const { HttpsError } = require("firebase-functions/v2/https");
const { after, test } = require("node:test");

const { createGenericResourceHandlers } = require("./generic_resource_handlers");
const { resourceCounterReference } = require("./resource_usage_counter");

const app = admin.initializeApp({ projectId: "demo-tgsoft-resource-test" });
const db = getFirestore(app);
const fixedNow = Date.now();

after(async () => app.delete());

async function createOwner({ productLimit = 2, invoiceLimit = 2, storage = null, status = "active" } = {}) {
  const uid = `resource-owner-${randomUUID()}`;
  const shopId = `resource-shop-${randomUUID()}`;
  await db.collection("business_owners").doc(uid).set({ uid, shopId, accountStatus: "active" });
  await db.collection("subscriptions").doc(uid).set({
    ownerUid: uid,
    shopId,
    planId: "plan-1",
    status,
    startAt: Timestamp.fromMillis(fixedNow - 86400000),
    expiresAt: Timestamp.fromMillis(fixedNow + 86400000),
  });
  await db.collection("super_admin_subscription_plans").doc("plan-1").set({
    active: true,
    limits: { employees: 10, products: productLimit, monthlyInvoices: invoiceLimit, storage },
  });
  return { uid, shopId };
}

function request(uid, data) {
  return { auth: { uid, token: {} }, data };
}

function handlers() {
  return createGenericResourceHandlers({
    db,
    FieldValue: require("firebase-admin/firestore").FieldValue,
    HttpsError,
    now: () => fixedNow,
  });
}

test("product creates, deletes, restores, and concurrent creates enforce the limit", async () => {
  const owner = await createOwner({ productLimit: 2 });
  const service = handlers();
  const first = await service.createProduct(request(owner.uid, {
    productId: `product-${randomUUID()}`,
    product: { name: "One", quantity: 1, imagePath: "C:\\fake\\selected.png" },
  }));
  await service.createProduct(request(owner.uid, {
    productId: `product-${randomUUID()}`,
    product: { name: "Two", quantity: 1 },
  }));
  const storedProduct = await db.collection("products").doc(first.productId).get();
  const productCounter = await resourceCounterReference(db, owner.shopId).get();
  const identityKey = storedProduct.get("identityKey");
  const identityLock = await db.collection("shops").doc(owner.shopId).collection("product_identity_keys").doc(identityKey).get();
  assert.equal(storedProduct.get("shopId"), owner.shopId);
  assert.equal(storedProduct.get("imagePath"), undefined);
  assert.equal(identityLock.get("productId"), first.productId);
  const expectedIdentity = `details:${JSON.stringify(["one", "", "", "", ""])}`;
  const expectedKey = createHash("sha256").update(`${owner.shopId}\u0000${expectedIdentity}`, "utf8").digest("hex");
  assert.equal(identityKey, expectedKey);
  assert.equal(productCounter.get("productCount"), 2);
  await assert.rejects(
    service.createProduct(request(owner.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: "Three", quantity: 1 },
    })),
    (error) => error.code === "resource-exhausted",
  );
  await service.deleteProduct(request(owner.uid, { productId: first.productId }));
  await service.restoreProduct(request(owner.uid, { productId: first.productId }));
  await assert.rejects(
    service.createProduct(request(owner.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: "Again", quantity: 1 },
    })),
    (error) => error.code === "resource-exhausted",
  );
});

test("monthly invoice limit is enforced across sales, bills, and purchase invoices", async () => {
  const owner = await createOwner({ invoiceLimit: 2 });
  const service = handlers();
  await service.createInvoice(request(owner.uid, {
    invoiceId: `invoice-${randomUUID()}`,
    collectionName: "invoices",
    invoice: { date: Timestamp.fromMillis(fixedNow), customerName: "A" },
  }));
  await service.createInvoice(request(owner.uid, {
    invoiceId: `invoice-${randomUUID()}`,
    collectionName: "purchase_invoices",
    invoice: { date: Timestamp.fromMillis(fixedNow), customerName: "B" },
  }));
  await assert.rejects(
    service.createInvoice(request(owner.uid, {
      invoiceId: `invoice-${randomUUID()}`,
      collectionName: "bills",
      invoice: { date: Timestamp.fromMillis(fixedNow), customerName: "C" },
    })),
    (error) => error.code === "resource-exhausted",
  );
});

test("retrying a saved invoice ID is idempotent and does not increment the counter twice", async () => {
  const owner = await createOwner({ invoiceLimit: 2 });
  const service = handlers();
  const invoiceId = `invoice-${randomUUID()}`;
  const invoice = {
    id: invoiceId,
    shopId: owner.shopId,
    invoiceNumber: "1126-00001",
    customerName: "Asha Stores",
    customerPhone: "919876543210",
    actualTotal: 1250.25,
    subtotal: 1200.25,
    discount: 50,
    gstAmount: 216.05,
    grandTotal: 1416.3,
    paymentMethod: "UPI",
    paymentDetails: { method: "UPI" },
    items: [{
      productId: "product-1",
      productName: "Test product",
      sellingPrice: 625.125,
      quantity: 2,
      discount: 0,
      lineTotal: 1250.25,
    }],
    date: new Date(fixedNow).toISOString(),
    createdAt: new Date(fixedNow).toISOString(),
    gupshupMessageId: null,
    whatsappStatus: "pending",
    whatsappSentAt: null,
  };
  const first = await service.createInvoice(request(owner.uid, {
    invoiceId,
    invoice,
  }));
  const retry = await service.createInvoice(request(owner.uid, {
    invoiceId,
    invoice: {
      ...invoice,
      date: new Date(fixedNow + 60_000).toISOString(),
      createdAt: new Date(fixedNow + 60_000).toISOString(),
      whatsappStatus: "sent",
      gupshupMessageId: "message-123",
    },
  }));

  assert.deepEqual(first, { invoiceId });
  assert.deepEqual(retry, { invoiceId, alreadyCreated: true });
  assert.equal((await db.collection("invoices").doc(invoiceId).get()).get("grandTotal"), 1416.3);
  assert.equal(
    (await resourceCounterReference(db, owner.shopId).get()).get("monthlyInvoiceCount"),
    1,
  );
});

test("reusing a saved invoice ID with different bill contents is rejected", async () => {
  const owner = await createOwner({ invoiceLimit: 2 });
  const service = handlers();
  const invoiceId = `invoice-${randomUUID()}`;
  const invoice = {
    id: invoiceId,
    shopId: owner.shopId,
    invoiceNumber: "1126-00002",
    customerName: "Asha Stores",
    grandTotal: 100,
    items: [],
  };
  await service.createInvoice(request(owner.uid, { invoiceId, invoice }));

  await assert.rejects(
    service.createInvoice(request(owner.uid, {
      invoiceId,
      invoice: { ...invoice, grandTotal: 200 },
    })),
    (error) => error.code === "already-exists",
  );
});

test("expired and inactive subscriptions cannot create resources", async () => {
  const owner = await createOwner({ status: "inactive" });
  const service = handlers();
  await assert.rejects(
    service.createProduct(request(owner.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: "Blocked" },
    })),
    (error) => error.code === "failed-precondition",
  );

  const expiredOwner = await createOwner({ productLimit: 5 });
  await db.collection("subscriptions").doc(expiredOwner.uid).update({
    expiresAt: Timestamp.fromMillis(fixedNow - 1),
  });
  await assert.rejects(
    service.createProduct(request(expiredOwner.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: "Expired", quantity: 1 },
    })),
    (error) => error.code === "failed-precondition",
  );
});

test("null product and invoice limits remain unlimited", async () => {
  const owner = await createOwner({ productLimit: null, invoiceLimit: null });
  const service = handlers();
  for (let index = 0; index < 3; index++) {
    await service.createProduct(request(owner.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: `Unlimited ${index}` },
    }));
  }
  for (let index = 0; index < 3; index++) {
    await service.createInvoice(request(owner.uid, {
      invoiceId: `invoice-${randomUUID()}`,
      invoice: { date: Timestamp.fromMillis(fixedNow), customerName: `Unlimited ${index}` },
    }));
  }
});

test("concurrent product creates cannot exceed the configured limit", async () => {
  const owner = await createOwner({ productLimit: 2 });
  const service = handlers();
  const results = await Promise.allSettled(
    [1, 2, 3].map((index) =>
      service.createProduct(request(owner.uid, {
        productId: `concurrent-product-${randomUUID()}`,
        product: { name: `Concurrent ${index}` },
      })),
    ),
  );
  const successes = results.filter((result) => result.status === "fulfilled");
  const failures = results.filter((result) => result.status === "rejected");
  assert.equal(successes.length, 2);
  assert.equal(failures.length, 1);
  assert.equal(failures[0].reason.code, "resource-exhausted");
});

test("product identity locks reject duplicates and malformed fields", async () => {
  const owner = await createOwner({ productLimit: 5 });
  const service = handlers();
  await service.createProduct(request(owner.uid, {
    productId: `product-${randomUUID()}`,
    product: { name: "Duplicate by details", quantity: 1 },
  }));
  await assert.rejects(
    service.createProduct(request(owner.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: " Duplicate by details ", quantity: 1 },
    })),
    (error) => error.code === "already-exists",
  );
  await assert.rejects(
    service.createProduct(request(owner.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: "Invalid quantity", quantity: "1" },
    })),
    (error) => error.code === "invalid-argument",
  );
  assert.equal((await resourceCounterReference(db, owner.shopId).get()).get("productCount"), 1);
});

test("inactive owner and cross-shop payloads are rejected", async () => {
  const owner = await createOwner({ productLimit: 5 });
  const other = await createOwner({ productLimit: 5 });
  const service = handlers();
  await db.collection("business_owners").doc(owner.uid).update({ accountStatus: "inactive" });
  await assert.rejects(
    service.createProduct(request(owner.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: "Blocked owner", quantity: 1 },
    })),
    (error) => error.code === "failed-precondition",
  );
  await assert.rejects(
    service.createProduct(request(other.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: "Wrong shop", quantity: 1, shopId: owner.shopId },
    })),
    (error) => error.code === "invalid-argument",
  );
});

test("missing or malformed counters cannot bypass the configured product limit", async () => {
  const owner = await createOwner({ productLimit: 1 });
  await db.collection("products").doc("existing-a").set({ shopId: owner.shopId, name: "Existing A" });
  await db.collection("products").doc("existing-b").set({ shopId: owner.shopId, name: "Existing B" });
  const counter = resourceCounterReference(db, owner.shopId);
  await counter.set({ shopId: owner.shopId, schemaVersion: 999, productCount: 0 });
  await assert.rejects(
    handlers().createProduct(request(owner.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: "Must be blocked", quantity: 1 },
    })),
    (error) => error.code === "resource-exhausted",
  );
  assert.equal((await db.collection("products").where("shopId", "==", owner.shopId).get()).size, 2);
  assert.equal((await counter.get()).get("productCount"), 0);

  const missingCounterOwner = await createOwner({ productLimit: 1 });
  await db.collection("products").doc(`missing-counter-a-${randomUUID()}`).set({ shopId: missingCounterOwner.shopId, name: "Existing A" });
  await db.collection("products").doc(`missing-counter-b-${randomUUID()}`).set({ shopId: missingCounterOwner.shopId, name: "Existing B" });
  await assert.rejects(
    handlers().createProduct(request(missingCounterOwner.uid, {
      productId: `product-${randomUUID()}`,
      product: { name: "Must be blocked", quantity: 1 },
    })),
    (error) => error.code === "resource-exhausted",
  );
});
