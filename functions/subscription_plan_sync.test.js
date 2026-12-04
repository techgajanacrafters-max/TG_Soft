const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const admin = require("firebase-admin");
const {
  FieldPath,
  FieldValue,
  Timestamp,
  getFirestore,
} = require("firebase-admin/firestore");
const { after, test } = require("node:test");

const { createSubscriptionPlanSyncHandler } = require("./subscription_plan_sync");

const app = admin.initializeApp({ projectId: "demo-tgsoft" });
const db = getFirestore(app);
const service = createSubscriptionPlanSyncHandler({ db, FieldValue, FieldPath });

after(async () => {
  await app.delete();
});

function planSnapshot({ employees = 2, priceAmount = 10, durationDays = 30 } = {}) {
  return {
    name: "Configured plan",
    priceAmount,
    currencyCode: "USD",
    durationDays,
    active: true,
    features: ["Current feature"],
    limits: {
      employees,
      products: 10,
      monthlyInvoices: 100,
      storage: { value: 1, unit: "GB" },
    },
  };
}

async function savePlanVersion(planId, version, snapshot) {
  const planRef = db.collection("super_admin_subscription_plans").doc(planId);
  const before = await planRef.get();
  const revisionId = `revision-${version}-${randomUUID()}`;
  await planRef.collection("revisions").doc(revisionId).set({
    version,
    planSnapshot: snapshot,
    recordedByUid: "super-admin-test",
    subscriptionSync: { status: "pending" },
  });
  await planRef.set({
    version,
    latestRevisionId: revisionId,
    subscriptionSync: { version, status: "pending" },
  }, { merge: true });
  return {
    params: { planId },
    data: { before, after: await planRef.get() },
  };
}

async function createSubscription({ uid, planId, shopId, snapshot, version = 1 }) {
  await db.collection("business_owners").doc(uid).set({ uid, shopId });
  await db.collection("subscriptions").doc(uid).set({
    ownerUid: uid,
    shopId,
    planId,
    planSnapshot: snapshot,
    planSnapshotVersion: version,
    status: "active",
    startAt: Timestamp.fromDate(new Date("2026-01-01T00:00:00Z")),
    expiresAt: Timestamp.fromDate(new Date("2026-02-01T00:00:00Z")),
    renewalAt: Timestamp.fromDate(new Date("2026-02-01T00:00:00Z")),
    version: 5,
    paymentReference: "do-not-change",
  });
}

test("sync applies a new snapshot, appends history, and is idempotent", async () => {
  const planId = `plan-1`;
  const uid = `owner-${randomUUID()}`;
  const shopId = `shop-${randomUUID()}`;
  const oldSnapshot = { id: planId, ...planSnapshot() };
  const newSnapshot = planSnapshot({ employees: 4, priceAmount: 15 });
  await createSubscription({ uid, planId, shopId, snapshot: oldSnapshot });

  const previousHistory = db.collection("subscription_history").doc(`history-${uid}`);
  await previousHistory.set({
    ownerUid: uid,
    action: "renew",
    paymentReference: "PAYMENT-123",
    timestamp: Timestamp.fromDate(new Date("2026-01-01T00:00:00Z")),
  });

  const event = await savePlanVersion(planId, 2, newSnapshot);
  await service.handlePlanWrite(event);

  const subscription = await db.collection("subscriptions").doc(uid).get();
  assert.deepEqual(subscription.get("planSnapshot"), {
    id: planId,
    name: newSnapshot.name,
    priceAmount: newSnapshot.priceAmount,
    currencyCode: newSnapshot.currencyCode,
    durationDays: newSnapshot.durationDays,
    features: newSnapshot.features,
    limits: newSnapshot.limits,
  });
  assert.equal(subscription.get("planSnapshotVersion"), 2);
  assert.equal(subscription.get("version"), 6);
  assert.equal(subscription.get("paymentReference"), "do-not-change");
  assert.equal(subscription.get("status"), "active");
  assert.equal(subscription.get("expiresAt").toMillis(), Timestamp.fromDate(
    new Date("2026-02-01T00:00:00Z"),
  ).toMillis());

  const history = await db.collection("subscription_history")
    .where("ownerUid", "==", uid)
    .get();
  assert.equal(history.size, 2);
  const planChange = history.docs.find((doc) =>
    doc.get("action") === "plan_configuration_updated",
  );
  assert.ok(planChange);
  assert.equal(planChange.get("previousPlanSnapshotVersion"), 1);
  assert.equal(planChange.get("newPlanSnapshotVersion"), 2);
  assert.equal(planChange.get("previousPlanSnapshot.limits.employees"), 2);
  assert.equal(planChange.get("newPlanSnapshot.limits.employees"), 4);
  assert.equal(planChange.get("paymentReference"), null);
  assert.equal((await previousHistory.get()).get("paymentReference"), "PAYMENT-123");

  await service.handlePlanWrite(event);
  assert.equal((await db.collection("subscription_history")
    .where("ownerUid", "==", uid)
    .get()).size, 2);
});

test("out-of-order plan events cannot roll a subscription back", async () => {
  const planId = "plan-2";
  const uid = `owner-${randomUUID()}`;
  const shopId = `shop-${randomUUID()}`;
  await createSubscription({
    uid,
    planId,
    shopId,
    snapshot: { id: planId, ...planSnapshot() },
  });

  const versionTwo = await savePlanVersion(
    planId,
    2,
    planSnapshot({ employees: 3 }),
  );
  const versionThree = await savePlanVersion(
    planId,
    3,
    planSnapshot({ employees: 5 }),
  );
  await service.handlePlanWrite(versionThree);
  await service.handlePlanWrite(versionTwo);

  const subscription = await db.collection("subscriptions").doc(uid).get();
  assert.equal(subscription.get("planSnapshotVersion"), 3);
  assert.equal(subscription.get("planSnapshot.limits.employees"), 5);
  const plan = await db.collection("super_admin_subscription_plans").doc(planId).get();
  assert.equal(plan.get("subscriptionSync.version"), 3);
  assert.equal(plan.get("subscriptionSync.status"), "complete");
});

test("invalid owner-Shop mappings are preserved and surfaced for review", async () => {
  const planId = "plan-3";
  const uid = `owner-${randomUUID()}`;
  await createSubscription({
    uid,
    planId,
    shopId: `subscription-shop-${randomUUID()}`,
    snapshot: { id: planId, ...planSnapshot() },
  });
  await db.collection("business_owners").doc(uid).update({
    shopId: `different-shop-${randomUUID()}`,
  });

  const event = await savePlanVersion(
    planId,
    2,
    planSnapshot({ employees: 7 }),
  );
  await service.handlePlanWrite(event);

  const subscription = await db.collection("subscriptions").doc(uid).get();
  assert.equal(subscription.get("planSnapshotVersion"), 1);
  const plan = await db.collection("super_admin_subscription_plans").doc(planId).get();
  assert.equal(plan.get("subscriptionSync.status"), "needs_review");
  assert.equal(plan.get("subscriptionSync.reviewCount"), 1);
  assert.deepEqual(plan.get("subscriptionSync.reviewOwnerUids"), [uid]);
});
