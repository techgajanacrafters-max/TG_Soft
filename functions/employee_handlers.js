const {
  employeeCounterReference,
} = require("./employee_counter");

const EMPLOYEE_COLLECTION = "employees";
const OWNER_COLLECTION = "business_owners";
const SUBSCRIPTION_COLLECTION = "subscriptions";
const CREATE_FIELDS = new Set([
  "name",
  "phone",
  "email",
  "designation",
  "address",
  "attendancePin",
]);

function createEmployeeHandlers({ db, FieldValue, HttpsError, now = Date.now }) {
  function invalid(message) {
    throw new HttpsError("invalid-argument", message);
  }

  function authenticatedUid(request) {
    if (
      !request.auth ||
      typeof request.auth.uid !== "string" ||
      !request.auth.uid.trim()
    ) {
      throw new HttpsError("unauthenticated", "Sign in as a business owner.");
    }
    return request.auth.uid;
  }

  function parseCreateInput(value) {
    if (!value || typeof value !== "object" || Array.isArray(value)) {
      invalid("Employee details are required.");
    }
    if (Object.keys(value).some((key) => !CREATE_FIELDS.has(key))) {
      invalid("Employee details contain unsupported fields.");
    }

    const stringField = (key, maxLength, required = false) => {
      const field = value[key] ?? "";
      if (typeof field !== "string" || field.length > maxLength) {
        invalid(`${key} is invalid.`);
      }
      const normalized = field.trim();
      if (required && !normalized) invalid(`${key} is required.`);
      return normalized;
    };

    const name = stringField("name", 120, true);
    const phone = stringField("phone", 40);
    const email = stringField("email", 254);
    const designation = stringField("designation", 120);
    const address = stringField("address", 500);
    const attendancePin = stringField("attendancePin", 3, true);
    const phoneNormalized = phone.replace(/\D/g, "");

    if (!/^\d{3}$/.test(attendancePin)) {
      invalid("Employee attendance PIN must be exactly 3 digits.");
    }
    if (phone && (phoneNormalized.length < 7 || phoneNormalized.length > 15)) {
      invalid("Enter a valid phone number.");
    }
    if (email && !email.includes("@")) {
      invalid("Enter a valid email address.");
    }

    return {
      name,
      phone,
      phoneNormalized,
      email,
      designation,
      address,
      attendancePin,
    };
  }

  function shopIdFromOwner(owner, uid) {
    if (Object.hasOwn(owner, "shopId")) return owner.shopId;
    if (Object.hasOwn(owner, "businessId")) return owner.businessId;
    if (Object.hasOwn(owner, "ownerId")) return owner.ownerId;
    return uid;
  }

  async function resolveOwner(uid) {
    const ownerSnapshot = await db.collection(OWNER_COLLECTION).doc(uid).get();
    if (!ownerSnapshot.exists || !ownerSnapshot.data()) {
      throw new HttpsError("permission-denied", "Owner access is required.");
    }

    const owner = ownerSnapshot.data();
    if (owner.uid !== undefined && owner.uid !== uid) {
      throw new HttpsError("permission-denied", "Owner identity is inconsistent.");
    }
    if (owner.accountStatus === "inactive" ||
        owner.accountStatus === "suspended" ||
        owner.archivedAt != null) {
      throw new HttpsError(
        "failed-precondition",
        "This owner account is deactivated or archived.",
      );
    }
    const shopId = shopIdFromOwner(owner, uid);
    if (
      typeof shopId !== "string" ||
      !shopId.trim() ||
      shopId.length > 128
    ) {
      throw new HttpsError("failed-precondition", "Business assignment is missing.");
    }
    return { uid, shopId };
  }

  function dateMillis(value) {
    if (value && typeof value.toMillis === "function") {
      const milliseconds = value.toMillis();
      return Number.isFinite(milliseconds) ? milliseconds : null;
    }
    if (value instanceof Date) {
      return Number.isFinite(value.getTime()) ? value.getTime() : null;
    }
    if (typeof value === "string") {
      const milliseconds = Date.parse(value);
      return Number.isFinite(milliseconds) ? milliseconds : null;
    }
    return null;
  }

  function validateSubscription(subscription, plan, uid, shopId, currentTime) {
    if (subscription.ownerUid !== uid || subscription.shopId !== shopId) {
      throw new HttpsError(
        "failed-precondition",
        "Subscription ownership does not match this business.",
      );
    }
    if (subscription.status !== "active") {
      throw new HttpsError(
        "failed-precondition",
        "An active subscription is required to add employees.",
      );
    }

    const expiry = dateMillis(subscription.expiresAt);
    if (expiry === null || expiry <= currentTime) {
      throw new HttpsError(
        "failed-precondition",
        "The subscription is expired or has no valid expiry date.",
      );
    }
    if (subscription.startAt !== null && subscription.startAt !== undefined) {
      const start = dateMillis(subscription.startAt);
      if (start === null || start > currentTime) {
        throw new HttpsError(
          "failed-precondition",
          "The subscription is not currently valid.",
        );
      }
    }

    const limits = plan && plan.limits;
    const limit = limits && limits.employees;
    if (
      !limits ||
      !Object.hasOwn(limits, "employees") ||
      (limit !== null && (!Number.isSafeInteger(limit) || limit < 0))
    ) {
      throw new HttpsError(
        "failed-precondition",
        "The current subscription plan employee limit is invalid.",
      );
    }
    return limit;
  }

  function employeeCountFromCounter(snapshot, shopId) {
    const counter = snapshot.data() || {};
    if (
      counter.shopId !== shopId ||
      counter.schemaVersion !== 1 ||
      !Number.isSafeInteger(counter.employeeCount) ||
      counter.employeeCount < 0
    ) {
      return null;
    }
    return counter.employeeCount;
  }

  async function readEmployeeCount(transaction, counterSnapshot, shopId) {
    if (counterSnapshot.exists) {
      const count = employeeCountFromCounter(counterSnapshot, shopId);
      if (count !== null) return count;
    }

    const existingEmployees = await transaction.get(
      db.collection(EMPLOYEE_COLLECTION).where("shopId", "==", shopId),
    );
    return existingEmployees.size;
  }

  function writeCounter(transaction, counterRef, shopId, employeeCount) {
    transaction.set(counterRef, {
      shopId,
      employeeCount,
      schemaVersion: 1,
      updatedAt: FieldValue.serverTimestamp(),
    });
  }

  async function createEmployee(request) {
    const uid = authenticatedUid(request);
    const input = parseCreateInput(request.data);
    const { shopId } = await resolveOwner(uid);
    const ownerRef = db.collection(OWNER_COLLECTION).doc(uid);
    const subscriptionRef = db.collection(SUBSCRIPTION_COLLECTION).doc(uid);
    const counterRef = employeeCounterReference(db, shopId);
    const employeeRef = db.collection(EMPLOYEE_COLLECTION).doc();

    await db.runTransaction(async (transaction) => {
      const [ownerSnapshot, subscriptionSnapshot, counterSnapshot] =
        await Promise.all([
          transaction.get(ownerRef),
          transaction.get(subscriptionRef),
          transaction.get(counterRef),
        ]);
      const currentOwner = ownerSnapshot.data();
      const currentShopId = currentOwner
        ? shopIdFromOwner(currentOwner, uid)
        : null;
      if (
        !ownerSnapshot.exists ||
        !currentOwner ||
        (currentOwner.uid !== undefined && currentOwner.uid !== uid) ||
        currentShopId !== shopId
      ) {
        throw new HttpsError(
          "failed-precondition",
          "Owner identity changed. Reload and try again.",
        );
      }
      if (!subscriptionSnapshot.exists || !subscriptionSnapshot.data()) {
        throw new HttpsError(
          "failed-precondition",
          "An active subscription is required to add employees.",
        );
      }

      const currentTime = now();
      const subscription = subscriptionSnapshot.data();
      const planId = subscription.planId;
      if (typeof planId !== "string" || !/^plan-[1-3]$/.test(planId)) {
        throw new HttpsError(
          "failed-precondition",
          "The current subscription plan is invalid.",
        );
      }
      const planSnapshot = await transaction.get(
        db.collection("super_admin_subscription_plans").doc(planId),
      );
      if (!planSnapshot.exists || !planSnapshot.data()) {
        throw new HttpsError(
          "failed-precondition",
          "The current subscription plan is unavailable.",
        );
      }

      const limit = validateSubscription(
        subscription,
        planSnapshot.data(),
        uid,
        shopId,
        currentTime,
      );
      const employees = db.collection(EMPLOYEE_COLLECTION);
      const duplicatePinQuery = employees
        .where("shopId", "==", shopId)
        .where("adminId", "==", uid)
        .where("attendancePin", "==", input.attendancePin)
        .limit(1);
      const duplicatePhoneQuery = input.phoneNormalized
        ? employees
            .where("shopId", "==", shopId)
            .where("adminId", "==", uid)
            .where("phoneNormalized", "==", input.phoneNormalized)
            .limit(1)
        : null;
      const [duplicatePin, duplicatePhone] = await Promise.all([
        transaction.get(duplicatePinQuery),
        duplicatePhoneQuery ? transaction.get(duplicatePhoneQuery) : null,
      ]);
      if (!duplicatePin.empty) {
        throw new HttpsError(
          "already-exists",
          "This attendance PIN is already in use for this business.",
        );
      }
      if (duplicatePhone && !duplicatePhone.empty) {
        throw new HttpsError(
          "already-exists",
          "An employee with this phone number already exists.",
        );
      }

      const employeeCount = await readEmployeeCount(
        transaction,
        counterSnapshot,
        shopId,
      );
      if (limit !== null && employeeCount >= limit) {
        throw new HttpsError(
          "resource-exhausted",
          "The employee limit for this subscription has been reached.",
        );
      }

      transaction.create(employeeRef, {
        name: input.name,
        phone: input.phone,
        email: input.email,
        designation: input.designation,
        address: input.address,
        attendancePin: input.attendancePin,
        shopId,
        adminId: uid,
        createdAt: new Date(currentTime).toISOString(),
        phoneNormalized: input.phoneNormalized,
      });
      writeCounter(transaction, counterRef, shopId, employeeCount + 1);
    }, { maxAttempts: 10 });

    return { employeeId: employeeRef.id };
  }

  async function deleteEmployee(request) {
    const uid = authenticatedUid(request);
    const data = request.data;
    if (
      !data ||
      typeof data !== "object" ||
      Array.isArray(data) ||
      Object.keys(data).some((key) => key !== "employeeId") ||
      typeof data.employeeId !== "string" ||
      !/^[A-Za-z0-9_-]{1,128}$/.test(data.employeeId)
    ) {
      invalid("A valid employee ID is required.");
    }

    const { shopId } = await resolveOwner(uid);
    const ownerRef = db.collection(OWNER_COLLECTION).doc(uid);
    const employeeRef = db.collection(EMPLOYEE_COLLECTION).doc(data.employeeId);
    const counterRef = employeeCounterReference(db, shopId);

    await db.runTransaction(async (transaction) => {
      const [ownerSnapshot, employeeSnapshot, counterSnapshot] =
        await Promise.all([
          transaction.get(ownerRef),
          transaction.get(employeeRef),
          transaction.get(counterRef),
        ]);
      const currentOwner = ownerSnapshot.data();
      const currentShopId = currentOwner
        ? shopIdFromOwner(currentOwner, uid)
        : null;
      if (
        !ownerSnapshot.exists ||
        !currentOwner ||
        (currentOwner.uid !== undefined && currentOwner.uid !== uid) ||
        currentShopId !== shopId
      ) {
        throw new HttpsError(
          "failed-precondition",
          "Owner identity changed. Reload and try again.",
        );
      }
      if (!employeeSnapshot.exists) {
        throw new HttpsError("not-found", "Employee was not found.");
      }
      const employee = employeeSnapshot.data() || {};
      if (employee.shopId !== shopId || employee.adminId !== uid) {
        throw new HttpsError(
          "permission-denied",
          "This employee does not belong to your business.",
        );
      }

      const employeeCount = await readEmployeeCount(
        transaction,
        counterSnapshot,
        shopId,
      );
      if (employeeCount < 1) {
        throw new HttpsError(
          "failed-precondition",
          "Employee usage data needs administrator reconciliation.",
        );
      }

      transaction.delete(employeeRef);
      writeCounter(transaction, counterRef, shopId, employeeCount - 1);
    }, { maxAttempts: 10 });

    return { deleted: true, employeeId: data.employeeId };
  }

  return { createEmployee, deleteEmployee };
}

module.exports = { createEmployeeHandlers };
