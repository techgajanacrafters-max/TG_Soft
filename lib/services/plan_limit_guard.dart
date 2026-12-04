import 'package:cloud_firestore/cloud_firestore.dart';

class PlanLimitGuard {
  static Future<void> enforceCreationLimit({
    required Transaction transaction,
    required FirebaseFirestore firestore,
    required String ownerUid,
    required String shopId,
    required String resource,
    required int currentCount,
  }) async {
    final subscriptionSnapshot = await transaction.get(
      firestore.collection('subscriptions').doc(ownerUid),
    );
    final subscription = subscriptionSnapshot.data();
    if (subscription == null ||
        subscription['ownerUid'] != ownerUid ||
        subscription['shopId'] != shopId ||
        subscription['status'] != 'active') {
      throw StateError(
        'An active subscription is required to create this resource.',
      );
    }
    final expiresAt = subscription['expiresAt'];
    if (expiresAt is! Timestamp ||
        !expiresAt.toDate().isAfter(DateTime.now())) {
      throw StateError('The current subscription has expired.');
    }
    final startAt = subscription['startAt'];
    if (startAt != null &&
        (startAt is! Timestamp || startAt.toDate().isAfter(DateTime.now()))) {
      throw StateError('The current subscription is not active yet.');
    }
    final planId = subscription['planId'];
    if (planId is! String || planId.isEmpty) {
      throw StateError('The current subscription plan could not be verified.');
    }
    final planSnapshot = await transaction.get(
      firestore.collection('super_admin_subscription_plans').doc(planId),
    );
    final plan = planSnapshot.data();
    final limits = plan?['limits'];
    if (!planSnapshot.exists || plan == null || limits is! Map) {
      throw StateError('The current subscription plan could not be verified.');
    }
    final configuredLimit = limits[resource];
    if (configuredLimit != null &&
        (configuredLimit is! int || configuredLimit < 0)) {
      throw StateError('The configured $resource limit is invalid.');
    }
    var limit = configuredLimit as int?;
    if (resource == 'employees' && plan['name'] == 'Basic Plan') {
      if (limit == null || limit > 2) limit = 2;
    }
    if (limit != null && currentCount >= limit) {
      final label = resource == 'monthlyInvoices'
          ? 'invoice'
          : resource == 'employees'
          ? 'employee'
          : 'product';
      throw StateError('Maximum $label limit reached for your current plan.');
    }
  }
}
