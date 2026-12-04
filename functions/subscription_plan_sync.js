const { createHash } = require("node:crypto");
const { isDeepStrictEqual } = require("node:util");

const PLAN_COLLECTION = "super_admin_subscription_plans";
const SUBSCRIPTION_COLLECTION = "subscriptions";
const OWNER_COLLECTION = "business_owners";
const HISTORY_COLLECTION = "subscription_history";
const PAGE_SIZE = 100;
const TRANSACTION_CONCURRENCY = 20;

function isRecord(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isLimit(value) {
  return value === null ||
    (Number.isSafeInteger(value) && value >= 0);
}

function readPlanSnapshot(planId, value) {
  if (
    !/^plan-[1-3]$/.test(planId) ||
    !isRecord(value) ||
    typeof value.name !== "string" ||
    !Number.isFinite(value.priceAmount) ||
    value.priceAmount < 0 ||
    typeof value.currencyCode !== "string" ||
    !Number.isSafeInteger(value.durationDays) ||
    value.durationDays < 1 ||
    typeof value.active !== "boolean" ||
    !Array.isArray(value.features) ||
    value.features.some((feature) => typeof feature !== "string") ||
    !isRecord(value.limits) ||
    !isLimit(value.limits.employees) ||
    !isLimit(value.limits.products) ||
    !isLimit(value.limits.monthlyInvoices)
  ) {
    return null;
  }

  const storage = value.limits.storage;
  if (
    storage !== null &&
    (!isRecord(storage) ||
      typeof storage.value !== "number" ||
      !Number.isFinite(storage.value) ||
      storage.value < 0 ||
      !["MB", "GB", "TB"].includes(storage.unit))
  ) {
    return null;
  }

  return {
    id: planId,
    name: value.name,
    priceAmount: value.priceAmount,
    currencyCode: value.currencyCode,
    durationDays: value.durationDays,
    features: [...value.features],
    limits: {
      employees: value.limits.employees,
      products: value.limits.products,
      monthlyInvoices: value.limits.monthlyInvoices,
      storage: storage ? { value: storage.value, unit: storage.unit } : null,
    },
  };
}

function ownerShopId(owner, uid) {
  if (typeof owner.shopId === "string") return owner.shopId;
  if (typeof owner.businessId === "string") return owner.businessId;
  if (typeof owner.ownerId === "string") return owner.ownerId;
  return uid;
}

function historyId(ownerUid, planId, version) {
  return createHash("sha256")
    .update(`${ownerUid}\0${planId}\0${version}`)
    .digest("hex");
}

function createSubscriptionPlanSyncHandler({
  db,
  FieldValue,
  FieldPath,
}) {
  async function updateCurrentPlanState(planRef, version, revisionId, state) {
    await db.runTransaction(async (transaction) => {
      const current = await transaction.get(planRef);
      if (
        current.exists &&
        current.get("version") === version &&
        current.get("latestRevisionId") === revisionId
      ) {
        transaction.update(planRef, { subscriptionSync: state });
      }
    });
  }

  async function syncSubscription({
    subscriptionDoc,
    planId,
    planVersion,
    newPlanSnapshot,
    adminUid,
  }) {
    const subscriptionRef = subscriptionDoc.ref;
    const ownerUid = subscriptionDoc.id;
    const ownerRef = db.collection(OWNER_COLLECTION).doc(ownerUid);

    return db.runTransaction(async (transaction) => {
      const [subscriptionSnapshot, ownerSnapshot] = await Promise.all([
        transaction.get(subscriptionRef),
        transaction.get(ownerRef),
      ]);
      if (!subscriptionSnapshot.exists) return { outcome: "skipped" };
      const subscription = subscriptionSnapshot.data();
      if (subscription.planId !== planId) return { outcome: "skipped" };
      if (!ownerSnapshot.exists || !ownerSnapshot.data()) {
        return { outcome: "review", ownerUid, reason: "owner_profile_missing" };
      }

      const owner = ownerSnapshot.data();
      const ownerShop = ownerShopId(owner, ownerUid);
      if (
        (owner.uid !== undefined && owner.uid !== ownerUid) ||
        subscription.ownerUid !== ownerUid ||
        typeof ownerShop !== "string" ||
        !ownerShop.trim() ||
        subscription.shopId !== ownerShop
      ) {
        return { outcome: "review", ownerUid, reason: "owner_shop_mapping_mismatch" };
      }

      const storedVersion = subscription.planSnapshotVersion === undefined
        ? 0
        : subscription.planSnapshotVersion;
      if (!Number.isSafeInteger(storedVersion) || storedVersion < 0) {
        return { outcome: "review", ownerUid, reason: "invalid_snapshot_version" };
      }
      const oldPlanSnapshot = isRecord(subscription.planSnapshot)
        ? subscription.planSnapshot
        : null;
      if (storedVersion > planVersion) return { outcome: "current" };
      if (storedVersion === planVersion) {
        return isDeepStrictEqual(oldPlanSnapshot, newPlanSnapshot)
          ? { outcome: "current" }
          : { outcome: "review", ownerUid, reason: "snapshot_version_conflict" };
      }

      const snapshotChanged = !isDeepStrictEqual(oldPlanSnapshot, newPlanSnapshot);
      const nextHistoryId = historyId(ownerUid, planId, planVersion);
      const nextHistoryRef = db.collection(HISTORY_COLLECTION).doc(nextHistoryId);
      if (snapshotChanged) {
        const existingHistory = await transaction.get(nextHistoryRef);
        if (existingHistory.exists) {
          return {
            outcome: "review",
            ownerUid,
            reason: "snapshot_history_conflict",
          };
        }
      }

      const currentVersion = subscription.version === undefined ? 0 : subscription.version;
      if (!Number.isSafeInteger(currentVersion) || currentVersion < 0) {
        return { outcome: "review", ownerUid, reason: "invalid_subscription_version" };
      }
      const nextVersion = currentVersion + 1;
      const timestamp = new Date();
      transaction.update(subscriptionRef, {
        planSnapshot: newPlanSnapshot,
        planSnapshotVersion: planVersion,
        updatedAt: FieldValue.serverTimestamp(),
        updatedByUid: adminUid,
        version: nextVersion,
        ...(snapshotChanged ? { lastHistoryId: nextHistoryId } : {}),
      });

      if (snapshotChanged) {
        transaction.create(nextHistoryRef, {
          ownerUid,
          shopId: subscription.shopId,
          previousPlanId: subscription.planId,
          newPlanId: planId,
          previousPlanSnapshot: oldPlanSnapshot,
          newPlanSnapshot,
          previousPlanSnapshotVersion: storedVersion,
          newPlanSnapshotVersion: planVersion,
          previousExpiryDate: subscription.expiresAt ?? null,
          newExpiryDate: subscription.expiresAt ?? null,
          previousStatus: subscription.status ?? null,
          newStatus: subscription.status ?? null,
          action: "plan_configuration_updated",
          paymentReference: null,
          adminUid,
          adminEmail: null,
          timestamp,
        });
      }

      return { outcome: "updated" };
    });
  }

  async function handlePlanWrite(event) {
    const after = event.data && event.data.after;
    if (!after || !after.exists) return;
    const planId = event.params.planId;
    const plan = after.data();
    const planVersion = plan && plan.version;
    const revisionId = plan && plan.latestRevisionId;
    if (!Number.isSafeInteger(planVersion) || planVersion < 1 ||
        typeof revisionId !== "string" || !revisionId) {
      return;
    }
    const before = event.data.before;
    if (
      before &&
      before.exists &&
      before.get("version") === planVersion &&
      before.get("latestRevisionId") === revisionId
    ) {
      return;
    }

    const planRef = db.collection(PLAN_COLLECTION).doc(planId);
    const revisionRef = planRef.collection("revisions").doc(revisionId);
    const revisionSnapshot = await revisionRef.get();
    if (!revisionSnapshot.exists) {
      throw new Error(`Plan revision ${planId}/${revisionId} is missing.`);
    }
    const revision = revisionSnapshot.data();
    if (revision.version !== planVersion) {
      throw new Error(`Plan revision ${planId}/${revisionId} has a mismatched version.`);
    }
    const priorStatus = revision.subscriptionSync &&
      revision.subscriptionSync.status;
    if (priorStatus === "complete" || priorStatus === "needs_review") return;

    const state = {
      version: planVersion,
      status: "running",
      processedSubscriptions: 0,
      reviewCount: 0,
      reviewOwnerUids: [],
      updatedAt: FieldValue.serverTimestamp(),
    };
    await revisionRef.set({ subscriptionSync: state }, { merge: true });
    await updateCurrentPlanState(planRef, planVersion, revisionId, state);

    const newPlanSnapshot = readPlanSnapshot(planId, revision.planSnapshot);
    if (!newPlanSnapshot || typeof revision.recordedByUid !== "string" ||
        !revision.recordedByUid) {
      const invalidState = {
        ...state,
        status: "needs_review",
        reviewCount: 1,
        error: newPlanSnapshot ? "missing_admin_identity" : "invalid_plan_snapshot",
        updatedAt: FieldValue.serverTimestamp(),
      };
      await revisionRef.set({
        subscriptionSync: {
          ...invalidState,
          completedAt: FieldValue.serverTimestamp(),
        },
      }, { merge: true });
      await updateCurrentPlanState(planRef, planVersion, revisionId, invalidState);
      return;
    }

    const adminUid = revision.recordedByUid;
    let query = db.collection(SUBSCRIPTION_COLLECTION)
      .where("planId", "==", planId)
      .orderBy(FieldPath.documentId())
      .limit(PAGE_SIZE);
    let processedSubscriptions = 0;
    let reviewCount = 0;
    const reviewOwnerUids = [];

    while (true) {
      const page = await query.get();
      for (let offset = 0; offset < page.docs.length; offset += TRANSACTION_CONCURRENCY) {
        const batch = page.docs.slice(offset, offset + TRANSACTION_CONCURRENCY);
        const results = await Promise.all(batch.map((subscriptionDoc) =>
          syncSubscription({
            subscriptionDoc,
            planId,
            planVersion,
            newPlanSnapshot,
            adminUid,
          }),
        ));
        processedSubscriptions += results.length;
        for (const result of results) {
          if (result.outcome === "review") {
            reviewCount += 1;
            if (reviewOwnerUids.length < 100) {
              reviewOwnerUids.push(result.ownerUid);
            }
          }
        }
      }

      if (page.size < PAGE_SIZE) break;
      query = db.collection(SUBSCRIPTION_COLLECTION)
        .where("planId", "==", planId)
        .orderBy(FieldPath.documentId())
        .startAfter(page.docs[page.docs.length - 1])
        .limit(PAGE_SIZE);
    }

    const finalState = {
      version: planVersion,
      status: reviewCount > 0 ? "needs_review" : "complete",
      processedSubscriptions,
      reviewCount,
      reviewOwnerUids,
      updatedAt: FieldValue.serverTimestamp(),
      completedAt: FieldValue.serverTimestamp(),
    };
    await revisionRef.set({ subscriptionSync: finalState }, { merge: true });
    await updateCurrentPlanState(planRef, planVersion, revisionId, finalState);
  }

  return { handlePlanWrite };
}

module.exports = {
  createSubscriptionPlanSyncHandler,
  readPlanSnapshot,
};
