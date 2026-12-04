const { createHash } = require("node:crypto");

const EMPLOYEE_COUNTER_COLLECTION = "employee_usage_counters";

function employeeCounterDocumentId(shopId) {
  return createHash("sha256").update(shopId, "utf8").digest("hex");
}

function employeeCounterReference(db, shopId) {
  return db
    .collection(EMPLOYEE_COUNTER_COLLECTION)
    .doc(employeeCounterDocumentId(shopId));
}

module.exports = {
  EMPLOYEE_COUNTER_COLLECTION,
  employeeCounterDocumentId,
  employeeCounterReference,
};
