import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class InvoiceSaveFailure implements Exception {
  const InvoiceSaveFailure(this.message, this.diagnosticReference);

  final String message;
  final String diagnosticReference;

  @override
  String toString() => message;
}

String invoiceSaveFailureMessage(
  String code,
  String diagnosticReference,
) => switch (code) {
  'permission-denied' =>
    'Access denied. Please contact support with reference $diagnosticReference.',
  'unauthenticated' =>
    'Your session has expired. Please sign in again. Reference: $diagnosticReference.',
  'unavailable' || 'deadline-exceeded' || 'network-request-failed' =>
    'No internet connection. Check your connection and retry. Reference: $diagnosticReference.',
  'not-found' =>
    'Required account or business information is missing. Contact support with reference $diagnosticReference.',
  _ =>
    'Unable to save the bill right now. Please try again later. Reference: $diagnosticReference.',
};

class FirestoreInvoiceTransactions {
  FirestoreInvoiceTransactions._();

  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static bool _isPositiveInt(Object? value) =>
      value is int && value > 0 && value <= 100000;

  static bool _isPositiveNumber(Object? value) =>
      value is num && value.isFinite && value >= 0;

  static Map<String, Object?> _invoiceItem(Map<String, dynamic> source) {
    final productId = source['productId']?.toString().trim() ?? '';
    final quantity = source['quantity'];
    if (productId.isEmpty ||
        productId.length > 128 ||
        !_isPositiveInt(quantity)) {
      throw StateError(
        'Each invoice item must have a valid product ID and quantity.',
      );
    }
    return {'productId': productId, 'quantity': quantity};
  }

  static Map<String, int> _aggregateItems(Map<String, dynamic> payload) {
    final rawItems = payload['items'];
    if (rawItems is! List || rawItems.isEmpty || rawItems.length > 20) {
      throw StateError('An invoice must contain between 1 and 20 line items.');
    }
    final totals = <String, int>{};
    for (final rawItem in rawItems) {
      if (rawItem is! Map) {
        throw StateError('Invoice items are malformed.');
      }
      final item = _invoiceItem(Map<String, dynamic>.from(rawItem));
      final productId = item['productId']! as String;
      final quantity = item['quantity']! as int;
      totals.update(
        productId,
        (value) => value + quantity,
        ifAbsent: () => quantity,
      );
      if (totals[productId]! > 100000) {
        throw StateError('Invoice quantity is too large.');
      }
    }
    return totals;
  }

  static Future<void> _validateOwnerAndSubscription(
    Transaction transaction,
    String uid,
    String shopId,
  ) async {
    final ownerSnapshot = await transaction.get(
      _firestore.collection('business_owners').doc(uid),
    );
    final subscriptionSnapshot = await transaction.get(
      _firestore.collection('subscriptions').doc(uid),
    );
    final owner = ownerSnapshot.data();
    final subscription = subscriptionSnapshot.data();
    if (!ownerSnapshot.exists || owner == null) {
      throw StateError(
        'Required account information is missing. Contact support.',
      );
    }
    if (owner['archivedAt'] != null || owner['accountStatus'] == 'inactive') {
      throw StateError('Your account is deactivated. Contact Super Admin.');
    }
    if ((owner['accountStatus'] != null &&
            owner['accountStatus'] != 'active') ||
        (owner['shopId'] ?? owner['businessId'] ?? owner['ownerId'] ?? uid) !=
            shopId) {
      throw StateError('Account configuration error. Contact support.');
    }
    if (!subscriptionSnapshot.exists || subscription == null) {
      throw StateError(
        'Required subscription information is missing. Contact support.',
      );
    }
    if (subscription['ownerUid'] != uid || subscription['shopId'] != shopId) {
      throw StateError('Account configuration error. Contact support.');
    }
    if (subscription['status'] == 'suspended') {
      throw StateError('Your subscription is currently suspended.');
    }
    if (subscription['status'] != 'active') {
      throw StateError('Your subscription is not active. Contact Super Admin.');
    }
    final rawStartAt = subscription['startAt'];
    final startAt = rawStartAt is Timestamp ? rawStartAt.toDate() : null;
    if ((rawStartAt != null && startAt == null) ||
        (startAt != null && startAt.isAfter(DateTime.now()))) {
      throw StateError('Your subscription is not active yet.');
    }
    final expiresAt = subscription['expiresAt'];
    if (expiresAt is! Timestamp ||
        !expiresAt.toDate().isAfter(DateTime.now())) {
      throw StateError('Your subscription has expired. Contact Super Admin.');
    }
    final planId = subscription['planId'];
    if (planId is! String) {
      throw StateError('The subscription plan is invalid.');
    }
    final planSnapshot = await transaction.get(
      _firestore.collection('super_admin_subscription_plans').doc(planId),
    );
    final plan = planSnapshot.data();
    if (!planSnapshot.exists || plan == null || plan['limits'] is! Map) {
      throw StateError(
        'Required subscription plan information is missing. Contact support.',
      );
    }
    if (plan['active'] != true) {
      throw StateError(
        'The assigned subscription plan is inactive. Contact Super Admin.',
      );
    }
  }

  static Future<Map<String, dynamic>> _readPlanLimits(
    Transaction transaction,
    String uid,
  ) async {
    final subscription = (await transaction.get(
      _firestore.collection('subscriptions').doc(uid),
    )).data();
    final planId = subscription?['planId'];
    if (planId is! String) {
      throw StateError('The subscription plan is invalid.');
    }
    final plan = (await transaction.get(
      _firestore.collection('super_admin_subscription_plans').doc(planId),
    )).data();
    final limits = plan?['limits'];
    return limits is Map
        ? Map<String, dynamic>.from(limits)
        : <String, dynamic>{};
  }

  static String _nextInvoiceLockId(String invoiceNumber) {
    return invoiceNumber.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  }

  static Future<void> createSalesInvoice({
    required String shopId,
    required String invoiceId,
    required Map<String, dynamic> payload,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Sign in as the business owner.');
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(invoiceId)) {
      throw StateError('A valid invoice ID is required.');
    }
    final totals = _aggregateItems(payload);
    final invoiceNumber =
        payload['invoiceNumber']?.toString().trim() ??
        payload['receiptNumber']?.toString().trim() ??
        '';
    if (invoiceNumber.isEmpty || invoiceNumber.length > 128) {
      throw StateError('A valid invoice number is required.');
    }

    final invoiceRef = _firestore.collection('invoices').doc(invoiceId);
    final counterRef = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('usage_counters')
        .doc('invoices');
    final numberLockRef = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('invoice_identity_keys')
        .doc(_nextInvoiceLockId(invoiceNumber));
    final mutationId = 'sales-create-$invoiceId';
    final mutationRef = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('inventory_mutations')
        .doc(mutationId);

    try {
      await _firestore.runTransaction((transaction) async {
        await _validateOwnerAndSubscription(transaction, uid, shopId);
        final limits = await _readPlanLimits(transaction, uid);
        final limit = limits['monthlyInvoices'];
        if (limit != null && (limit is! int || limit < 0)) {
          throw StateError('The invoice limit is invalid.');
        }

        final existing = await transaction.get(invoiceRef);
        if (existing.exists) {
          final existingData = existing.data();
          if (existingData?['shopId'] != shopId ||
              existingData?['invoiceNumber'] != invoiceNumber) {
            throw StateError(
              'This invoice ID is already used for different data.',
            );
          }
          final existingMutation = await transaction.get(mutationRef);
          if (existingMutation.exists) return;
          throw StateError(
            'The invoice submission could not be verified safely.',
          );
        }

        final numberLock = await transaction.get(numberLockRef);
        if (numberLock.exists && numberLock.data()?['invoiceId'] != invoiceId) {
          throw StateError('This invoice number is already used.');
        }
        final counterSnapshot = await transaction.get(counterRef);
        final counter = counterSnapshot.data();
        final now = DateTime.now().toUtc();
        final sameMonth =
            counterSnapshot.exists &&
            counter != null &&
            counter['invoiceYear'] == now.year &&
            counter['invoiceMonth'] == now.month;
        final count = sameMonth ? counter['monthlyInvoiceCount'] : 0;
        if (count is! int || count < 0) {
          throw StateError('Invoice usage metadata is invalid.');
        }
        if (limit is int && count >= limit) {
          throw StateError('The monthly invoice limit has been reached.');
        }

        final productSnapshots =
            <String, DocumentSnapshot<Map<String, dynamic>>>{};
        for (final productId in totals.keys) {
          productSnapshots[productId] = await transaction.get(
            _firestore.collection('products').doc(productId),
          );
        }

        final sanitizedItems = <Map<String, dynamic>>[];
        final mutationItems = <Map<String, dynamic>>[];
        for (final entry in totals.entries) {
          final product = productSnapshots[entry.key]?.data();
          if (product == null || product['shopId'] != shopId) {
            throw StateError(
              'An invoice item does not belong to this business.',
            );
          }
          final quantityAvailable = product['quantity'];
          final sellingPrice = product['sellingPrice'];
          if (quantityAvailable is! int ||
              quantityAvailable < entry.value ||
              sellingPrice is! num ||
              !_isPositiveNumber(sellingPrice)) {
            throw StateError(
              'A product has insufficient stock or invalid pricing.',
            );
          }
          sanitizedItems.add({
            'productId': entry.key,
            'productName': product['name']?.toString() ?? '',
            'sellingPrice': sellingPrice,
            'price': sellingPrice,
            'quantity': entry.value,
            'discount': 0,
          });
          mutationItems.add({
            'productId': entry.key,
            'previousQuantity': quantityAvailable,
            'nextQuantity': quantityAvailable - entry.value,
          });
        }
        for (final entry in totals.entries) {
          final product = productSnapshots[entry.key]!.data()!;
          transaction.update(_firestore.collection('products').doc(entry.key), {
            'quantity': (product['quantity'] as int) - entry.value,
            'stockMutationId': mutationId,
          });
        }

        final sanitizedPayload = Map<String, dynamic>.from(payload)
          ..['id'] = invoiceId
          ..['shopId'] = shopId
          ..['items'] = sanitizedItems
          ..['invoiceNumber'] = invoiceNumber
          ..['receiptNumber'] = invoiceNumber
          ..['date'] = payload['date'] ?? Timestamp.now()
          ..['createdAt'] = payload['createdAt'] ?? Timestamp.now();

        transaction.set(invoiceRef, sanitizedPayload);
        transaction.set(numberLockRef, {
          'shopId': shopId,
          'invoiceId': invoiceId,
          'invoiceNumber': invoiceNumber,
        });
        transaction.set(mutationRef, {
          'shopId': shopId,
          'mutationType': 'create',
          'resourceType': 'sales',
          'resourceId': invoiceId,
          'status': 'applied',
          'items': mutationItems,
        });
        transaction.set(counterRef, {
          'shopId': shopId,
          'schemaVersion': 1,
          'invoiceYear': now.year,
          'invoiceMonth': now.month,
          'monthlyInvoiceCount': count + 1,
          'invoiceNumberSequence':
              (counter != null && counter['invoiceNumberSequence'] is int
                  ? counter['invoiceNumberSequence'] as int
                  : 0) +
              1,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }, maxAttempts: 10);
    } on FirebaseException catch (error, stackTrace) {
      final diagnosticReference = invoiceId;
      final paths = <String>[
        'invoices/$invoiceId',
        ...totals.keys.map((productId) => 'products/$productId'),
        'shops/$shopId/usage_counters/invoices',
        'shops/$shopId/invoice_identity_keys/${_nextInvoiceLockId(invoiceNumber)}',
        'shops/$shopId/inventory_mutations/$mutationId',
      ];
      if (kDebugMode) {
        debugPrint(
          '[SalesInvoice][$diagnosticReference] operation=atomic_create '
          'firebaseCode=${error.code} paths=${paths.join(",")}',
        );
        debugPrintStack(stackTrace: stackTrace);
      }
      throw InvoiceSaveFailure(
        invoiceSaveFailureMessage(error.code, diagnosticReference),
        diagnosticReference,
      );
    }
  }

  static Map<String, int> _itemsFromInvoice(Map<String, dynamic> invoice) {
    final rawItems = invoice['items'];
    if (rawItems is! List) return <String, int>{};
    final totals = <String, int>{};
    for (final rawItem in rawItems) {
      if (rawItem is! Map) {
        throw StateError('Invoice item data is malformed.');
      }
      final item = Map<String, dynamic>.from(rawItem);
      final productId = item['productId']?.toString().trim() ?? '';
      final quantity = item['quantity'];
      if (productId.isEmpty || !_isPositiveInt(quantity)) {
        throw StateError('Invoice item data is invalid.');
      }
      final quantityInt = quantity as int;
      totals.update(
        productId,
        (value) => value + quantityInt,
        ifAbsent: () => quantityInt,
      );
    }
    return totals;
  }

  static Future<void> deleteInvoice({
    required String shopId,
    required String collectionName,
    required String invoiceId,
  }) async {
    if (!['invoices', 'purchase_invoices'].contains(collectionName)) {
      throw StateError('Unsupported invoice collection.');
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Sign in as the business owner.');
    final invoiceRef = _firestore.collection(collectionName).doc(invoiceId);
    final archiveId = '$shopId-invoice-$invoiceId';
    final archiveRef = _firestore
        .collection('subscription_resource_archives')
        .doc(archiveId);
    final mutationId = 'delete-${collectionName}-$invoiceId';
    final mutationRef = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('inventory_mutations')
        .doc(mutationId);
    final counterRef = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('usage_counters')
        .doc('invoices');

    await _firestore.runTransaction((transaction) async {
      await _validateOwnerAndSubscription(transaction, uid, shopId);
      final snapshot = await transaction.get(invoiceRef);
      if (!snapshot.exists) {
        throw StateError('Invoice was not found.');
      }
      final invoice = snapshot.data();
      if (invoice == null || invoice['shopId'] != shopId) {
        throw StateError('This invoice does not belong to your business.');
      }
      final items = _itemsFromInvoice(invoice);
      final mutationItems = <Map<String, dynamic>>[];
      for (final entry in items.entries) {
        final productRef = _firestore.collection('products').doc(entry.key);
        final productSnapshot = await transaction.get(productRef);
        final product = productSnapshot.data();
        if (!productSnapshot.exists ||
            product == null ||
            product['shopId'] != shopId ||
            product['quantity'] is! int) {
          throw StateError('A referenced product could not be reconciled.');
        }
        final currentQuantity = product['quantity'] as int;
        final nextQuantity = collectionName == 'purchase_invoices'
            ? currentQuantity - entry.value
            : currentQuantity + entry.value;
        if (nextQuantity < 0) {
          throw StateError('Stock would become negative.');
        }
        mutationItems.add({
          'productId': entry.key,
          'previousQuantity': currentQuantity,
          'nextQuantity': nextQuantity,
        });
        transaction.update(productRef, {
          'quantity': nextQuantity,
          'stockMutationId': mutationId,
        });
      }
      transaction.set(archiveRef, {
        'shopId': shopId,
        'resourceType': collectionName == 'purchase_invoices'
            ? 'purchase_invoice'
            : 'invoice',
        'resourceId': invoiceId,
        'data': invoice,
        'deletedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(mutationRef, {
        'shopId': shopId,
        'mutationType': 'delete',
        'resourceType': collectionName,
        'resourceId': invoiceId,
        'status': 'applied',
        'items': mutationItems,
      });
      transaction.delete(invoiceRef);

      final counterSnapshot = await transaction.get(counterRef);
      final counter = counterSnapshot.data();
      final now = DateTime.now().toUtc();
      final sameMonth =
          counterSnapshot.exists &&
          counter != null &&
          counter['invoiceYear'] == now.year &&
          counter['invoiceMonth'] == now.month;
      final count = sameMonth ? counter['monthlyInvoiceCount'] : 0;
      if (count is! int || count < 0) {
        throw StateError('Invoice usage metadata is invalid.');
      }
      transaction.set(counterRef, {
        'shopId': shopId,
        'schemaVersion': 1,
        'invoiceYear': now.year,
        'invoiceMonth': now.month,
        'monthlyInvoiceCount': sameMonth ? (count > 0 ? count - 1 : 0) : 0,
        'invoiceNumberSequence':
            counter != null && counter['invoiceNumberSequence'] is int
            ? counter['invoiceNumberSequence']
            : 0,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }, maxAttempts: 10);
  }

  static Future<void> createPurchaseInvoice({
    required String shopId,
    required PurchaseInvoiceData invoice,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Sign in as the business owner.');
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(invoice.id)) {
      throw StateError('A valid purchase invoice ID is required.');
    }
    final totals = _aggregateItems(invoice.payload);
    final invoiceRef = _firestore
        .collection('purchase_invoices')
        .doc(invoice.id);
    final counterRef = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('usage_counters')
        .doc('invoices');
    final mutationId = 'purchase-create-${invoice.id}';
    final mutationRef = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('inventory_mutations')
        .doc(mutationId);

    await _firestore.runTransaction((transaction) async {
      await _validateOwnerAndSubscription(transaction, uid, shopId);
      final limits = await _readPlanLimits(transaction, uid);
      final limit = limits['monthlyInvoices'];
      if (limit != null && (limit is! int || limit < 0)) {
        throw StateError('The invoice limit is invalid.');
      }
      final existing = await transaction.get(invoiceRef);
      if (existing.exists) {
        final existingMutation = await transaction.get(mutationRef);
        if (existingMutation.exists &&
            existing.data()?['shopId'] == shopId &&
            existing.data()?['id'] == invoice.id) {
          return;
        }
        throw StateError(
          'This purchase invoice was already submitted differently.',
        );
      }
      final counterSnapshot = await transaction.get(counterRef);
      final counter = counterSnapshot.data();
      final now = DateTime.now().toUtc();
      final sameMonth =
          counterSnapshot.exists &&
          counter != null &&
          counter['invoiceYear'] == now.year &&
          counter['invoiceMonth'] == now.month;
      final count = sameMonth ? counter['monthlyInvoiceCount'] : 0;
      if (count is! int || count < 0) {
        throw StateError('Invoice usage metadata is invalid.');
      }
      if (limit is int && count >= limit) {
        throw StateError('The monthly invoice limit has been reached.');
      }

      final mutationItems = <Map<String, dynamic>>[];
      for (final entry in totals.entries) {
        final productRef = _firestore.collection('products').doc(entry.key);
        final productSnapshot = await transaction.get(productRef);
        final product = productSnapshot.data();
        if (!productSnapshot.exists ||
            product == null ||
            product['shopId'] != shopId ||
            product['quantity'] is! int) {
          throw StateError('An invoice item does not belong to this business.');
        }
        final current = product['quantity'] as int;
        final next = current + entry.value;
        if (next > 100000000) {
          throw StateError('The resulting stock quantity is too large.');
        }
        mutationItems.add({
          'productId': entry.key,
          'previousQuantity': current,
          'nextQuantity': next,
        });
        transaction.update(productRef, {
          'quantity': next,
          'stockMutationId': mutationId,
        });
      }
      final payload = Map<String, dynamic>.from(invoice.payload)
        ..['id'] = invoice.id
        ..['shopId'] = shopId;
      transaction.set(invoiceRef, payload);
      transaction.set(mutationRef, {
        'shopId': shopId,
        'mutationType': 'create',
        'resourceType': 'purchase',
        'resourceId': invoice.id,
        'status': 'applied',
        'items': mutationItems,
      });
      transaction.set(counterRef, {
        'shopId': shopId,
        'schemaVersion': 1,
        'invoiceYear': now.year,
        'invoiceMonth': now.month,
        'monthlyInvoiceCount': count + 1,
        'invoiceNumberSequence':
            counter != null && counter['invoiceNumberSequence'] is int
            ? counter['invoiceNumberSequence']
            : 0,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }, maxAttempts: 10);
  }

  static Future<void> updatePurchaseInvoice({
    required String shopId,
    required PurchaseInvoiceData newInvoice,
    required PurchaseInvoiceData oldInvoice,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Sign in as the business owner.');
    final oldTotals = _aggregateItems(oldInvoice.payload);
    final newTotals = _aggregateItems(newInvoice.payload);
    final affected = <String>{...oldTotals.keys, ...newTotals.keys};
    final invoiceRef = _firestore
        .collection('purchase_invoices')
        .doc(newInvoice.id);
    final mutationId = 'purchase-update-${newInvoice.id}';
    final mutationRef = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('inventory_mutations')
        .doc(mutationId);

    await _firestore.runTransaction((transaction) async {
      await _validateOwnerAndSubscription(transaction, uid, shopId);
      final existing = await transaction.get(invoiceRef);
      if (!existing.exists ||
          existing.data()?['shopId'] != shopId ||
          oldInvoice.id != newInvoice.id) {
        throw StateError('Purchase invoice ownership or ID changed.');
      }
      final mutationSnapshot = await transaction.get(mutationRef);
      if (mutationSnapshot.exists) {
        final operation = mutationSnapshot.data();
        if (operation?['resourceId'] == newInvoice.id &&
            operation?['payloadHash'] == newInvoice.payloadHash) {
          return;
        }
        throw StateError('This purchase update was submitted differently.');
      }

      final mutationItems = <Map<String, dynamic>>[];
      for (final productId in affected) {
        final productRef = _firestore.collection('products').doc(productId);
        final productSnapshot = await transaction.get(productRef);
        final product = productSnapshot.data();
        if (!productSnapshot.exists ||
            product == null ||
            product['shopId'] != shopId ||
            product['quantity'] is! int) {
          throw StateError('A purchase item does not belong to this business.');
        }
        final current = product['quantity'] as int;
        final next =
            current - (oldTotals[productId] ?? 0) + (newTotals[productId] ?? 0);
        if (next < 0 || next > 100000000) {
          throw StateError('Purchase update would make stock inconsistent.');
        }
        mutationItems.add({
          'productId': productId,
          'previousQuantity': current,
          'nextQuantity': next,
          'quantityDelta':
              (newTotals[productId] ?? 0) - (oldTotals[productId] ?? 0),
        });
        transaction.update(productRef, {
          'quantity': next,
          'stockMutationId': mutationId,
        });
      }
      final payload = Map<String, dynamic>.from(newInvoice.payload)
        ..['id'] = newInvoice.id
        ..['shopId'] = shopId;
      transaction.set(invoiceRef, payload);
      transaction.set(mutationRef, {
        'shopId': shopId,
        'mutationType': 'update',
        'resourceType': 'purchase',
        'resourceId': newInvoice.id,
        'payloadHash': newInvoice.payloadHash,
        'status': 'applied',
        'items': mutationItems,
      });
    }, maxAttempts: 10);
  }
}

class PurchaseInvoiceData {
  const PurchaseInvoiceData({
    required this.id,
    required this.payload,
    required this.payloadHash,
  });

  final String id;
  final Map<String, dynamic> payload;
  final String payloadHash;
}
