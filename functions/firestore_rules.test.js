const fs = require("node:fs");
const path = require("node:path");
const {
  after,
  before,
  beforeEach,
  test,
} = require("node:test");
const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require("@firebase/rules-unit-testing");
const {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  runTransaction,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  where,
  writeBatch,
} = require("firebase/firestore");

let testEnvironment;

before(async () => {
  testEnvironment = await initializeTestEnvironment({
    projectId: "demo-tgsoft",
    firestore: {
      rules: fs.readFileSync(
        path.join(__dirname, "..", "firestore.rules"),
        "utf8",
      ),
    },
  });
});

after(async () => {
  await testEnvironment.cleanup();
});

beforeEach(async () => {
  await testEnvironment.clearFirestore();
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, "business_owners/owner-a"), { shopId: "shop-a" });
    await setDoc(doc(db, "business_owners/owner-b"), { shopId: "shop-b" });
    await setDoc(doc(db, "admins/assigned-admin"), { shopId: "shop-a" });
  });
});

test("owner can query employees while direct employee writes are denied", async () => {
  const db = testEnvironment.authenticatedContext("owner-a").firestore();
  const employee = {
    shopId: "shop-a",
    adminId: "owner-a",
    name: "Test Employee",
    attendancePin: "007",
  };

  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, "employees/employee-a"), employee);
    await setDoc(doc(adminDb, "employees/employee-b"), {
      ...employee,
      name: "Second Employee",
      attendancePin: "123",
    });
  });
  await assertFails(
    setDoc(doc(db, "employees/client-write"), {
      ...employee,
      name: "Client Write",
      attendancePin: "999",
    }),
  );
  const matchingEmployees = query(
    collection(db, "employees"),
    where("shopId", "==", "shop-a"),
    where("adminId", "==", "owner-a"),
    where("attendancePin", "==", "007"),
  );
  const result = await assertSucceeds(getDocs(matchingEmployees));
  if (
    result.size !== 1 ||
    result.docs[0].id !== "employee-a" ||
    result.docs[0].data().name !== "Test Employee"
  ) {
    throw new Error("Expected the matching employee PIN to identify its employee.");
  }
  const incorrectPinResult = await assertSucceeds(
    getDocs(
      query(
        collection(db, "employees"),
        where("shopId", "==", "shop-a"),
        where("adminId", "==", "owner-a"),
        where("attendancePin", "==", "999"),
      ),
    ),
  );
  if (incorrectPinResult.size !== 0) {
    throw new Error("An incorrect employee PIN must not match an employee.");
  }
  const secondEmployeeResult = await assertSucceeds(
    getDocs(
      query(
        collection(db, "employees"),
        where("shopId", "==", "shop-a"),
        where("adminId", "==", "owner-a"),
        where("attendancePin", "==", "123"),
      ),
    ),
  );
  if (
    secondEmployeeResult.size !== 1 ||
    secondEmployeeResult.docs[0].id !== "employee-b"
  ) {
    throw new Error("Employee PINs must resolve independently.");
  }

  const unscopedQuery = query(
    collection(db, "employees"),
    where("shopId", "==", "shop-a"),
  );
  await assertFails(getDocs(unscopedQuery));

  const pinQueryWithoutOwnerFilter = query(
    collection(db, "employees"),
    where("shopId", "==", "shop-a"),
    where("attendancePin", "==", "007"),
  );
  await assertFails(getDocs(pinQueryWithoutOwnerFilter));
});

test("other businesses and assigned admins cannot create employee records", async () => {
  const otherOwnerDb = testEnvironment.authenticatedContext("owner-b").firestore();
  await assertFails(
    setDoc(doc(otherOwnerDb, "employees/cross-shop"), {
      shopId: "shop-a",
      adminId: "owner-b",
      name: "Cross Shop",
    }),
  );

  const adminDb = testEnvironment
    .authenticatedContext("assigned-admin")
    .firestore();
  await assertFails(
    setDoc(doc(adminDb, "employees/admin-created"), {
      shopId: "shop-a",
      adminId: "assigned-admin",
      name: "Admin Created",
    }),
  );
});

test("attendance sessions are shop-scoped and require paired check-in/out writes", async () => {
  const ownerDb = testEnvironment.authenticatedContext("owner-a").firestore();
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "employees/attendance-employee"), {
      shopId: "shop-a",
      adminId: "owner-a",
      name: "Attendance Employee",
      attendancePin: "007",
    });
  });

  const checkInAt = Timestamp.fromDate(new Date());
  const recordReference = doc(ownerDb, "attendance_records/attendance-1");
  const activeReference = doc(ownerDb, "attendance_active/attendance-employee");
  await assertSucceeds(getDoc(activeReference));
  const session = {
    employeeId: "attendance-employee",
    employeeName: "Attendance Employee",
    shopId: "shop-a",
    adminId: "owner-a",
    dateKey: "2026-11-17",
    checkInAt,
    checkOutAt: null,
    durationSeconds: 0,
    status: "active",
    createdAt: checkInAt,
    updatedAt: checkInAt,
  };
  await assertFails(setDoc(recordReference, session));
  await assertSucceeds(
    runTransaction(ownerDb, async (transaction) => {
      transaction.set(recordReference, session);
      transaction.set(activeReference, {
        employeeId: "attendance-employee",
        shopId: "shop-a",
        adminId: "owner-a",
        attendanceId: "attendance-1",
        createdAt: checkInAt,
      });
    }),
  );

  const checkoutAt = Timestamp.fromDate(
    new Date(checkInAt.toDate().getTime() + 60 * 60 * 1000),
  );
  await assertFails(
    updateDoc(recordReference, {
      checkOutAt: checkoutAt,
      durationSeconds: 3600,
      status: "checkedOut",
      updatedAt: checkoutAt,
    }),
  );
  await assertSucceeds(
    runTransaction(ownerDb, async (transaction) => {
      const current = await transaction.get(recordReference);
      await transaction.get(activeReference);
      transaction.update(recordReference, {
        checkOutAt: checkoutAt,
        durationSeconds: 3600,
        status: "checkedOut",
        updatedAt: checkoutAt,
      });
      transaction.delete(activeReference);
      if (!current.exists) throw new Error("Attendance record was not created.");
    }),
  );
  await assertSucceeds(getDoc(recordReference));
  await assertSucceeds(
    getDocs(
      query(
        collection(ownerDb, "attendance_records"),
        where("employeeId", "==", "attendance-employee"),
        where("shopId", "==", "shop-a"),
        where("adminId", "==", "owner-a"),
      ),
    ),
  );
  await assertSucceeds(getDoc(activeReference));

  const otherOwnerDb = testEnvironment.authenticatedContext("owner-b").firestore();
  await assertFails(getDoc(doc(otherOwnerDb, "attendance_records/attendance-1")));
  await assertFails(getDoc(doc(otherOwnerDb, "attendance_active/attendance-employee")));
});

test("product identity locks prevent duplicate writes but remain shop-scoped", async () => {
  const ownerADb = testEnvironment.authenticatedContext("owner-a").firestore();
  const product = {
    id: "product-a",
    shopId: "shop-a",
    name: "Sample Item",
    code: "SKU-1",
    identityKey: "a".repeat(64),
  };
  const identityPath = `shops/shop-a/product_identity_keys/${product.identityKey}`;

  await assertSucceeds(getDoc(doc(ownerADb, identityPath)));
  await assertFails(getDoc(doc(ownerADb, `products/${product.id}`)));
  await assertFails(
    runTransaction(ownerADb, async (transaction) => {
      transaction.set(doc(ownerADb, identityPath), {
        shopId: "shop-a",
        identityKey: product.identityKey,
        productId: product.id,
      });
      transaction.set(doc(ownerADb, `products/${product.id}`), product);
    }),
  );

  await assertFails(
    runTransaction(ownerADb, async (transaction) => {
      transaction.set(doc(ownerADb, identityPath), {
        shopId: "shop-a",
        identityKey: product.identityKey,
        productId: "product-a-duplicate",
      });
      transaction.set(doc(ownerADb, "products/product-a-duplicate"), {
        ...product,
        id: "product-a-duplicate",
      });
    }),
  );

  const ownerBDb = testEnvironment.authenticatedContext("owner-b").firestore();
  const crossShopProduct = {
    ...product,
    id: "product-cross-shop",
    identityKey: "f".repeat(64),
  };
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    await setDoc(
      doc(
        context.firestore(),
        `shops/shop-a/product_identity_keys/${crossShopProduct.identityKey}`,
      ),
      {
        shopId: "shop-a",
        identityKey: crossShopProduct.identityKey,
        productId: crossShopProduct.id,
      },
    );
  });
  await assertFails(
    setDoc(
      doc(ownerBDb, `products/${crossShopProduct.id}`),
      crossShopProduct,
    ),
  );
  const ownerAProducts = await assertSucceeds(
    getDocs(
      query(collection(ownerADb, "products"), where("shopId", "==", "shop-a")),
    ),
  );
  if (ownerAProducts.size !== 0) {
    throw new Error("Direct product writes must not create products.");
  }

  const otherShopProduct = {
    ...product,
    id: "product-b",
    shopId: "shop-b",
    identityKey: "b".repeat(64),
  };
  await assertFails(
    runTransaction(ownerBDb, async (transaction) => {
      transaction.set(
        doc(
          ownerBDb,
          `shops/shop-b/product_identity_keys/${otherShopProduct.identityKey}`,
        ),
        {
          shopId: "shop-b",
          identityKey: otherShopProduct.identityKey,
          productId: otherShopProduct.id,
        },
      );
      transaction.set(
        doc(ownerBDb, `products/${otherShopProduct.id}`),
        otherShopProduct,
      );
    }),
  );
});

test("business owners can create products even if also assigned as admins", async () => {
  const ownerDb = testEnvironment.authenticatedContext("owner-a").firestore();
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "admins/owner-a"), {
      shopId: "shop-b",
    });
  });

  const product = {
    id: "dual-role-product",
    shopId: "shop-a",
    name: "Dual Role Product",
    code: "DUAL-1",
    identityKey: "d".repeat(64),
  };
  await assertFails(
    runTransaction(ownerDb, async (transaction) => {
      transaction.set(
        doc(
          ownerDb,
          `shops/shop-a/product_identity_keys/${product.identityKey}`,
        ),
        {
          shopId: "shop-a",
          identityKey: product.identityKey,
          productId: product.id,
        },
      );
      transaction.set(doc(ownerDb, `products/${product.id}`), product);
    }),
  );

  const anotherShopProduct = {
    ...product,
    id: "cross-shop-product",
    shopId: "shop-b",
    identityKey: "e".repeat(64),
  };
  await assertFails(
    runTransaction(ownerDb, async (transaction) => {
      transaction.set(
        doc(
          ownerDb,
          `shops/shop-b/product_identity_keys/${anotherShopProduct.identityKey}`,
        ),
        {
          shopId: "shop-b",
          identityKey: anotherShopProduct.identityKey,
          productId: anotherShopProduct.id,
        },
      );
      transaction.set(
        doc(ownerDb, `products/${anotherShopProduct.id}`),
        anotherShopProduct,
      );
    }),
  );
});

test("client deletes are denied and invoice history remains", async () => {
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, "employees/employee-to-delete"), {
      shopId: "shop-a",
      adminId: "owner-a",
      name: "Historical Employee",
    });
    await setDoc(doc(db, "invoices/invoice-with-employee"), {
      shopId: "shop-a",
      employeeId: "employee-to-delete",
      employeeName: "Historical Employee",
    });
  });

  const otherOwnerDb = testEnvironment.authenticatedContext("owner-b").firestore();
  await assertFails(deleteDoc(doc(otherOwnerDb, "employees/employee-to-delete")));
  const assignedAdminDb = testEnvironment
    .authenticatedContext("assigned-admin")
    .firestore();
  await assertFails(
    deleteDoc(doc(assignedAdminDb, "employees/employee-to-delete")),
  );

  const ownerDb = testEnvironment.authenticatedContext("owner-a").firestore();
  await assertFails(deleteDoc(doc(ownerDb, "employees/employee-to-delete")));
  const retainedInvoice = await assertSucceeds(
    getDoc(doc(ownerDb, "invoices/invoice-with-employee")),
  );
  if (retainedInvoice.data()?.employeeName !== "Historical Employee") {
    throw new Error("Employee deletion must preserve invoice history.");
  }
});

test("employee usage counters are inaccessible to client applications", async () => {
  const ownerDb = testEnvironment.authenticatedContext("owner-a").firestore();
  const counter = doc(ownerDb, "employee_usage_counters/shop-a");

  await assertFails(getDoc(counter));
  await assertFails(setDoc(counter, {
    shopId: "shop-a",
    employeeCount: 0,
    schemaVersion: 1,
  }));
});

test("legacy products can acquire identity locks but cannot bypass archive deletion", async () => {
  const db = testEnvironment.authenticatedContext("owner-a").firestore();
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "products/legacy-product"), {
      id: "legacy-product",
      shopId: "shop-a",
      name: "Legacy Product",
      code: "LEGACY-1",
    });
  });

  const identityKey = "c".repeat(64);
  const identityReference = doc(
    db,
    `shops/shop-a/product_identity_keys/${identityKey}`,
  );
  const productReference = doc(db, "products/legacy-product");
  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      transaction.set(identityReference, {
        shopId: "shop-a",
        identityKey,
        productId: "legacy-product",
      });
      transaction.update(productReference, { identityKey });
    }),
  );

  await assertFails(
    runTransaction(db, async (transaction) => {
      transaction.delete(productReference);
      transaction.delete(identityReference);
    }),
  );
});

test("owners can create products only with a valid plan, counter, and unique identity", async () => {
  const db = testEnvironment.authenticatedContext("owner-a").firestore();
  const expiresAt = Timestamp.fromDate(new Date(Date.now() + 60_000));
  const identityKey = "d".repeat(64);
  const productId = "direct-product";
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, "subscriptions/owner-a"), {
      ownerUid: "owner-a",
      shopId: "shop-a",
      planId: "plan-1",
      status: "active",
      expiresAt,
    });
    await setDoc(doc(adminDb, "super_admin_subscription_plans/plan-1"), {
      active: true,
      limits: { products: 5 },
    });
    await setDoc(doc(adminDb, "shops/shop-a/usage_counters/products"), {
      shopId: "shop-a",
      schemaVersion: 1,
      productCount: 0,
    });
  });

  const product = {
    id: productId,
    name: "Direct product",
    code: "DP-1",
    category: "General",
    subcategory: "",
    brand: "",
    description: "",
    costPrice: 1,
    sellingPrice: 2,
    quantity: 3,
    lowStockLimit: 5,
    createdAt: new Date().toISOString(),
    hsnCode: "",
    trackBatch: false,
    batchNumber: null,
    expiryDate: null,
    imagePath: null,
    maxDiscount: 0,
    shopId: "shop-a",
    identityKey,
  };
  await assertFails(getDoc(doc(db, `products/${productId}`)));
  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      await Promise.all([
        transaction.get(doc(db, "shops/shop-a/usage_counters/products")),
        transaction.get(
          doc(db, `shops/shop-a/product_identity_keys/${identityKey}`),
        ),
      ]);
      transaction.set(doc(db, `products/${productId}`), product);
      transaction.set(
        doc(db, `shops/shop-a/product_identity_keys/${identityKey}`),
        { shopId: "shop-a", identityKey, productId },
      );
      transaction.update(doc(db, "shops/shop-a/usage_counters/products"), {
        productCount: 1,
        lastMutation: "product_create",
        lastMutationId: productId,
        updatedAt: serverTimestamp(),
      });
    }),
  );
  await assertFails(
    setDoc(doc(db, "products/another-product"), {
      ...product,
      id: "another-product",
      identityKey: "e".repeat(64),
    }),
  );
  await assertFails(
    runTransaction(db, async (transaction) => {
      transaction.set(doc(db, "products/duplicate-identity"), {
        ...product,
        id: "duplicate-identity",
      });
      transaction.set(
        doc(db, `shops/shop-a/product_identity_keys/${identityKey}`),
        { shopId: "shop-a", identityKey, productId: "duplicate-identity" },
      );
      transaction.update(doc(db, "shops/shop-a/usage_counters/products"), {
        productCount: 2,
        lastMutation: "product_create",
        lastMutationId: "duplicate-identity",
      });
    }),
  );
});

test("owner product removal archives data and decrements only the matching shop counter", async () => {
  const db = testEnvironment.authenticatedContext("owner-a").firestore();
  const productId = "archived-product";
  const identityKey = "f".repeat(64);
  const product = {
    id: productId,
    name: "Archived product",
    code: "AP-1",
    shopId: "shop-a",
    identityKey,
  };
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, `products/${productId}`), product);
    await setDoc(
      doc(adminDb, `shops/shop-a/product_identity_keys/${identityKey}`),
      { shopId: "shop-a", identityKey, productId },
    );
    await setDoc(doc(adminDb, "shops/shop-a/usage_counters/products"), {
      shopId: "shop-a",
      schemaVersion: 1,
      productCount: 1,
    });
    await setDoc(doc(adminDb, "subscriptions/owner-a"), {
      ownerUid: "owner-a",
      shopId: "shop-a",
      planId: "plan-product-delete",
      status: "active",
      expiresAt: Timestamp.fromDate(new Date(Date.now() + 60_000)),
    });
    await setDoc(doc(adminDb, "super_admin_subscription_plans/plan-product-delete"), {
      active: true,
      limits: { products: 10 },
    });
    await setDoc(doc(adminDb, "shops/shop-b/usage_counters/products"), {
      shopId: "shop-b",
      schemaVersion: 1,
      productCount: 4,
    });
  });

  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      const productReference = doc(db, `products/${productId}`);
      const counterReference = doc(db, "shops/shop-a/usage_counters/products");
      const identityReference = doc(
        db,
        `shops/shop-a/product_identity_keys/${identityKey}`,
      );
      await Promise.all([
        transaction.get(productReference),
        transaction.get(counterReference),
        transaction.get(identityReference),
      ]);
      transaction.set(
        doc(
          db,
          `subscription_resource_archives/shop-a-product-${productId}`,
        ),
        {
          shopId: "shop-a",
          resourceType: "product",
          resourceId: productId,
          data: product,
          deletedAt: serverTimestamp(),
        },
      );
      transaction.delete(productReference);
      transaction.delete(identityReference);
      transaction.update(counterReference, {
        productCount: 0,
        lastMutation: "product_delete",
        lastMutationId: productId,
        updatedAt: serverTimestamp(),
      });
    }),
  );
  let otherShopCounter;
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    otherShopCounter = await getDoc(
      doc(context.firestore(), "shops/shop-b/usage_counters/products"),
    );
  });
  if (otherShopCounter?.data()?.productCount !== 4) {
    throw new Error("Removing a product must not affect another shop counter.");
  }
});

test("owner invoice creation requires an active assigned plan", async () => {
  const db = testEnvironment.authenticatedContext("owner-a").firestore();
  const expiresAt = Timestamp.fromDate(new Date(Date.now() + 60_000));
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, "business_owners/owner-a"), {
      uid: "owner-a",
      shopId: "shop-a",
      accountStatus: "active",
    });
    await setDoc(doc(adminDb, "subscriptions/owner-a"), {
      ownerUid: "owner-a",
      shopId: "shop-a",
      planId: "plan-inactive",
      status: "active",
      expiresAt,
    });
    await setDoc(doc(adminDb, "super_admin_subscription_plans/plan-inactive"), {
      active: false,
      limits: { monthlyInvoices: 10 },
    });
    await setDoc(doc(adminDb, "shops/shop-a/usage_counters/invoices"), {
      shopId: "shop-a",
      schemaVersion: 1,
      invoiceYear: new Date().getUTCFullYear(),
      invoiceMonth: new Date().getUTCMonth() + 1,
      monthlyInvoiceCount: 0,
      invoiceNumberSequence: 0,
    });
    await setDoc(doc(adminDb, "products/product-a"), {
      id: "product-a",
      shopId: "shop-a",
      name: "Product A",
      quantity: 3,
      sellingPrice: 10,
    });
  });

  await assertFails(
    runTransaction(db, async (transaction) => {
      const invoiceId = "inactive-plan-invoice";
      const mutationId = `sales-create-${invoiceId}`;
      transaction.update(doc(db, "products/product-a"), {
        quantity: 2,
        stockMutationId: mutationId,
      });
      transaction.set(doc(db, `invoices/${invoiceId}`), {
        id: invoiceId,
        shopId: "shop-a",
        invoiceNumber: "11-2026-00001",
        items: [{ productId: "product-a", quantity: 1 }],
      });
      transaction.set(doc(db, "shops/shop-a/invoice_identity_keys/11-2026-00001"), {
        shopId: "shop-a",
        invoiceId,
        invoiceNumber: "11-2026-00001",
      });
      transaction.set(doc(db, `shops/shop-a/inventory_mutations/${mutationId}`), {
        shopId: "shop-a",
        resourceType: "sales",
        resourceId: invoiceId,
        status: "applied",
        items: [{ productId: "product-a", previousQuantity: 3, nextQuantity: 2 }],
      });
      transaction.update(doc(db, "shops/shop-a/usage_counters/invoices"), {
        monthlyInvoiceCount: 1,
        invoiceNumberSequence: 1,
        updatedAt: serverTimestamp(),
      });
    }),
  );
});

test("owner employee create enforces identity and subscription limits, then deletes atomically", async () => {
  const db = testEnvironment.authenticatedContext("owner-a").firestore();
  const expiresAt = Timestamp.fromDate(new Date(Date.now() + 60_000));
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, "subscriptions/owner-a"), {
      ownerUid: "owner-a",
      shopId: "shop-a",
      planId: "plan-1",
      status: "active",
      expiresAt,
    });
    await setDoc(doc(adminDb, "super_admin_subscription_plans/plan-1"), {
      active: true,
      name: "Basic Plan",
      limits: { employees: 5 },
    });
    await setDoc(doc(adminDb, "shops/shop-a/usage_counters/employees"), {
      shopId: "shop-a",
      schemaVersion: 1,
      employeeCount: 0,
    });
  });

  const employee = {
    name: "Test Employee",
    phone: "123-456-7890",
    email: "employee@example.test",
    designation: "Cashier",
    address: "",
    attendancePin: "007",
    shopId: "shop-a",
    adminId: "owner-a",
    createdAt: new Date().toISOString(),
    phoneNormalized: "1234567890",
  };
  const employeeId = "direct-employee";
  const employeeReference = doc(db, `employees/${employeeId}`);
  const pinReference = doc(
    db,
    "shops/shop-a/employee_identity_keys/pin-007",
  );
  const phoneReference = doc(
    db,
    "shops/shop-a/employee_identity_keys/phone-1234567890",
  );
  const counterReference = doc(db, "shops/shop-a/usage_counters/employees");

  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      await Promise.all([
        transaction.get(counterReference),
        transaction.get(pinReference),
        transaction.get(phoneReference),
      ]);
      transaction.set(employeeReference, employee);
      transaction.set(pinReference, {
        shopId: "shop-a",
        ownerUid: "owner-a",
        employeeId,
        kind: "pin",
        value: "007",
      });
      transaction.set(phoneReference, {
        shopId: "shop-a",
        ownerUid: "owner-a",
        employeeId,
        kind: "phone",
        value: "1234567890",
      });
      transaction.update(counterReference, {
        employeeCount: 1,
        lastMutation: "employee_create",
        lastMutationId: employeeId,
        updatedAt: serverTimestamp(),
      });
    }),
  );

  await assertFails(
    runTransaction(db, async (transaction) => {
      transaction.set(doc(db, "employees/duplicate-pin"), {
        ...employee,
        attendancePin: "007",
        phoneNormalized: "9999999999",
      });
      transaction.set(
        doc(db, "shops/shop-a/employee_identity_keys/pin-007"),
        {
          shopId: "shop-a",
          ownerUid: "owner-a",
          employeeId: "duplicate-pin",
          kind: "pin",
          value: "007",
        },
      );
      transaction.set(
        doc(db, "shops/shop-a/employee_identity_keys/phone-9999999999"),
        {
          shopId: "shop-a",
          ownerUid: "owner-a",
          employeeId: "duplicate-pin",
          kind: "phone",
          value: "9999999999",
        },
      );
      transaction.update(counterReference, {
        employeeCount: 2,
        lastMutation: "employee_create",
        lastMutationId: "duplicate-pin",
      });
    }),
  );

  const secondEmployeeId = "direct-employee-two";
  const secondEmployee = {
    ...employee,
    name: "Second Employee",
    attendancePin: "008",
    phone: "987-654-3210",
    phoneNormalized: "9876543210",
  };
  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      const secondPinReference = doc(
        db,
        "shops/shop-a/employee_identity_keys/pin-008",
      );
      const secondPhoneReference = doc(
        db,
        "shops/shop-a/employee_identity_keys/phone-9876543210",
      );
      await Promise.all([
        transaction.get(counterReference),
        transaction.get(secondPinReference),
        transaction.get(secondPhoneReference),
      ]);
      transaction.set(doc(db, `employees/${secondEmployeeId}`), secondEmployee);
      transaction.set(secondPinReference, {
        shopId: "shop-a",
        ownerUid: "owner-a",
        employeeId: secondEmployeeId,
        kind: "pin",
        value: "008",
      });
      transaction.set(secondPhoneReference, {
        shopId: "shop-a",
        ownerUid: "owner-a",
        employeeId: secondEmployeeId,
        kind: "phone",
        value: "9876543210",
      });
      transaction.update(counterReference, {
        employeeCount: 2,
        lastMutation: "employee_create",
        lastMutationId: secondEmployeeId,
        updatedAt: serverTimestamp(),
      });
    }),
  );

  await assertFails(
    runTransaction(db, async (transaction) => {
      transaction.set(doc(db, "employees/basic-plan-third"), {
        ...employee,
        attendancePin: "009",
        phoneNormalized: "2222222222",
      });
      transaction.set(
        doc(db, "shops/shop-a/employee_identity_keys/pin-009"),
        {
          shopId: "shop-a",
          ownerUid: "owner-a",
          employeeId: "basic-plan-third",
          kind: "pin",
          value: "009",
        },
      );
      transaction.set(
        doc(db, "shops/shop-a/employee_identity_keys/phone-2222222222"),
        {
          shopId: "shop-a",
          ownerUid: "owner-a",
          employeeId: "basic-plan-third",
          kind: "phone",
          value: "2222222222",
        },
      );
      transaction.update(counterReference, {
        employeeCount: 3,
        lastMutation: "employee_create",
        lastMutationId: "basic-plan-third",
      });
    }),
  );

  await assertFails(
    runTransaction(db, async (transaction) => {
      transaction.set(doc(db, "employees/duplicate-phone"), {
        ...employee,
        attendancePin: "008",
      });
      transaction.set(
        doc(db, "shops/shop-a/employee_identity_keys/pin-008"),
        {
          shopId: "shop-a",
          ownerUid: "owner-a",
          employeeId: "duplicate-phone",
          kind: "pin",
          value: "008",
        },
      );
      transaction.set(
        doc(db, "shops/shop-a/employee_identity_keys/phone-1234567890"),
        {
          shopId: "shop-a",
          ownerUid: "owner-a",
          employeeId: "duplicate-phone",
          kind: "phone",
          value: "1234567890",
        },
      );
      transaction.update(counterReference, {
        employeeCount: 3,
        lastMutation: "employee_create",
        lastMutationId: "duplicate-phone",
      });
    }),
  );

  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    await updateDoc(
      doc(context.firestore(), "super_admin_subscription_plans/plan-1"),
      { "limits.employees": 1 },
    );
  });
  await assertFails(
    runTransaction(db, async (transaction) => {
      transaction.set(doc(db, "employees/over-limit"), {
        ...employee,
        attendancePin: "009",
        phoneNormalized: "2222222222",
      });
      transaction.set(
        doc(db, "shops/shop-a/employee_identity_keys/pin-009"),
        {
          shopId: "shop-a",
          ownerUid: "owner-a",
          employeeId: "over-limit",
          kind: "pin",
          value: "009",
        },
      );
      transaction.set(
        doc(db, "shops/shop-a/employee_identity_keys/phone-2222222222"),
        {
          shopId: "shop-a",
          ownerUid: "owner-a",
          employeeId: "over-limit",
          kind: "phone",
          value: "2222222222",
        },
      );
      transaction.update(counterReference, {
        employeeCount: 2,
        lastMutation: "employee_create",
        lastMutationId: "over-limit",
      });
    }),
  );

  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      await Promise.all([
        transaction.get(employeeReference),
        transaction.get(counterReference),
        transaction.get(pinReference),
        transaction.get(phoneReference),
      ]);
      transaction.delete(employeeReference);
      transaction.delete(pinReference);
      transaction.delete(phoneReference);
      transaction.update(counterReference, {
        employeeCount: 1,
        lastMutation: "employee_delete",
        lastMutationId: employeeId,
        updatedAt: serverTimestamp(),
      });
    }),
  );
});

test("owner can create and delete sales invoices atomically with stock restoration", async () => {
  const db = testEnvironment.authenticatedContext("owner-a").firestore();
  const expiresAt = Timestamp.fromDate(new Date(Date.now() + 60_000));
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, "business_owners/owner-a"), {
      uid: "owner-a",
      shopId: "shop-a",
      accountStatus: "active",
    });
    await setDoc(doc(adminDb, "subscriptions/owner-a"), {
      ownerUid: "owner-a",
      shopId: "shop-a",
      planId: "plan-1",
      status: "active",
      expiresAt,
    });
    await setDoc(doc(adminDb, "super_admin_subscription_plans/plan-1"), {
      active: true,
      limits: { monthlyInvoices: 100 },
    });
    await setDoc(doc(adminDb, "shops/shop-a/usage_counters/invoices"), {
      shopId: "shop-a",
      schemaVersion: 1,
      invoiceYear: new Date().getUTCFullYear(),
      invoiceMonth: new Date().getUTCMonth() + 1,
      monthlyInvoiceCount: 0,
      invoiceNumberSequence: 0,
    });
    await setDoc(doc(adminDb, "products/product-a"), {
      id: "product-a",
      shopId: "shop-a",
      name: "Product A",
      quantity: 5,
      sellingPrice: 10,
    });
  });

  const invoiceId = "sales-direct-1";
  const invoiceRef = doc(db, `invoices/${invoiceId}`);
  const productRef = doc(db, "products/product-a");
  const counterRef = doc(db, "shops/shop-a/usage_counters/invoices");
  const mutationRef = doc(
    db,
    `shops/shop-a/inventory_mutations/sales-create-${invoiceId}`,
  );
  const invoiceData = {
    id: invoiceId,
    shopId: "shop-a",
    invoiceNumber: "2026-2027/00001",
    items: [{ productId: "product-a", quantity: 2 }],
    grandTotal: 20,
  };
  await assertFails(
    setDoc(doc(db, "invoices/sales-without-atomic-mutations"), {
      id: "sales-without-atomic-mutations",
      shopId: "shop-a",
      invoiceNumber: "11-2026-00000",
      items: [{ productId: "product-a", quantity: 1 }],
    }),
  );
  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      transaction.update(productRef, {
        quantity: 3,
        stockMutationId: mutationRef.id,
      });
      transaction.set(mutationRef, {
        shopId: "shop-a",
        mutationType: "create",
        resourceType: "sales",
        resourceId: invoiceId,
        status: "applied",
        items: [{ productId: "product-a", previousQuantity: 5, nextQuantity: 3 }],
      });
    }),
  );
  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      transaction.set(invoiceRef, invoiceData);
      transaction.set(
        doc(db, "shops/shop-a/invoice_identity_keys/2026-2027_00001"),
        {
          shopId: "shop-a",
          invoiceId,
          invoiceNumber: "2026-2027/00001",
        },
      );
      transaction.update(counterRef, {
        monthlyInvoiceCount: 1,
        invoiceNumberSequence: 1,
        updatedAt: serverTimestamp(),
      });
    }),
  );

  const otherOwnerDb = testEnvironment.authenticatedContext("owner-b").firestore();
  await assertFails(deleteDoc(doc(otherOwnerDb, `invoices/${invoiceId}`)));

  await assertFails(
    runTransaction(db, async (transaction) => {
      transaction.update(productRef, {
        quantity: -1,
        stockMutationId: "missing-mutation",
      });
      transaction.set(doc(db, "invoices/invalid-cross-owner"), {
        id: "invalid-cross-owner",
        shopId: "shop-b",
        invoiceNumber: "11-2026-00002",
        items: [{ productId: "product-a", quantity: 1 }],
      });
    }),
  );

  const deleteMutationRef = doc(
    db,
    `shops/shop-a/inventory_mutations/delete-invoices-${invoiceId}`,
  );
  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      transaction.update(productRef, {
        quantity: 5,
        stockMutationId: deleteMutationRef.id,
      });
      transaction.set(
        doc(
          db,
          `subscription_resource_archives/shop-a-invoice-${invoiceId}`,
        ),
        {
          shopId: "shop-a",
          resourceType: "invoice",
          resourceId: invoiceId,
          data: invoiceData,
        },
      );
      transaction.set(deleteMutationRef, {
        shopId: "shop-a",
        mutationType: "delete",
        resourceType: "invoices",
        resourceId: invoiceId,
        status: "applied",
        items: [{ productId: "product-a", previousQuantity: 3, nextQuantity: 5 }],
      });
      transaction.delete(invoiceRef);
      transaction.update(counterRef, {
        monthlyInvoiceCount: 0,
        updatedAt: serverTimestamp(),
      });
    }),
  );
});

test("purchase create, delete, and update reconcile stock within owner transactions", async () => {
  const db = testEnvironment.authenticatedContext("owner-a").firestore();
  const expiresAt = Timestamp.fromDate(new Date(Date.now() + 60_000));
  await testEnvironment.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, "business_owners/owner-a"), {
      uid: "owner-a",
      shopId: "shop-a",
      accountStatus: "active",
    });
    await setDoc(doc(adminDb, "subscriptions/owner-a"), {
      ownerUid: "owner-a",
      shopId: "shop-a",
      planId: "plan-1",
      status: "active",
      expiresAt,
    });
    await setDoc(doc(adminDb, "super_admin_subscription_plans/plan-1"), {
      active: true,
      limits: { monthlyInvoices: 100 },
    });
    await setDoc(doc(adminDb, "shops/shop-a/usage_counters/invoices"), {
      shopId: "shop-a",
      schemaVersion: 1,
      invoiceYear: new Date().getUTCFullYear(),
      invoiceMonth: new Date().getUTCMonth() + 1,
      monthlyInvoiceCount: 0,
      invoiceNumberSequence: 0,
    });
    await setDoc(doc(adminDb, "products/product-a"), {
      id: "product-a",
      shopId: "shop-a",
      name: "Product A",
      quantity: 5,
    });
  });

  const purchaseId = "purchase-direct-1";
  const purchaseRef = doc(db, `purchase_invoices/${purchaseId}`);
  const productRef = doc(db, "products/product-a");
  const counterRef = doc(db, "shops/shop-a/usage_counters/invoices");
  const createMutation = doc(
    db,
    `shops/shop-a/inventory_mutations/purchase-create-${purchaseId}`,
  );
  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      transaction.set(purchaseRef, {
        id: purchaseId,
        shopId: "shop-a",
        invoiceNumber: "PI-1",
        items: [{ productId: "product-a", quantity: 3 }],
      });
      transaction.update(productRef, {
        quantity: 8,
        stockMutationId: createMutation.id,
      });
      transaction.set(createMutation, {
        shopId: "shop-a",
        mutationType: "create",
        resourceType: "purchase",
        resourceId: purchaseId,
        status: "applied",
        items: [{ productId: "product-a", previousQuantity: 5, nextQuantity: 8 }],
      });
      transaction.update(counterRef, {
        monthlyInvoiceCount: 1,
        updatedAt: serverTimestamp(),
      });
    }),
  );

  const updateMutation = doc(
    db,
    `shops/shop-a/inventory_mutations/purchase-update-${purchaseId}`,
  );
  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      transaction.update(purchaseRef, {
        items: [{ productId: "product-a", quantity: 2 }],
      });
      transaction.update(productRef, {
        quantity: 7,
        stockMutationId: updateMutation.id,
      });
      transaction.set(updateMutation, {
        shopId: "shop-a",
        mutationType: "update",
        resourceType: "purchase",
        resourceId: purchaseId,
        payloadHash: "test-hash",
        status: "applied",
        items: [{ productId: "product-a", previousQuantity: 8, nextQuantity: 7 }],
      });
    }),
  );

  const deleteMutation = doc(
    db,
    `shops/shop-a/inventory_mutations/delete-purchase_invoices-${purchaseId}`,
  );
  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      transaction.update(productRef, {
        quantity: 5,
        stockMutationId: deleteMutation.id,
      });
      transaction.set(deleteMutation, {
        shopId: "shop-a",
        mutationType: "delete",
        resourceType: "purchase_invoices",
        resourceId: purchaseId,
        status: "applied",
        items: [{ productId: "product-a", previousQuantity: 7, nextQuantity: 5 }],
      });
      transaction.set(
        doc(db, `subscription_resource_archives/shop-a-invoice-${purchaseId}`),
        {
          shopId: "shop-a",
          resourceType: "purchase_invoice",
          resourceId: purchaseId,
          data: {
            id: purchaseId,
            shopId: "shop-a",
            invoiceNumber: "PI-1",
            items: [{ productId: "product-a", quantity: 2 }],
          },
        },
      );
      transaction.delete(purchaseRef);
      transaction.update(counterRef, {
        monthlyInvoiceCount: 0,
        updatedAt: serverTimestamp(),
      });
    }),
  );
});

test("Admin PIN records are owner-scoped and require recent auth to reset", async () => {
  const record = {
    version: 2,
    algorithm: "pbkdf2_hmac_sha256",
    iterations: 120000,
    salt: "a".repeat(32),
    hash: "b".repeat(64),
    updatedAt: serverTimestamp(),
  };
  const ownerDb = testEnvironment
    .authenticatedContext("owner-a", { auth_time: Math.floor(Date.now() / 1000) })
    .firestore();
  const ownerReference = doc(ownerDb, "admin_pin_secrets/owner-a");
  await assertSucceeds(setDoc(ownerReference, record));
  await assertSucceeds(getDoc(ownerReference));
  await assertFails(getDocs(collection(ownerDb, "admin_pin_secrets")));

  const otherOwnerDb = testEnvironment
    .authenticatedContext("owner-b", { auth_time: Math.floor(Date.now() / 1000) })
    .firestore();
  await assertFails(getDoc(doc(otherOwnerDb, "admin_pin_secrets/owner-a")));
  await assertFails(
    setDoc(doc(otherOwnerDb, "admin_pin_secrets/owner-a"), record),
  );

  const staleOwnerDb = testEnvironment
    .authenticatedContext("owner-a", {
      auth_time: Math.floor(Date.now() / 1000) - 600,
    })
    .firestore();
  await assertFails(
    updateDoc(doc(staleOwnerDb, "admin_pin_secrets/owner-a"), {
      ...record,
      updatedAt: serverTimestamp(),
    }),
  );
  const unchangedRecord = await assertSucceeds(getDoc(ownerReference));
  if (unchangedRecord.data()?.hash !== record.hash) {
    throw new Error("A rejected PIN reset must preserve the existing hash.");
  }
  await assertFails(getDoc(doc(ownerDb, "admin_pin_attempts/owner-a")));
});

test("new owner and default PIN record can be created atomically", async () => {
  const db = testEnvironment.authenticatedContext("new-owner").firestore();
  const batch = writeBatch(db);
  batch.set(doc(db, "business_owners/new-owner"), {
    uid: "new-owner",
    shopId: "new-owner",
    businessName: "New Business",
  });
  batch.set(doc(db, "admin_pin_secrets/new-owner"), {
    version: 2,
    algorithm: "pbkdf2_hmac_sha256",
    iterations: 120000,
    salt: "c".repeat(32),
    hash: "d".repeat(64),
    updatedAt: serverTimestamp(),
  });

  await assertSucceeds(batch.commit());
  await assertSucceeds(getDoc(doc(db, "admin_pin_secrets/new-owner")));
});
