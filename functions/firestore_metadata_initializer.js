const { createHash } = require("node:crypto");
const { FieldValue } = require("firebase-admin/firestore");

function normalize(value) {
  return typeof value === "string" ? value.trim().toLowerCase() : "";
}

function productIdentity(product) {
  const code = normalize(product.code);
  if (code) return `code:${code}`;
  const name = normalize(product.name);
  if (!name) throw new Error("A product is missing a name required for identity.");
  return `details:${JSON.stringify([
    name,
    normalize(product.brand),
    normalize(product.category),
    normalize(product.subcategory),
    normalize(product.hsnCode),
  ])}`;
}

function productIdentityKey(shopId, product) {
  return createHash("sha256")
    .update(`${shopId}\0${productIdentity(product)}`, "utf8")
    .digest("hex");
}

async function initializeFirestoreMetadata({ db }) {
  const [employeeSnapshots, productSnapshots] = await Promise.all([
    db.collection("employees").get(),
    db.collection("products").get(),
  ]);
  const shops = new Map();
  const ownerUidByShop = new Map();

  function getShop(shopId) {
    if (typeof shopId !== "string" || !shopId.trim() ||
        shopId.length > 128 || shopId.includes("/")) {
      throw new Error("A business record has an invalid Shop ID.");
    }
    if (!shops.has(shopId)) {
      shops.set(shopId, {
        employees: [],
        products: [],
        employeeKeys: new Map(),
        productKeys: new Map(),
      });
    }
    return shops.get(shopId);
  }

  const owners = await db.collection("business_owners").get();
  for (const ownerSnapshot of owners.docs) {
    const owner = ownerSnapshot.data();
    const shopId = owner.shopId ?? owner.businessId ?? owner.ownerId ?? ownerSnapshot.id;
    getShop(shopId);
    const existingOwnerUid = ownerUidByShop.get(shopId);
    if (existingOwnerUid && existingOwnerUid !== ownerSnapshot.id) {
      throw new Error(`Multiple owners share Shop ID ${shopId}.`);
    }
    ownerUidByShop.set(shopId, ownerSnapshot.id);
  }

  for (const employeeSnapshot of employeeSnapshots.docs) {
    const employee = employeeSnapshot.data();
    const shop = getShop(employee.shopId);
    const ownerUid = employee.adminId;
    const pin = employee.attendancePin;
    if (typeof ownerUid !== "string" || !ownerUid ||
        typeof pin !== "string" || !/^[0-9]{3}$/.test(pin)) {
      throw new Error(`Employee ${employeeSnapshot.id} has invalid ownership or PIN metadata.`);
    }
    if (ownerUidByShop.get(employee.shopId) !== ownerUid) {
      throw new Error(`Employee ${employeeSnapshot.id} does not match the Shop owner.`);
    }
    const identities = [{ kind: "pin", value: pin }];
    const phone = typeof employee.phoneNormalized === "string" &&
        employee.phoneNormalized.trim()
      ? employee.phoneNormalized.trim()
      : (typeof employee.phone === "string" ? employee.phone.replace(/\D/g, "") : "");
    if (phone) {
      if (!/^[0-9]{7,15}$/.test(phone)) {
        throw new Error(`Employee ${employeeSnapshot.id} has invalid phone metadata.`);
      }
      identities.push({ kind: "phone", value: phone });
    }
    for (const identity of identities) {
      const key = `${identity.kind}-${identity.value}`;
      const existing = shop.employeeKeys.get(key);
      if (existing && existing.employeeId !== employeeSnapshot.id) {
        throw new Error(`Duplicate employee identity ${key} exists in ${employee.shopId}.`);
      }
      shop.employeeKeys.set(key, {
        ...identity,
        employeeId: employeeSnapshot.id,
        ownerUid,
      });
    }
    shop.employees.push(employeeSnapshot);
  }

  for (const productSnapshot of productSnapshots.docs) {
    const product = productSnapshot.data();
    const shop = getShop(product.shopId);
    if (!ownerUidByShop.has(product.shopId)) {
      throw new Error(`Product ${productSnapshot.id} has no matching owner profile.`);
    }
    const identityKey = productIdentityKey(product.shopId, product);
    const existing = shop.productKeys.get(identityKey);
    if (existing && existing !== productSnapshot.id) {
      throw new Error(`Duplicate product identity exists in ${product.shopId}.`);
    }
    shop.productKeys.set(identityKey, productSnapshot.id);
    shop.products.push({ snapshot: productSnapshot, identityKey });
  }

  const batches = [];
  for (const [shopId, shop] of shops) {
    const employeeIdentityReferences = [...shop.employeeKeys.keys()].map((key) =>
      db.collection("shops").doc(shopId)
        .collection("employee_identity_keys").doc(key));
    const productIdentityReferences = [...shop.productKeys.keys()].map((key) =>
      db.collection("shops").doc(shopId)
        .collection("product_identity_keys").doc(key));
    const identityReferences = [
      ...employeeIdentityReferences,
      ...productIdentityReferences,
    ];
    const existingLocks = identityReferences.length
      ? await db.getAll(...identityReferences)
      : [];
    const expectedLocks = [
      ...[...shop.employeeKeys].map(([key, identity]) => ({
        key,
        data: {
          shopId,
          ownerUid: identity.ownerUid,
          employeeId: identity.employeeId,
          kind: identity.kind,
          value: identity.value,
        },
      })),
      ...[...shop.productKeys].map(([key, productId]) => ({
        key,
        data: { shopId, productId, identityKey: key },
      })),
    ];
    for (let index = 0; index < existingLocks.length; index++) {
      const current = existingLocks[index];
      const expected = expectedLocks[index].data;
      if (current.exists && Object.entries(expected).some(([field, value]) =>
        current.get(field) !== value)) {
        throw new Error(`Existing identity lock ${current.ref.path} conflicts with business data.`);
      }
    }

    const writeCount = shop.employeeKeys.size +
      shop.products.length * 2 + 2;
    if (writeCount > 500) {
      throw new Error(`Shop ${shopId} exceeds the atomic metadata batch limit.`);
    }
    const batch = db.batch();
    for (const [key, identity] of shop.employeeKeys) {
      batch.set(
        db.collection("shops").doc(shopId)
          .collection("employee_identity_keys").doc(key),
        {
          shopId,
          ownerUid: identity.ownerUid,
          employeeId: identity.employeeId,
          kind: identity.kind,
          value: identity.value,
        },
      );
    }
    for (const { snapshot, identityKey } of shop.products) {
      batch.set(snapshot.ref, { identityKey }, { merge: true });
      batch.set(
        db.collection("shops").doc(shopId)
          .collection("product_identity_keys").doc(identityKey),
        { shopId, identityKey, productId: snapshot.id },
      );
    }
    batch.set(
      db.collection("shops").doc(shopId).collection("usage_counters").doc("employees"),
      {
        shopId,
        schemaVersion: 1,
        employeeCount: shop.employees.length,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    batch.set(
      db.collection("shops").doc(shopId).collection("usage_counters").doc("products"),
      {
        shopId,
        schemaVersion: 1,
        productCount: shop.products.length,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    batches.push(batch);
  }

  for (const batch of batches) await batch.commit();
  return {
    shops: shops.size,
    employees: employeeSnapshots.size,
    products: productSnapshots.size,
  };
}

async function main() {
  const projectId = process.env.GCLOUD_PROJECT || process.env.GOOGLE_CLOUD_PROJECT;
  if (projectId !== "demo-tgsoft" || !process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error("Metadata initialization is restricted to the demo-tgsoft Firestore Emulator.");
  }
  const admin = require("firebase-admin");
  const app = admin.initializeApp({ projectId });
  try {
    const report = await initializeFirestoreMetadata({
      db: require("firebase-admin/firestore").getFirestore(app),
    });
    console.log(JSON.stringify(report, null, 2));
  } finally {
    await app.delete();
  }
}

if (require.main === module) {
  main().catch((error) => {
    console.error("Firestore metadata initialization failed.", error);
    process.exitCode = 1;
  });
}

module.exports = { initializeFirestoreMetadata };
