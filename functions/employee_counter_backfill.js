const {
  EMPLOYEE_COUNTER_COLLECTION,
  employeeCounterDocumentId,
  employeeCounterReference,
} = require("./employee_counter");
const { FieldValue, getFirestore } = require("firebase-admin/firestore");

async function reconcileEmployeeCounters({ db, apply = false }) {
  const employees = await db.collection("employees").select("shopId").get();
  const counts = new Map();
  const invalidEmployees = [];

  for (const employee of employees.docs) {
    const shopId = employee.get("shopId");
    if (typeof shopId !== "string" || !shopId.trim() || shopId.length > 128) {
      invalidEmployees.push(employee.id);
      continue;
    }
    counts.set(shopId, (counts.get(shopId) || 0) + 1);
  }

  const counters = await db.collection(EMPLOYEE_COUNTER_COLLECTION).get();
  const invalidCounters = [];
  for (const counter of counters.docs) {
    const shopId = counter.get("shopId");
    if (
      typeof shopId !== "string" ||
      !shopId.trim() ||
      counter.id !== employeeCounterDocumentId(shopId)
    ) {
      invalidCounters.push(counter.id);
      continue;
    }
    if (!counts.has(shopId)) counts.set(shopId, 0);
  }

  if (invalidEmployees.length || invalidCounters.length) {
    return { applied: false, results: [], invalidEmployees, invalidCounters };
  }

  const results = [];
  for (const [shopId, scannedCount] of counts) {
    const reference = employeeCounterReference(db, shopId);
    const previous = await reference.get();
    const previousCount = previous.exists
      ? previous.get("employeeCount")
      : null;
    let reconciledCount = scannedCount;

    if (apply) {
      reconciledCount = await db.runTransaction(async (transaction) => {
        const [currentCounter, currentEmployees] = await Promise.all([
          transaction.get(reference),
          transaction.get(
            db.collection("employees").where("shopId", "==", shopId),
          ),
        ]);
        if (
          currentCounter.exists &&
          currentCounter.get("shopId") !== shopId
        ) {
          throw new Error(`Counter collision detected for shop ${shopId}.`);
        }
        const employeeCount = currentEmployees.size;
        transaction.set(reference, {
          shopId,
          employeeCount,
          schemaVersion: 1,
          updatedAt: FieldValue.serverTimestamp(),
        });
        return employeeCount;
      });
    }

    results.push({
      shopId,
      previousCount,
      employeeCount: reconciledCount,
      action: apply ? "reconciled" : "would-reconcile",
    });
  }

  return { applied: apply, results, invalidEmployees, invalidCounters };
}

async function main() {
  const args = process.argv.slice(2);
  const allowedArgs = new Set([
    "--apply",
    "--confirm-production",
  ]);
  for (const argument of args) {
    if (
      !allowedArgs.has(argument) &&
      !argument.startsWith("--project=")
    ) {
      throw new Error(`Unknown argument: ${argument}`);
    }
  }
  const apply = args.includes("--apply");
  const confirmProduction = args.includes("--confirm-production");
  const projectArg = args.find((argument) => argument.startsWith("--project="));
  const projectId = projectArg?.slice("--project=".length) ||
    process.env.GCLOUD_PROJECT;
  if (!projectId) {
    throw new Error("Specify --project=<project-id> or GCLOUD_PROJECT.");
  }
  if (
    apply &&
    projectId === "tgsoft-b75d5" &&
    !process.env.FIRESTORE_EMULATOR_HOST &&
    !confirmProduction
  ) {
    throw new Error(
      "Production writes require --apply --confirm-production --project=tgsoft-b75d5.",
    );
  }
  if (confirmProduction && projectId !== "tgsoft-b75d5") {
    throw new Error("--confirm-production is only valid for tgsoft-b75d5.");
  }

  const admin = require("firebase-admin");
  const app = admin.initializeApp({ projectId });
  try {
    const report = await reconcileEmployeeCounters({
      db: getFirestore(app),
      apply,
    });
    console.log(JSON.stringify(report, null, 2));
    if (report.invalidEmployees.length || report.invalidCounters.length) {
      process.exitCode = 1;
    }
  } finally {
    await app.delete();
  }
}

if (require.main === module) {
  main().catch((error) => {
    console.error("Employee counter reconciliation failed.", error);
    process.exitCode = 1;
  });
}

module.exports = { reconcileEmployeeCounters };
