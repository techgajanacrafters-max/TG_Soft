const { createHash } = require("node:crypto");
const { isDeepStrictEqual } = require("node:util");
const { resourceCounterReference } = require("./resource_usage_counter");

const OWNER_COLLECTION = "business_owners";
const SUBSCRIPTION_COLLECTION = "subscriptions";
const PLAN_COLLECTION = "super_admin_subscription_plans";
const ARCHIVE_COLLECTION = "subscription_resource_archives";

function isRecord(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

const MUTABLE_INVOICE_FIELDS = new Set([
  "date",
  "createdAt",
  "gupshupMessageId",
  "whatsappStatus",
  "whatsappSentAt",
]);

function sameInvoiceContent(existing, requested) {
  const content = (invoice) => Object.fromEntries(
    Object.entries(invoice).filter(([key]) => !MUTABLE_INVOICE_FIELDS.has(key)),
  );
  return isDeepStrictEqual(content(existing), content(requested));
}

function dateMillis(value) {
  if (value && typeof value.toMillis === "function") {
    const result = value.toMillis();
    return Number.isFinite(result) ? result : null;
  }
  if (value instanceof Date) {
    return Number.isFinite(value.getTime()) ? value.getTime() : null;
  }
  if (typeof value === "string") {
    const result = Date.parse(value);
    return Number.isFinite(result) ? result : null;
  }
  return null;
}

function monthKey(milliseconds) {
  const date = new Date(milliseconds);
  return `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, "0")}`;
}

const PRODUCT_PAYLOAD_FIELDS = new Set([
  "id", "name", "code", "category", "subcategory", "brand", "description",
  "costPrice", "sellingPrice", "quantity", "lowStockLimit", "createdAt",
  "hsnCode", "trackBatch", "batchNumber", "expiryDate", "imagePath",
  "maxDiscount", "shopId", "identityKey",
]);

function productIdentityKey(shopId, product) {
  const normalize = (value) => value.trim().toLowerCase();
  const code = normalize(product.code);
  const identity = code
    ? `code:${code}`
    : `details:${JSON.stringify([
      normalize(product.name),
      normalize(product.brand),
      normalize(product.category),
      normalize(product.subcategory),
      normalize(product.hsnCode),
    ])}`;
  return createHash("sha256").update(`${shopId}\u0000${identity}`, "utf8").digest("hex");
}

function parseProductPayload(value, productId, shopId, currentTime, invalid) {
  if (!isRecord(value)) invalid("Product details are required.");
  if (Object.keys(value).some((key) => !PRODUCT_PAYLOAD_FIELDS.has(key))) {
    invalid("Product details contain unsupported fields.");
  }
  if (value.id !== undefined && value.id !== productId) invalid("Product ID does not match the request.");
  if (value.shopId !== undefined && value.shopId !== shopId) invalid("Product shop does not match the authenticated business.");

  const string = (key, fallback = "") => {
    const field = value[key] === undefined ? fallback : value[key];
    if (typeof field !== "string") invalid(`${key} is invalid.`);
    return field;
  };
  const number = (key, fallback = 0) => {
    const field = value[key] === undefined ? fallback : value[key];
    if (typeof field !== "number" || !Number.isFinite(field) || field < 0) invalid(`${key} is invalid.`);
    return field;
  };
  const integer = (key, fallback) => {
    const field = value[key] === undefined ? fallback : value[key];
    if (!Number.isSafeInteger(field) || field < 0) invalid(`${key} is invalid.`);
    return field;
  };

  const name = string("name");
  if (!name.trim()) invalid("Product name is required.");
  const createdAt = string("createdAt", new Date(currentTime).toISOString());
  if (!Number.isFinite(Date.parse(createdAt))) invalid("createdAt is invalid.");
  const trackBatch = value.trackBatch === undefined ? false : value.trackBatch;
  if (typeof trackBatch !== "boolean") invalid("trackBatch is invalid.");
  const batchNumber = value.batchNumber === undefined ? null : value.batchNumber;
  const expiryDate = value.expiryDate === undefined ? null : value.expiryDate;
  if (batchNumber !== null && typeof batchNumber !== "string") invalid("batchNumber is invalid.");
  if (expiryDate !== null && (typeof expiryDate !== "string" || !Number.isFinite(Date.parse(expiryDate)))) invalid("expiryDate is invalid.");

  const product = {
    id: productId,
    name,
    code: string("code"),
    category: string("category"),
    subcategory: string("subcategory"),
    brand: string("brand"),
    description: string("description"),
    costPrice: number("costPrice"),
    sellingPrice: number("sellingPrice"),
    quantity: integer("quantity", 0),
    lowStockLimit: integer("lowStockLimit", 5),
    createdAt,
    hsnCode: string("hsnCode"),
    trackBatch,
    batchNumber,
    expiryDate,
    maxDiscount: number("maxDiscount"),
    shopId,
  };
  const imagePath = value.imagePath;
  if (imagePath !== undefined && imagePath !== null && imagePath !== "") {
    if (typeof imagePath !== "string") invalid("imagePath is invalid.");
    try {
      const parsed = new URL(imagePath);
      if (["http:", "https:"].includes(parsed.protocol) && parsed.hostname) {
        product.imagePath = parsed.toString();
      }
    } catch {
      // Local files and unsupported references are omitted; the app displays its logo fallback.
    }
  }
  return product;
}

function createGenericResourceHandlers({ db, FieldValue, HttpsError, now = Date.now }) {
  function invalid(message) {
    throw new HttpsError("invalid-argument", message);
  }

  function authenticatedUid(request) {
    if (!request.auth || typeof request.auth.uid !== "string" || !request.auth.uid.trim()) {
      throw new HttpsError("unauthenticated", "Sign in as a business owner.");
    }
    return request.auth.uid;
  }

  function shopIdFromOwner(owner, uid) {
    if (typeof owner.shopId === "string") return owner.shopId;
    if (typeof owner.businessId === "string") return owner.businessId;
    if (typeof owner.ownerId === "string") return owner.ownerId;
    return uid;
  }

  async function resolveOwner(uid) {
    const snapshot = await db.collection(OWNER_COLLECTION).doc(uid).get();
    if (!snapshot.exists || !snapshot.data()) {
      throw new HttpsError("permission-denied", "Owner access is required.");
    }
    const owner = snapshot.data();
    if (owner.uid !== undefined && owner.uid !== uid) {
      throw new HttpsError("permission-denied", "Owner identity is inconsistent.");
    }
    if (owner.accountStatus === "inactive" || owner.accountStatus === "suspended" || owner.archivedAt != null) {
      throw new HttpsError("failed-precondition", "This owner account is deactivated or archived.");
    }
    const shopId = shopIdFromOwner(owner, uid);
    if (typeof shopId !== "string" || !shopId.trim() || shopId.length > 128) {
      throw new HttpsError("failed-precondition", "Business assignment is missing.");
    }
    return shopId;
  }

  function storageLimitBytes(value) {
    if (value === null) return null;
    if (!isRecord(value) || typeof value.value !== "number" ||
        !Number.isFinite(value.value) || value.value < 0 ||
        !["MB", "GB", "TB"].includes(value.unit)) return undefined;
    const multiplier = value.unit === "TB" ? 1024 ** 3 : value.unit === "GB" ? 1024 ** 2 : 1024;
    const bytes = value.value * 1024 * multiplier;
    return Number.isSafeInteger(bytes) ? bytes : undefined;
  }

  function validUsageLimit(value) {
    return value === null || (Number.isSafeInteger(value) && value >= 0);
  }

  async function enforceSubscription(transaction, uid, shopId) {
    const ownerRef = db.collection(OWNER_COLLECTION).doc(uid);
    const subscriptionRef = db.collection(SUBSCRIPTION_COLLECTION).doc(uid);
    const [ownerSnapshot, subscriptionSnapshot] = await Promise.all([
      transaction.get(ownerRef),
      transaction.get(subscriptionRef),
    ]);
    if (!ownerSnapshot.exists || !ownerSnapshot.data()) {
      throw new HttpsError("permission-denied", "Owner access is required.");
    }
    const owner = ownerSnapshot.data();
    if ((owner.uid !== undefined && owner.uid !== uid) ||
        shopIdFromOwner(owner, uid) !== shopId ||
        owner.accountStatus === "inactive" ||
        owner.accountStatus === "suspended" ||
        owner.archivedAt != null) {
      throw new HttpsError("failed-precondition", "Owner account or Shop ID changed.");
    }
    if (!subscriptionSnapshot.exists || !subscriptionSnapshot.data()) {
      throw new HttpsError("failed-precondition", "An active subscription is required.");
    }
    const subscription = subscriptionSnapshot.data();
    if (subscription.ownerUid !== uid || subscription.shopId !== shopId ||
        subscription.status !== "active") {
      throw new HttpsError("failed-precondition", "An active subscription is required.");
    }
    const expiry = dateMillis(subscription.expiresAt);
    if (expiry === null || expiry <= now()) {
      throw new HttpsError("failed-precondition", "The subscription is expired.");
    }
    if (subscription.startAt !== null && subscription.startAt !== undefined) {
      const start = dateMillis(subscription.startAt);
      if (start === null || start > now()) throw new HttpsError("failed-precondition", "The subscription is not currently valid.");
    }
    const planId = subscription.planId;
    if (typeof planId !== "string" || !/^plan-[1-3]$/.test(planId)) {
      throw new HttpsError("failed-precondition", "The current subscription plan is invalid.");
    }
    const planSnapshot = await transaction.get(db.collection(PLAN_COLLECTION).doc(planId));
    if (!planSnapshot.exists || !isRecord(planSnapshot.data()) ||
        !isRecord(planSnapshot.data().limits)) {
      throw new HttpsError("failed-precondition", "The current subscription plan is unavailable.");
    }
    const plan = planSnapshot.data();
    if (plan.active !== true) throw new HttpsError("failed-precondition", "The current subscription plan is inactive.");
    const limits = plan.limits;
    if (!validUsageLimit(limits.employees) ||
        !validUsageLimit(limits.products) ||
        !validUsageLimit(limits.monthlyInvoices) ||
        !Object.hasOwn(limits, "employees") ||
        !Object.hasOwn(limits, "products") ||
        !Object.hasOwn(limits, "monthlyInvoices") ||
        !Object.hasOwn(limits, "storage")) {
      throw new HttpsError("failed-precondition", "The current subscription plan limits are invalid.");
    }
    if (limits.storage !== null && storageLimitBytes(limits.storage) === undefined) {
      throw new HttpsError("failed-precondition", "The current subscription plan storage limit is invalid.");
    }
    return limits;
  }

  function parseId(value, name) {
    if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(value)) {
      invalid(`A valid ${name} ID is required.`);
    }
    return value;
  }

  async function reconcileProductCount(transaction, counterSnapshot, shopId) {
    if (counterSnapshot.exists) {
      const counter = counterSnapshot.data() || {};
      if (counter.shopId === shopId && counter.schemaVersion === 2 &&
          Number.isSafeInteger(counter.productCount) && counter.productCount >= 0) {
        return counter.productCount;
      }
    }
    const records = await transaction.get(db.collection("products").where("shopId", "==", shopId));
    return records.size;
  }

  async function reconcileInvoiceCount(transaction, counterSnapshot, shopId, currentMonth) {
    if (counterSnapshot.exists) {
      const counter = counterSnapshot.data() || {};
      if (counter.shopId === shopId && counter.schemaVersion === 2 &&
          counter.monthlyInvoiceMonth === currentMonth &&
          Number.isSafeInteger(counter.monthlyInvoiceCount) && counter.monthlyInvoiceCount >= 0) {
        return counter.monthlyInvoiceCount;
      }
    }
    let count = 0;
    for (const collectionName of ["invoices", "bills", "purchase_invoices"]) {
      const records = await transaction.get(db.collection(collectionName).where("shopId", "==", shopId));
      records.forEach((snapshot) => {
        const data = snapshot.data() || {};
        const rawDate = data.date ?? data.createdAt ?? data.created_at ?? null;
        const milliseconds = dateMillis(rawDate);
        if (milliseconds !== null && monthKey(milliseconds) === currentMonth) count++;
      });
    }
    return count;
  }

  function writeCounter(transaction, counterRef, shopId, values) {
    transaction.set(counterRef, {
      shopId,
      schemaVersion: 2,
      productCount: values.productCount ?? 0,
      monthlyInvoiceMonth: values.monthlyInvoiceMonth ?? null,
      monthlyInvoiceCount: values.monthlyInvoiceCount ?? 0,
      storageBytes: values.storageBytes ?? 0,
      updatedAt: FieldValue.serverTimestamp(),
    });
  }

  async function createProduct(request) {
    const uid = authenticatedUid(request);
    const data = request.data;
    if (!isRecord(data)) invalid("Product details are required.");
    const productId = parseId(data.productId || data.id, "product");
    const payload = isRecord(data.product) ? data.product : isRecord(data.payload) ? data.payload : null;
    if (!payload) invalid("Product details are required.");
    const shopId = await resolveOwner(uid);
    const product = parseProductPayload(payload, productId, shopId, now(), invalid);
    const identityKey = productIdentityKey(shopId, product);
    if (data.identityKey !== undefined && data.identityKey !== identityKey) invalid("Product identity key does not match its details.");
    if (payload.identityKey !== undefined && payload.identityKey !== identityKey) invalid("Product identity key does not match its details.");
    product.identityKey = identityKey;
    const counterRef = resourceCounterReference(db, shopId);
    const productRef = db.collection("products").doc(productId);
    const identityRef = db.collection("shops").doc(shopId).collection("product_identity_keys").doc(identityKey);

    await db.runTransaction(async (transaction) => {
      const limits = await enforceSubscription(transaction, uid, shopId);
      const [counterSnapshot, existingProduct, identitySnapshot] = await Promise.all([
        transaction.get(counterRef),
        transaction.get(productRef),
        transaction.get(identityRef),
      ]);
      if (existingProduct.exists) throw new HttpsError("already-exists", "This product already exists.");
      if (identitySnapshot.exists) throw new HttpsError("already-exists", "A product with this code or matching product details already exists.");
      const productCount = await reconcileProductCount(transaction, counterSnapshot, shopId);
      if (limits.products !== null && productCount >= limits.products) {
        throw new HttpsError("resource-exhausted", "The product limit for this subscription has been reached.");
      }
      transaction.create(productRef, product);
      transaction.create(identityRef, { shopId, identityKey, productId });
      const current = counterSnapshot.exists ? (counterSnapshot.data() || {}) : {};
      writeCounter(transaction, counterRef, shopId, {
        productCount: productCount + 1,
        monthlyInvoiceMonth: current.monthlyInvoiceMonth ?? monthKey(now()),
        monthlyInvoiceCount: current.monthlyInvoiceCount ?? 0,
        storageBytes: current.storageBytes ?? 0,
      });
    }, { maxAttempts: 10 });
    return { productId };
  }

  async function deleteProduct(request) {
    const uid = authenticatedUid(request);
    const data = request.data;
    if (!isRecord(data)) invalid("A valid product ID is required.");
    const productId = parseId(data.productId || data.id, "product");
    const shopId = await resolveOwner(uid);
    const counterRef = resourceCounterReference(db, shopId);
    await db.runTransaction(async (transaction) => {
      await enforceSubscription(transaction, uid, shopId);
      const productRef = db.collection("products").doc(productId);
      const [productSnapshot, counterSnapshot] = await Promise.all([
        transaction.get(productRef),
        transaction.get(counterRef),
      ]);
      if (!productSnapshot.exists) throw new HttpsError("not-found", "Product was not found.");
      const product = productSnapshot.data() || {};
      if (product.shopId !== shopId) throw new HttpsError("permission-denied", "This product does not belong to your business.");
      const productCount = await reconcileProductCount(transaction, counterSnapshot, shopId);
      const identityKey = typeof product.identityKey === "string" ? product.identityKey : "";
      const archiveRef = db.collection(ARCHIVE_COLLECTION).doc(`${shopId}-product-${productId}`);
      transaction.set(archiveRef, { shopId, resourceType: "product", resourceId: productId, data: product, deletedAt: FieldValue.serverTimestamp() });
      transaction.delete(productRef);
      if (identityKey) transaction.delete(db.collection("shops").doc(shopId).collection("product_identity_keys").doc(identityKey));
      const current = counterSnapshot.exists ? (counterSnapshot.data() || {}) : {};
      writeCounter(transaction, counterRef, shopId, {
        productCount: Math.max(0, productCount - 1),
        monthlyInvoiceMonth: current.monthlyInvoiceMonth ?? monthKey(now()),
        monthlyInvoiceCount: current.monthlyInvoiceCount ?? 0,
        storageBytes: current.storageBytes ?? 0,
      });
    }, { maxAttempts: 10 });
    return { deleted: true, productId };
  }

  async function restoreProduct(request) {
    const uid = authenticatedUid(request);
    const data = request.data;
    if (!isRecord(data)) invalid("A valid product ID is required.");
    const productId = parseId(data.productId || data.id, "product");
    const shopId = await resolveOwner(uid);
    const counterRef = resourceCounterReference(db, shopId);
    await db.runTransaction(async (transaction) => {
      const limits = await enforceSubscription(transaction, uid, shopId);
      const archiveRef = db.collection(ARCHIVE_COLLECTION).doc(`${shopId}-product-${productId}`);
      const [archiveSnapshot, counterSnapshot, productSnapshot] = await Promise.all([
        transaction.get(archiveRef),
        transaction.get(counterRef),
        transaction.get(db.collection("products").doc(productId)),
      ]);
      if (productSnapshot.exists) throw new HttpsError("already-exists", "This product already exists.");
      if (!archiveSnapshot.exists) throw new HttpsError("not-found", "Deleted product was not found.");
      const archive = archiveSnapshot.data() || {};
      if (archive.shopId !== shopId || archive.resourceType !== "product" || !isRecord(archive.data)) {
        throw new HttpsError("failed-precondition", "Deleted product data is invalid.");
      }
      const productCount = await reconcileProductCount(transaction, counterSnapshot, shopId);
      if (limits.products !== null && productCount >= limits.products) {
        throw new HttpsError("resource-exhausted", "The product limit for this subscription has been reached.");
      }
      transaction.create(db.collection("products").doc(productId), archive.data);
      const identityKey = typeof archive.data.identityKey === "string" ? archive.data.identityKey : "";
      if (identityKey) {
        transaction.set(db.collection("shops").doc(shopId).collection("product_identity_keys").doc(identityKey), {
          shopId, identityKey, productId,
        });
      }
      transaction.delete(archiveRef);
      const current = counterSnapshot.exists ? (counterSnapshot.data() || {}) : {};
      writeCounter(transaction, counterRef, shopId, {
        productCount: productCount + 1,
        monthlyInvoiceMonth: current.monthlyInvoiceMonth ?? monthKey(now()),
        monthlyInvoiceCount: current.monthlyInvoiceCount ?? 0,
        storageBytes: current.storageBytes ?? 0,
      });
    }, { maxAttempts: 10 });
    return { restored: true, productId };
  }

  async function createInvoice(request) {
    const uid = authenticatedUid(request);
    const data = request.data;
    if (!isRecord(data)) invalid("Invoice details are required.");
    const invoiceId = parseId(data.invoiceId || data.id, "invoice");
    const payload = isRecord(data.invoice) ? data.invoice : isRecord(data.payload) ? data.payload : data;
    if (!isRecord(payload)) invalid("Invoice details are required.");
    const collectionName = typeof data.collectionName === "string" ? data.collectionName : "invoices";
    if (!["invoices", "bills", "purchase_invoices"].includes(collectionName)) {
      invalid("Unsupported invoice collection.");
    }
    const shopId = await resolveOwner(uid);
    const counterRef = resourceCounterReference(db, shopId);
    const currentTime = now();
    const currentMonth = monthKey(currentTime);
    const invoiceRef = db.collection(collectionName).doc(invoiceId);
    let alreadyCreated = false;

    await db.runTransaction(async (transaction) => {
      const limits = await enforceSubscription(transaction, uid, shopId);
      const existingInvoiceSnapshot = await transaction.get(invoiceRef);
      if (existingInvoiceSnapshot.exists) {
        const existingInvoice = existingInvoiceSnapshot.data() || {};
        if (existingInvoice.shopId !== shopId) {
          throw new HttpsError("permission-denied", "This invoice does not belong to your business.");
        }
        if (!sameInvoiceContent(existingInvoice, payload)) {
          throw new HttpsError("already-exists", "This invoice ID is already used by different bill details.");
        }
        alreadyCreated = true;
        return;
      }

      const counterSnapshot = await transaction.get(counterRef);
      const invoiceCount = await reconcileInvoiceCount(transaction, counterSnapshot, shopId, currentMonth);
      if (limits.monthlyInvoices !== null && invoiceCount >= limits.monthlyInvoices) {
        throw new HttpsError("resource-exhausted", "The monthly invoice limit for this subscription has been reached.");
      }
      const current = counterSnapshot.exists ? (counterSnapshot.data() || {}) : {};
      let productCount = current.productCount;
      if (!Number.isSafeInteger(productCount) || productCount < 0) {
        productCount = await reconcileProductCount(transaction, counterSnapshot, shopId);
      }
      const dateMillisValue = dateMillis(payload.date) ?? dateMillis(payload.createdAt) ?? currentTime;
      transaction.create(invoiceRef, {
        ...payload,
        id: invoiceId,
        shopId,
        date: payload.date ?? new Date(dateMillisValue).toISOString(),
      });
      writeCounter(transaction, counterRef, shopId, {
        productCount,
        monthlyInvoiceMonth: currentMonth,
        monthlyInvoiceCount: invoiceCount + 1,
        storageBytes: current.storageBytes ?? 0,
      });
    }, { maxAttempts: 10 });
    return alreadyCreated ? { invoiceId, alreadyCreated: true } : { invoiceId };
  }

  async function deleteInvoice(request) {
    const uid = authenticatedUid(request);
    const data = request.data;
    if (!isRecord(data)) invalid("A valid invoice ID is required.");
    const invoiceId = parseId(data.invoiceId || data.id, "invoice");
    const collectionName = typeof data.collectionName === "string" ? data.collectionName : "invoices";
    if (!["invoices", "bills", "purchase_invoices"].includes(collectionName)) invalid("Unsupported invoice collection.");
    const shopId = await resolveOwner(uid);
    const counterRef = resourceCounterReference(db, shopId);
    const currentMonth = monthKey(now());
    await db.runTransaction(async (transaction) => {
      await enforceSubscription(transaction, uid, shopId);
      const invoiceRef = db.collection(collectionName).doc(invoiceId);
      const [invoiceSnapshot, counterSnapshot] = await Promise.all([
        transaction.get(invoiceRef),
        transaction.get(counterRef),
      ]);
      if (!invoiceSnapshot.exists) throw new HttpsError("not-found", "Invoice was not found.");
      const invoice = invoiceSnapshot.data() || {};
      if (invoice.shopId !== shopId) throw new HttpsError("permission-denied", "This invoice does not belong to your business.");
      const invoiceCount = await reconcileInvoiceCount(transaction, counterSnapshot, shopId, currentMonth);
      const rawDate = invoice.date ?? invoice.createdAt ?? null;
      const milliseconds = dateMillis(rawDate);
      const decrements = milliseconds !== null && monthKey(milliseconds) === currentMonth;
      transaction.set(db.collection(ARCHIVE_COLLECTION).doc(`${shopId}-invoice-${invoiceId}`), {
        shopId, resourceType: "invoice", resourceId: invoiceId, data: invoice, deletedAt: FieldValue.serverTimestamp(),
      });
      transaction.delete(invoiceRef);
      const current = counterSnapshot.exists ? (counterSnapshot.data() || {}) : {};
      let productCount = current.productCount;
      if (!Number.isSafeInteger(productCount) || productCount < 0) {
        productCount = await reconcileProductCount(transaction, counterSnapshot, shopId);
      }
      writeCounter(transaction, counterRef, shopId, {
        productCount,
        monthlyInvoiceMonth: currentMonth,
        monthlyInvoiceCount: decrements ? Math.max(0, invoiceCount - 1) : invoiceCount,
        storageBytes: current.storageBytes ?? 0,
      });
    }, { maxAttempts: 10 });
    return { deleted: true, invoiceId };
  }

  async function restoreInvoice(request) {
    const uid = authenticatedUid(request);
    const data = request.data;
    if (!isRecord(data)) invalid("A valid invoice ID is required.");
    const invoiceId = parseId(data.invoiceId || data.id, "invoice");
    const shopId = await resolveOwner(uid);
    const counterRef = resourceCounterReference(db, shopId);
    const currentMonth = monthKey(now());
    await db.runTransaction(async (transaction) => {
      const limits = await enforceSubscription(transaction, uid, shopId);
      const archiveRef = db.collection(ARCHIVE_COLLECTION).doc(`${shopId}-invoice-${invoiceId}`);
      const [archiveSnapshot, counterSnapshot, invoiceSnapshot] = await Promise.all([
        transaction.get(archiveRef),
        transaction.get(counterRef),
        transaction.get(db.collection("invoices").doc(invoiceId)),
      ]);
      if (invoiceSnapshot.exists) throw new HttpsError("already-exists", "This invoice already exists.");
      if (!archiveSnapshot.exists) throw new HttpsError("not-found", "Deleted invoice was not found.");
      const archive = archiveSnapshot.data() || {};
      if (archive.shopId !== shopId || archive.resourceType !== "invoice" || !isRecord(archive.data)) {
        throw new HttpsError("failed-precondition", "Deleted invoice data is invalid.");
      }
      const rawDate = archive.data.date ?? archive.data.createdAt ?? null;
      const milliseconds = dateMillis(rawDate);
      const isCurrentMonth = milliseconds !== null && monthKey(milliseconds) === currentMonth;
      const invoiceCount = await reconcileInvoiceCount(transaction, counterSnapshot, shopId, currentMonth);
      if (isCurrentMonth && limits.monthlyInvoices !== null && invoiceCount >= limits.monthlyInvoices) {
        throw new HttpsError("resource-exhausted", "The monthly invoice limit for this subscription has been reached.");
      }
      transaction.create(db.collection("invoices").doc(invoiceId), archive.data);
      transaction.delete(archiveRef);
      const current = counterSnapshot.exists ? (counterSnapshot.data() || {}) : {};
      let productCount = current.productCount;
      if (!Number.isSafeInteger(productCount) || productCount < 0) {
        productCount = await reconcileProductCount(transaction, counterSnapshot, shopId);
      }
      writeCounter(transaction, counterRef, shopId, {
        productCount,
        monthlyInvoiceMonth: currentMonth,
        monthlyInvoiceCount: isCurrentMonth ? invoiceCount + 1 : invoiceCount,
        storageBytes: current.storageBytes ?? 0,
      });
    }, { maxAttempts: 10 });
    return { restored: true, invoiceId };
  }

  return { createProduct, deleteProduct, restoreProduct, createInvoice, deleteInvoice, restoreInvoice };
}

module.exports = { createGenericResourceHandlers };
