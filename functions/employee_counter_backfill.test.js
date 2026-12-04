const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const admin = require("firebase-admin");
const { getFirestore } = require("firebase-admin/firestore");
const { after, test } = require("node:test");

const { employeeCounterReference } = require("./employee_counter");
const { reconcileEmployeeCounters } = require("./employee_counter_backfill");

const app = admin.initializeApp({ projectId: "demo-tgsoft" });
const db = getFirestore(app);

after(async () => {
  await app.delete();
});

test("backfill defaults to read-only and reconciles shop counts transactionally", async () => {
  const shopId = `legacy-shop-${randomUUID()}`;
  const employees = db.collection("employees");
  await employees.doc(`legacy-${randomUUID()}`).set({ shopId, adminId: "owner" });
  await employees.doc(`legacy-${randomUUID()}`).set({ shopId, adminId: "owner" });
  const counter = employeeCounterReference(db, shopId);

  const dryRun = await reconcileEmployeeCounters({ db });
  assert.equal(dryRun.applied, false);
  assert.equal(
    dryRun.results.find((result) => result.shopId === shopId).employeeCount,
    2,
  );
  assert.equal((await counter.get()).exists, false);

  const applied = await reconcileEmployeeCounters({ db, apply: true });
  assert.equal(applied.applied, true);
  assert.equal(
    (await counter.get()).get("employeeCount"),
    2,
  );
});

test("backfill refuses to write when legacy employees lack a valid Shop ID", async () => {
  const employeeId = `invalid-${randomUUID()}`;
  await db.collection("employees").doc(employeeId).set({ name: "No Shop" });

  const result = await reconcileEmployeeCounters({ db, apply: true });
  assert.equal(result.applied, false);
  assert.equal(result.invalidEmployees.includes(employeeId), true);
});
