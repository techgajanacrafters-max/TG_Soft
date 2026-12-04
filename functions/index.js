const admin = require("firebase-admin");
const { FieldPath, FieldValue, getFirestore } = require("firebase-admin/firestore");
const { onDocumentWritten } = require("firebase-functions/v2/firestore");
const { HttpsError, onCall } = require("firebase-functions/v2/https");

const { createAdminPinHandlers } = require("./admin_pin_handlers");
const { createSubscriptionPlanSyncHandler } = require("./subscription_plan_sync");
const { createGenericResourceHandlers } = require("./generic_resource_handlers");

admin.initializeApp();
const db = getFirestore();
const REGION = "us-central1";
const handlers = createAdminPinHandlers({
  db,
  FieldValue,
  HttpsError,
});
const subscriptionPlanSyncHandler = createSubscriptionPlanSyncHandler({
  db,
  FieldValue,
  FieldPath,
});
const genericResourceHandlers = createGenericResourceHandlers({
  db,
  FieldValue,
  HttpsError,
});

exports.verifyAdminPin = onCall({ region: REGION }, handlers.verifyAdminPin);
exports.setAdminPin = onCall({ region: REGION }, handlers.setAdminPin);
exports.syncSubscriptionPlan = onDocumentWritten(
  {
    document: "super_admin_subscription_plans/{planId}",
    region: REGION,
    retry: true,
    timeoutSeconds: 540,
  },
  subscriptionPlanSyncHandler.handlePlanWrite,
);
exports.restoreProduct = onCall({ region: REGION }, genericResourceHandlers.restoreProduct);
exports.createInvoice = onCall({ region: REGION }, genericResourceHandlers.createInvoice);
exports.deleteInvoice = onCall({ region: REGION }, genericResourceHandlers.deleteInvoice);
exports.restoreInvoice = onCall({ region: REGION }, genericResourceHandlers.restoreInvoice);
