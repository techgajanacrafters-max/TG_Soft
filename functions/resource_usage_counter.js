const { createHash } = require("node:crypto");

const RESOURCE_COUNTER_COLLECTION = "resource_usage_counters";

function resourceCounterDocumentId(shopId) {
  return createHash("sha256").update(shopId, "utf8").digest("hex");
}

function resourceCounterReference(db, shopId) {
  return db.collection(RESOURCE_COUNTER_COLLECTION).doc(
    resourceCounterDocumentId(shopId),
  );
}

module.exports = {
  RESOURCE_COUNTER_COLLECTION,
  resourceCounterDocumentId,
  resourceCounterReference,
};
