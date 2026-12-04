const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const admin = require("firebase-admin");
const {
  FieldValue,
  Timestamp,
  getFirestore,
} = require("firebase-admin/firestore");
const { HttpsError } = require("firebase-functions/v2/https");
const { after, test } = require("node:test");

const { employeeCounterReference } = require("./employee_counter");
const { createEmployeeHandlers } = require("./employee_handlers");

const app = admin.initializeApp({ projectId: "demo-tgsoft" });
const db = getFirestore(app);
const fixedNow = Date.now();

after(async () => {
  await app.delete();
});

async function createOwner({
  limit = 2,
  status = "active",
  expiresAt = Timestamp.fromMillis(fixedNow + 86_400_000),
} = {}) {
  const uid = `owner-${randomUUID()}`;
  const shopId = `shop-${randomUUID()}`;
  await db.collection("business_owners").doc(uid).set({ uid, shopId });
  await db.collection("subscriptions").doc(uid).set({
    ownerUid: uid,
    shopId,
    planId: "plan-1",
    status,
    startAt: Timestamp.fromMillis(fixedNow - 86_400_000),
    expiresAt,
    planSnapshot: { limits: { employees: limit } },
  });
  await db.collection("super_admin_subscription_plans").doc("plan-1").set({
    active: true,
    limits: { employees: limit },
  });
  return { uid, shopId };
}

function request(uid, data) {
  return {
    auth: uid ? { uid, token: {} } : null,
    data,
  };
}

function createInput(attendancePin = "101") {
  return {
    name: "Test Employee",
    phone: "",
    email: "",
    designation: "",
    address: "",
    attendancePin,
  };
}

function handlers(now = () => fixedNow) {
  return createEmployeeHandlers({ db, FieldValue, HttpsError, now });
}

async function employeesForShop(shopId) {
  return db.collection("employees").where("shopId", "==", shopId).get();
}

async function assertCallableError(promise, code) {
  await assert.rejects(promise, (error) => {
    assert.equal(error.code, code);
    return true;
  });
}

test("owner can create a compatible employee document and initializes its counter", async () => {
  const owner = await createOwner({ limit: 3 });
  const result = await handlers().createEmployee(
    request(owner.uid, createInput()),
  );
  const employee = await db.collection("employees").doc(result.employeeId).get();
  const counter = await employeeCounterReference(db, owner.shopId).get();

  assert.equal(employee.get("shopId"), owner.shopId);
  assert.equal(employee.get("adminId"), owner.uid);
  assert.equal(employee.get("attendancePin"), "101");
  assert.equal(employee.get("createdAt"), new Date(fixedNow).toISOString());
  assert.equal(employee.get("phoneNormalized"), "");
  assert.equal(employee.get("uid"), undefined);
  assert.equal(counter.get("employeeCount"), 1);
  assert.equal(counter.get("schemaVersion"), 1);
});

test("a third employee is rejected when the configured subscription limit is reached", async () => {
  const owner = await createOwner({ limit: 2 });
  const service = handlers();
  await service.createEmployee(request(owner.uid, createInput("101")));
  await service.createEmployee(request(owner.uid, createInput("102")));

  await assertCallableError(
    service.createEmployee(request(owner.uid, createInput("103"))),
    "resource-exhausted",
  );
  assert.equal((await employeesForShop(owner.shopId)).size, 2);
  assert.equal(
    (await employeeCounterReference(db, owner.shopId).get()).get("employeeCount"),
    2,
  );
});

test("a null configured employee limit remains unlimited", async () => {
  const owner = await createOwner({ limit: null });
  const service = handlers();

  await service.createEmployee(request(owner.uid, createInput("151")));
  await service.createEmployee(request(owner.uid, createInput("152")));
  await service.createEmployee(request(owner.uid, createInput("153")));

  assert.equal((await employeesForShop(owner.shopId)).size, 3);
  assert.equal(
    (await employeeCounterReference(db, owner.shopId).get()).get("employeeCount"),
    3,
  );
});

test("employee creation reads the current plan limit instead of a stale subscription snapshot", async () => {
  const owner = await createOwner({ limit: 3 });
  await db.collection("super_admin_subscription_plans").doc("plan-1").update({
    limits: { employees: 1 },
  });
  const service = handlers();
  await service.createEmployee(request(owner.uid, createInput("181")));

  await assertCallableError(
    service.createEmployee(request(owner.uid, createInput("182"))),
    "resource-exhausted",
  );
  assert.equal((await employeesForShop(owner.shopId)).size, 1);
});

test("concurrent employee creates cannot exceed the configured limit", async () => {
  const owner = await createOwner({ limit: 2 });
  await employeeCounterReference(db, owner.shopId).set({
    shopId: owner.shopId,
    employeeCount: 0,
    schemaVersion: 1,
  });
  const service = handlers();
  const results = await Promise.allSettled([
    service.createEmployee(request(owner.uid, createInput("201"))),
    service.createEmployee(request(owner.uid, createInput("202"))),
    service.createEmployee(request(owner.uid, createInput("203"))),
  ]);
  const successes = results.filter((result) => result.status === "fulfilled");
  const failures = results.filter((result) => result.status === "rejected");

  assert.equal(
    successes.length,
    2,
    JSON.stringify(
      results.map((result) =>
        result.status === "rejected"
          ? { code: result.reason.code, message: result.reason.message }
          : { employeeId: result.value.employeeId },
      ),
    ),
  );
  assert.equal(failures.length, 1);
  assert.equal(
    failures[0].reason.code,
    "resource-exhausted",
    JSON.stringify({
      message: failures[0].reason.message,
      stack: failures[0].reason.stack,
    }),
  );
  assert.equal((await employeesForShop(owner.shopId)).size, 2);
  assert.equal(
    (await employeeCounterReference(db, owner.shopId).get()).get("employeeCount"),
    2,
  );
});

test("deletion decrements the counter and preserves invoice history", async () => {
  const owner = await createOwner({ limit: 2 });
  const service = handlers();
  const first = await service.createEmployee(
    request(owner.uid, createInput("301")),
  );
  await service.createEmployee(request(owner.uid, createInput("302")));
  const invoiceRef = db.collection("invoices").doc(`invoice-${randomUUID()}`);
  await invoiceRef.set({
    shopId: owner.shopId,
    employeeId: first.employeeId,
    employeeName: "Historical Employee",
  });

  await service.deleteEmployee(
    request(owner.uid, { employeeId: first.employeeId }),
  );
  assert.equal((await employeesForShop(owner.shopId)).size, 1);
  assert.equal(
    (await employeeCounterReference(db, owner.shopId).get()).get("employeeCount"),
    1,
  );
  assert.equal((await invoiceRef.get()).get("employeeName"), "Historical Employee");

  await service.createEmployee(request(owner.uid, createInput("303")));
  assert.equal((await employeesForShop(owner.shopId)).size, 2);
  assert.equal(
    (await employeeCounterReference(db, owner.shopId).get()).get("employeeCount"),
    2,
  );
});

test("cross-shop creates use the authenticated owner's shop and cross-shop deletes fail", async () => {
  const ownerA = await createOwner({ limit: 2 });
  const ownerB = await createOwner({ limit: 2 });
  const service = handlers();
  await assertCallableError(
    service.createEmployee(
      request(ownerB.uid, { ...createInput("400"), shopId: ownerA.shopId }),
    ),
    "invalid-argument",
  );
  const employeeA = await service.createEmployee(
    request(ownerA.uid, createInput("401")),
  );

  const employeeB = await service.createEmployee(
    request(ownerB.uid, createInput("402")),
  );
  const storedEmployeeB = await db
    .collection("employees")
    .doc(employeeB.employeeId)
    .get();
  assert.equal(storedEmployeeB.get("shopId"), ownerB.shopId);
  assert.equal(storedEmployeeB.get("adminId"), ownerB.uid);

  await assertCallableError(
    service.deleteEmployee(
      request(ownerB.uid, { employeeId: employeeA.employeeId }),
    ),
    "permission-denied",
  );
  assert.equal(
    (await db.collection("employees").doc(employeeA.employeeId).get()).exists,
    true,
  );
  assert.equal(
    (await employeeCounterReference(db, ownerA.shopId).get()).get("employeeCount"),
    1,
  );
});

test("inactive and expired subscriptions cannot create employees", async () => {
  const inactiveOwner = await createOwner({ status: "suspended" });
  const expiredOwner = await createOwner({
    expiresAt: Timestamp.fromMillis(fixedNow - 1),
  });
  const service = handlers();

  await assertCallableError(
    service.createEmployee(request(inactiveOwner.uid, createInput("501"))),
    "failed-precondition",
  );
  await assertCallableError(
    service.createEmployee(request(expiredOwner.uid, createInput("502"))),
    "failed-precondition",
  );
  assert.equal((await employeesForShop(inactiveOwner.shopId)).size, 0);
  assert.equal((await employeesForShop(expiredOwner.shopId)).size, 0);
});

test("missing authentication, owner profile, or valid plan limit fails closed", async () => {
  const ownerWithoutLimit = await createOwner({ limit: undefined });
  await db.collection("super_admin_subscription_plans").doc("plan-1").update({
    limits: {},
  });
  const service = handlers();

  await assertCallableError(
    service.createEmployee(request(null, createInput("601"))),
    "unauthenticated",
  );
  await assertCallableError(
    service.createEmployee(request(`missing-${randomUUID()}`, createInput("602"))),
    "permission-denied",
  );
  await assertCallableError(
    service.createEmployee(request(ownerWithoutLimit.uid, createInput("603"))),
    "failed-precondition",
  );
});

test("inactive owner profiles, invalid employee fields, and duplicate attendance PINs are rejected", async () => {
  const inactiveOwner = await createOwner();
  await db.collection("business_owners").doc(inactiveOwner.uid).update({ accountStatus: "inactive" });
  const service = handlers();
  await assertCallableError(
    service.createEmployee(request(inactiveOwner.uid, createInput("701"))),
    "failed-precondition",
  );

  const owner = await createOwner();
  await assertCallableError(
    service.createEmployee(request(owner.uid, { ...createInput("702"), name: "  " })),
    "invalid-argument",
  );
  await assertCallableError(
    service.createEmployee(request(owner.uid, createInput("7"))),
    "invalid-argument",
  );
  await service.createEmployee(request(owner.uid, createInput("703")));
  await assertCallableError(
    service.createEmployee(request(owner.uid, createInput("703"))),
    "already-exists",
  );
  assert.equal((await employeesForShop(owner.shopId)).size, 1);
});

test("missing or malformed employee counters cannot bypass the plan limit", async () => {
  const missingCounterOwner = await createOwner({ limit: 1 });
  await db.collection("employees").doc(`existing-${randomUUID()}`).set({
    shopId: missingCounterOwner.shopId,
    adminId: missingCounterOwner.uid,
    name: "Existing employee",
    attendancePin: "801",
  });
  const service = handlers();
  await assertCallableError(
    service.createEmployee(request(missingCounterOwner.uid, createInput("802"))),
    "resource-exhausted",
  );

  const malformedCounterOwner = await createOwner({ limit: 1 });
  const malformedCounter = employeeCounterReference(db, malformedCounterOwner.shopId);
  await malformedCounter.set({ shopId: malformedCounterOwner.shopId, employeeCount: 0, schemaVersion: 99 });
  await db.collection("employees").doc(`existing-${randomUUID()}`).set({
    shopId: malformedCounterOwner.shopId,
    adminId: malformedCounterOwner.uid,
    name: "Existing employee",
    attendancePin: "803",
  });
  await assertCallableError(
    service.createEmployee(request(malformedCounterOwner.uid, createInput("804"))),
    "resource-exhausted",
  );
});
