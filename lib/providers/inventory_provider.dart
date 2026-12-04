import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:excel/excel.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/bill_type.dart';
import '../models/invoice_item.dart';
import '../models/payment_mode.dart';
import '../models/payment_terms.dart';
import '../models/product.dart';
import '../models/dealer.dart';
import '../models/purchase_invoice.dart';
import '../models/purchase_item.dart';
import '../models/sales.dart';
import '../models/sales_analytics.dart';
import '../models/sales_invoice.dart';
import '../services/product_identity.dart';
import '../services/product_image_reference.dart';
import '../services/plan_limit_guard.dart';
import '../services/sales_invoice_list.dart';
import '../services/firestore_invoice_transactions.dart';

import 'package:path_provider/path_provider.dart';

List<Product> lowStockProductsFor(Iterable<Product> products) {
  final seenProductIds = <String>{};
  return products
      .where((product) => product.isLowStock && seenProductIds.add(product.id))
      .toList();
}

class InventoryProvider extends ChangeNotifier {
  // Hive boxes
  late Box<Dealer> _dealerBox;
  late Box<PurchaseInvoice> _purchaseBox;
  late Box<SalesInvoice> _salesBox;
  late Box<Product> _productsBox;

  // Memory cache
  final List<Product> _products = [];
  final List<PurchaseInvoice> _purchases = [];
  final List<PurchaseItem> _cart = [];
  final List<SalesInvoice> _sales = [];
  final Set<String> _pendingProductIdentities = {};

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  String? _shopId;
  String? get shopId => _shopId;

  // Real-time listeners
  List<StreamSubscription> _subscriptions = [];
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _productSubscription;

  // -----------------------------
  // CONSTRUCTOR
  // -----------------------------
  InventoryProvider() {
    _dealerBox = Hive.box<Dealer>('dealersBox');
    _purchaseBox = Hive.box<PurchaseInvoice>('purchaseBox');
    _salesBox = Hive.box<SalesInvoice>('salesBox');
    _productsBox = Hive.box<Product>('productsBox');
  }

  void setShopId(String? shopId) {
    final normalizedShopId = shopId?.trim();
    final nextShopId = normalizedShopId == null || normalizedShopId.isEmpty
        ? null
        : normalizedShopId;
    if (_shopId == nextShopId) return;

    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    unawaited(_productSubscription?.cancel());
    _productSubscription = null;
    _shopId = nextShopId;
    _cart.clear();
    _products
      ..clear()
      ..addAll(
        _shopId == null
            ? const <Product>[]
            : _productsBox.values.where((product) => product.shopId == _shopId),
      );
    _purchases
      ..clear()
      ..addAll(
        _shopId == null
            ? const <PurchaseInvoice>[]
            : _purchaseBox.values.where(
                (purchase) => purchase.shopId == _shopId,
              ),
      );
    _sales
      ..clear()
      ..addAll(
        _shopId == null
            ? const <SalesInvoice>[]
            : _salesBox.values.where((sale) => sale.shopId == _shopId),
      );
    _purchases.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _resetPagination();

    if (_shopId != null) {
      _setupRealtimeListeners();
    }
    notifyListeners();
  }

  void _resetPagination() {
    _isFetchingProducts = false;
    _hasLoadedInitialProductBatch = false;
    _productLoadError = null;
    _lastPurchaseDoc = null;
    _hasMorePurchases = true;
    _isFetchingPurchases = false;
    _lastSalesDoc = null;
    _hasMoreSales = true;
    _isFetchingSales = false;
  }

  String _productCacheKey(Product product) => '${product.shopId}_${product.id}';
  String _purchaseCacheKey(PurchaseInvoice invoice) =>
      '${invoice.shopId}_${invoice.id}';
  String _saleCacheKey(SalesInvoice invoice) =>
      '${invoice.shopId}_${invoice.id}';

  DocumentReference<Map<String, dynamic>> _productIdentityReference(
    String shopId,
    String identityKey,
  ) {
    return _firestore
        .collection('shops')
        .doc(shopId)
        .collection('product_identity_keys')
        .doc(identityKey);
  }

  void _upsertProduct(Product product) {
    final matchingIndices = <int>[];
    for (var index = 0; index < _products.length; index++) {
      if (_products[index].id == product.id &&
          _products[index].shopId == product.shopId) {
        matchingIndices.add(index);
      }
    }

    if (matchingIndices.isEmpty) {
      _products.add(product);
      return;
    }

    _products[matchingIndices.first] = product;
    for (final index in matchingIndices.skip(1).toList().reversed) {
      _products.removeAt(index);
    }
  }

  PurchaseInvoice? _getOwnedPurchase(String id) {
    for (final invoice in _purchases) {
      if (invoice.id == id && invoice.shopId == _shopId) return invoice;
    }
    return null;
  }

  SalesInvoice? _getOwnedSale(String id) {
    for (final invoice in _sales) {
      if (invoice.id == id && invoice.shopId == _shopId) return invoice;
    }
    return null;
  }

  Product _getOwnedProduct(String id) {
    final product = getProductById(id);
    if (product == null || product.shopId != _shopId || _shopId == null) {
      throw StateError('Product does not belong to the assigned business.');
    }
    return product;
  }

  void _setupRealtimeListeners() {
    final shopId = _shopId;
    if (shopId == null) return;

    _subscribeToProducts(shopId);

    // Listen to purchases collection
    _subscriptions.add(
      _firestore
          .collection('purchase_invoices')
          .where('shopId', isEqualTo: shopId)
          .snapshots()
          .listen((snapshot) {
            if (_shopId != shopId) return;
            for (var docChange in snapshot.docChanges) {
              final data = docChange.doc.data();
              if (data == null) continue;
              final invoice = PurchaseInvoice.fromJson({
                ...data,
                'id': docChange.doc.id,
              });

              switch (docChange.type) {
                case DocumentChangeType.added:
                case DocumentChangeType.modified:
                  final index = _purchases.indexWhere(
                    (p) => p.id == invoice.id && p.shopId == shopId,
                  );
                  if (index != -1) {
                    _purchases[index] = invoice;
                  } else {
                    _purchases.add(invoice);
                  }
                  _purchaseBox.put(_purchaseCacheKey(invoice), invoice);
                  break;

                case DocumentChangeType.removed:
                  _purchases.removeWhere(
                    (p) => p.id == invoice.id && p.shopId == shopId,
                  );
                  _purchaseBox.delete(_purchaseCacheKey(invoice));
                  break;
              }
            }
            _purchases.sort((a, b) => b.createdAt.compareTo(a.createdAt));
            notifyListeners();
          }),
    );

    // Listen to sales/invoices collection
    _subscriptions.add(
      _firestore
          .collection('invoices')
          .where('shopId', isEqualTo: shopId)
          .snapshots()
          .listen((snapshot) {
            if (_shopId != shopId) return;
            for (var docChange in snapshot.docChanges) {
              final data = docChange.doc.data() as Map<String, dynamic>;
              final itemsData = (data['items'] ?? []) as List;

              final sale = SalesInvoice(
                id: docChange.doc.id,
                invoiceNumber: data['invoiceNumber'] ?? '',
                customerName: data['customerName'] ?? '',
                customerPhone: data['customerPhone'] ?? '',
                date: data['date'] is Timestamp
                    ? (data['date'] as Timestamp).toDate()
                    : DateTime.parse(data['date'] as String).toLocal(),
                billType: data['invoiceType'] == "B2B"
                    ? BillType.b2b
                    : BillType.b2c,
                invoiceType: data['invoiceType'] ?? '',
                grandTotal: (data['grandTotal'] ?? 0).toDouble(),
                totalItems: itemsData.length,
                paymentMode: PaymentMode.values.firstWhere(
                  (e) => e.name == (data['paymentMode'] ?? 'cash'),
                  orElse: () => PaymentMode.cash,
                ),
                items: itemsData
                    .map(
                      (e) => InvoiceItem.fromJson(Map<String, dynamic>.from(e)),
                    )
                    .toList(),
                kidsName: data['kidsName'],
                kidsDob: data['kidsDob'] is Timestamp
                    ? (data['kidsDob'] as Timestamp).toDate()
                    : data['kidsDob'] is String
                    ? DateTime.tryParse(data['kidsDob'] as String)
                    : null,
                shopId:
                    (data['shopId'] ?? data['ownerId'] ?? data['userId'])
                        as String?,
                employeeId: data['employeeId'] as String?,
                employeeName: data['employeeName'] as String?,
              );

              switch (docChange.type) {
                case DocumentChangeType.added:
                case DocumentChangeType.modified:
                  upsertSalesInvoiceById(_sales, sale);
                  _salesBox.put(_saleCacheKey(sale), sale);
                  break;

                case DocumentChangeType.removed:
                  _sales.removeWhere(
                    (s) => s.id == sale.id && s.shopId == shopId,
                  );
                  _salesBox.delete(_saleCacheKey(sale));
                  break;
              }
            }
            notifyListeners();
          }),
    );
  }

  @override
  void dispose() {
    unawaited(_productSubscription?.cancel());
    for (var subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  Future<void> fetchPurchasesFromFirebase() async {
    final shopId = _shopId;
    if (shopId == null) return;

    final snapshot = await _firestore
        .collection("purchase_invoices")
        .where('shopId', isEqualTo: shopId)
        .get();
    if (_shopId != shopId) return;

    for (var doc in snapshot.docs) {
      final invoice = PurchaseInvoice.fromJson({...doc.data(), 'id': doc.id});

      _purchaseBox.put(_purchaseCacheKey(invoice), invoice);
    }

    _purchases
      ..clear()
      ..addAll(
        _purchaseBox.values.where((purchase) => purchase.shopId == shopId),
      );

    notifyListeners();
  }

  // -----------------------------
  // GETTERS
  // -----------------------------
  List<Dealer> get dealers => _dealerBox.values.toList();

  List<Product> get products => _products; // memory cache
  List<PurchaseInvoice> get purchases => _purchases; // memory cache
  List<SalesInvoice> get sales => _sales;

  List<PurchaseItem> get cart => _cart;

  Product? getProductById(String id) {
    try {
      return products.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  // -----------------------------
  // DEALER METHODS
  // -----------------------------
  DocumentSnapshot? _lastDealerDoc;
  bool _hasMoreDealers = true;
  bool _isFetchingDealers = false;

  bool get hasMoreDealers => _hasMoreDealers;

  Future<void> loadMoreDealers() async {
    if (_isFetchingDealers || !_hasMoreDealers) return;

    _isFetchingDealers = true;

    Query query = _firestore.collection("dealers").orderBy("name").limit(20);

    if (_lastDealerDoc != null) {
      query = query.startAfterDocument(_lastDealerDoc!);
    }

    final snapshot = await query.get();

    if (snapshot.docs.isNotEmpty) {
      _lastDealerDoc = snapshot.docs.last;

      for (var doc in snapshot.docs) {
        final dealer = Dealer.fromJson(doc.data() as Map<String, dynamic>);

        _dealerBox.put(dealer.id, dealer);
      }
    }

    if (snapshot.docs.length < 20) {
      _hasMoreDealers = false;
    }

    notifyListeners();

    _isFetchingDealers = false;
  }

  Future<void> addDealer(Dealer dealer) async {
    // Local Hive
    _dealerBox.put(dealer.id, dealer);

    // Firebase Firestore
    await _firestore.collection("dealers").doc(dealer.id).set(dealer.toJson());

    notifyListeners();
  }

  Future<void> updateDealer(Dealer dealer) async {
    dealer.save(); // Hive update

    await _firestore
        .collection("dealers")
        .doc(dealer.id)
        .update(dealer.toJson());

    notifyListeners();
  }

  Future<void> deleteDealer(String id) async {
    _dealerBox.delete(id);

    await _firestore.collection("dealers").doc(id).delete();

    notifyListeners();
  }

  Future<void> syncDealers() async {
    var dealers = _dealerBox.values.toList();

    for (var dealer in dealers) {
      try {
        await _firestore
            .collection("dealers")
            .doc(dealer.id)
            .set(dealer.toJson());
      } catch (e) {
        print("Sync failed for ${dealer.id}");
      }
    }
  }

  // -----------------------------
  // PRODUCT METHODS
  // -----------------------------
  bool _isFetchingProducts = false;
  bool _hasLoadedInitialProductBatch = false;
  String? _productLoadError;

  bool get hasLoadedInitialProductBatch => _hasLoadedInitialProductBatch;
  bool get isLoadingProducts => _isFetchingProducts;
  String? get productLoadError => _productLoadError;

  void _subscribeToProducts(String shopId) {
    var isFirstSnapshot = true;
    _isFetchingProducts = true;
    _productLoadError = null;
    notifyListeners();

    _productSubscription = _firestore
        .collection('products')
        .where('shopId', isEqualTo: shopId)
        .snapshots()
        .listen(
          (snapshot) {
            if (_shopId != shopId) return;

            if (isFirstSnapshot) {
              final products = snapshot.docs
                  .map((doc) => Product.fromJson({...doc.data(), 'id': doc.id}))
                  .toList();
              final loadedIds = products.map((product) => product.id).toSet();
              final staleCacheKeys = _productsBox.values
                  .where(
                    (product) =>
                        product.shopId == shopId &&
                        !loadedIds.contains(product.id),
                  )
                  .map(_productCacheKey)
                  .toList();
              for (final key in staleCacheKeys) {
                _productsBox.delete(key);
              }
              _products
                ..removeWhere((product) => product.shopId == shopId)
                ..addAll(products);
              for (final product in products) {
                _productsBox.put(_productCacheKey(product), product);
              }
              isFirstSnapshot = false;
              _hasLoadedInitialProductBatch = true;
              _isFetchingProducts = false;
              _productLoadError = null;
              notifyListeners();
              return;
            }

            for (final change in snapshot.docChanges) {
              final doc = change.doc;
              switch (change.type) {
                case DocumentChangeType.added:
                case DocumentChangeType.modified:
                  final data = doc.data();
                  if (data == null) continue;
                  final product = Product.fromJson({...data, 'id': doc.id});
                  final index = _products.indexWhere(
                    (existing) =>
                        existing.id == product.id && existing.shopId == shopId,
                  );
                  if (index == -1) {
                    _upsertProduct(product);
                  } else {
                    _products[index] = product;
                  }
                  _productsBox.put(_productCacheKey(product), product);
                  break;
                case DocumentChangeType.removed:
                  _products.removeWhere(
                    (existing) =>
                        existing.id == doc.id && existing.shopId == shopId,
                  );
                  _productsBox.delete('${shopId}_${doc.id}');
                  break;
              }
            }
            notifyListeners();
          },
          onError: (Object error, StackTrace stackTrace) {
            if (_shopId != shopId) return;
            debugPrint('Unable to listen for product updates: $error');
            _isFetchingProducts = false;
            _productLoadError = 'Unable to load products. Please try again.';
            notifyListeners();
          },
        );
  }

  Future<void> retryProducts() async {
    final shopId = _shopId;
    if (shopId == null || _isFetchingProducts) return;
    await _productSubscription?.cancel();
    _productSubscription = null;
    _hasLoadedInitialProductBatch = false;
    _productLoadError = null;
    _isFetchingProducts = true;
    notifyListeners();
    if (_shopId == shopId) {
      _subscribeToProducts(shopId);
    } else {
      _isFetchingProducts = false;
      notifyListeners();
    }
  }

  Future<Product> addProduct(Product product) async {
    final shopId = _shopId;
    if (shopId == null) {
      throw StateError('A business owner must be assigned to add products.');
    }

    final identity = ProductIdentity.identityFor(product);
    final identityKey = ProductIdentity.keyFor(shopId, product);
    if (!_pendingProductIdentities.add(identityKey)) {
      throw const ProductAlreadyExistsException();
    }

    try {
      for (final existing in _products) {
        if (existing.shopId == shopId && existing.identityKey == identityKey) {
          throw const ProductAlreadyExistsException();
        }
        if (existing.shopId == shopId) {
          try {
            if (ProductIdentity.identityFor(existing) == identity) {
              throw const ProductAlreadyExistsException();
            }
          } on ArgumentError {
            // Legacy products without an identity are checked by the callable lock.
          }
        }
      }

      final persistedImage = ProductImageReference.persistedReference(
        product.imagePath,
      );
      final ownedProduct = product.copyWith(
        id: _firestore.collection('products').doc().id,
        shopId: shopId,
        identityKey: identityKey,
        imagePath: persistedImage ?? '',
      );
      final productReference = _firestore
          .collection('products')
          .doc(ownedProduct.id);
      final counterReference = _firestore
          .collection('shops')
          .doc(shopId)
          .collection('usage_counters')
          .doc('products');
      final identityReference = _productIdentityReference(shopId, identityKey);

      await _firestore.runTransaction((transaction) async {
        final counterSnapshot = await transaction.get(counterReference);
        final identitySnapshot = await transaction.get(identityReference);
        final counter = counterSnapshot.data();
        if (!counterSnapshot.exists ||
            counter == null ||
            counter['shopId'] != shopId ||
            counter['schemaVersion'] != 1 ||
            counter['productCount'] is! int ||
            (counter['productCount'] as int) < 0) {
          throw StateError('Product usage metadata is missing or invalid.');
        }
        if (identitySnapshot.exists) {
          throw const ProductAlreadyExistsException();
        }

        final ownerUid = FirebaseAuth.instance.currentUser?.uid;
        if (ownerUid == null) {
          throw StateError('Sign in as the business owner to add products.');
        }
        await PlanLimitGuard.enforceCreationLimit(
          transaction: transaction,
          firestore: _firestore,
          ownerUid: ownerUid,
          shopId: shopId,
          resource: 'products',
          currentCount: counter['productCount'] as int,
        );
        final nextCount = (counter['productCount'] as int) + 1;
        final payload = ownedProduct.toJson();
        if (persistedImage == null) payload.remove('imagePath');
        transaction.set(productReference, payload);
        transaction.set(identityReference, {
          'shopId': shopId,
          'identityKey': identityKey,
          'productId': ownedProduct.id,
        });
        transaction.update(counterReference, {
          'productCount': nextCount,
          'lastMutation': 'product_create',
          'lastMutationId': ownedProduct.id,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

      if (_shopId == shopId) {
        _upsertProduct(ownedProduct);
        await _productsBox.put(_productCacheKey(ownedProduct), ownedProduct);
        notifyListeners();
      }
      return ownedProduct;
    } finally {
      _pendingProductIdentities.remove(identityKey);
    }
  }

  Future<void> updateProduct(Product product) async {
    final shopId = _shopId;
    final index = _products.indexWhere(
      (p) => p.id == product.id && p.shopId == shopId,
    );
    if (shopId == null || index == -1 || product.shopId != shopId) {
      throw StateError('Product does not belong to the assigned business.');
    }

    final identity = ProductIdentity.identityFor(product);
    final identityKey = ProductIdentity.keyFor(shopId, product);
    // ── Client-side duplicate check using in-memory cache (avoids a denied
    //    collection-level read; the transaction below enforces atomicity via
    //    the identity-key document).
    for (final existing in _products) {
      if (existing.shopId == shopId && existing.id != product.id) {
        try {
          final existingIdentity = ProductIdentity.identityFor(existing);
          if (existingIdentity == identity) {
            throw const ProductAlreadyExistsException();
          }
        } on ArgumentError {
          // Skip products that cannot produce a valid identity.
        }
      }
    }

    final existingProduct = _products[index];
    final persistedImage =
        ProductImageReference.persistedReference(product.imagePath) ??
        ProductImageReference.persistedReference(existingProduct.imagePath);
    final updatedProduct = product.copyWith(
      identityKey: identityKey,
      imagePath: persistedImage ?? '',
    );
    final productReference = _firestore.collection('products').doc(product.id);
    final newIdentityReference = _productIdentityReference(shopId, identityKey);
    await _firestore.runTransaction((transaction) async {
      final productSnapshot = await transaction.get(productReference);
      if (!productSnapshot.exists) {
        throw StateError('The product no longer exists.');
      }

      final oldIdentityKey = productSnapshot.data()?['identityKey'] as String?;
      final oldIdentityReference = oldIdentityKey == null
          ? null
          : _productIdentityReference(shopId, oldIdentityKey);
      final newIdentitySnapshot = await transaction.get(newIdentityReference);
      final oldIdentitySnapshot =
          oldIdentityReference == null ||
              oldIdentityReference.path == newIdentityReference.path
          ? null
          : await transaction.get(oldIdentityReference);

      if (newIdentitySnapshot.exists &&
          newIdentitySnapshot.data()?['productId'] != product.id) {
        throw const ProductAlreadyExistsException();
      }
      if (oldIdentitySnapshot?.exists == true &&
          oldIdentitySnapshot?.data()?['productId'] != product.id) {
        throw StateError('The existing product identity is inconsistent.');
      }

      if (oldIdentitySnapshot?.exists == true) {
        transaction.delete(oldIdentityReference!);
      }
      if (!newIdentitySnapshot.exists) {
        transaction.set(newIdentityReference, {
          'shopId': shopId,
          'identityKey': identityKey,
          'productId': product.id,
        });
      }
      final updatedData = updatedProduct.toJson();
      if (persistedImage == null) {
        updatedData['imagePath'] = FieldValue.delete();
      } else {
        updatedData['imagePath'] = persistedImage;
      }
      transaction.update(productReference, updatedData);
    });
    if (_shopId != shopId) return;
    _products[index] = updatedProduct;
    await _productsBox.put(_productCacheKey(updatedProduct), updatedProduct);
    notifyListeners();
  }

  Future<void> deleteProduct(String id) async {
    final shopId = _shopId;
    final product = _products.cast<Product?>().firstWhere(
      (p) => p?.id == id && p?.shopId == shopId,
      orElse: () => null,
    );
    if (shopId == null || product == null) {
      throw StateError('Product does not belong to the assigned business.');
    }

    final productReference = _firestore.collection('products').doc(id);
    final counterReference = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('usage_counters')
        .doc('products');
    final archiveReference = _firestore
        .collection('subscription_resource_archives')
        .doc('$shopId-product-$id');

    await _firestore.runTransaction((transaction) async {
      final productSnapshot = await transaction.get(productReference);
      final counterSnapshot = await transaction.get(counterReference);
      final archiveSnapshot = await transaction.get(archiveReference);
      final persistedProduct = productSnapshot.data();
      final counter = counterSnapshot.data();
      if (!productSnapshot.exists ||
          persistedProduct == null ||
          persistedProduct['shopId'] != shopId ||
          !counterSnapshot.exists ||
          counter == null ||
          counter['shopId'] != shopId ||
          counter['schemaVersion'] != 1 ||
          counter['productCount'] is! int ||
          (counter['productCount'] as int) < 1) {
        throw StateError('Product or usage metadata is missing or invalid.');
      }
      if (archiveSnapshot.exists) {
        throw StateError('Product deletion has already been recorded.');
      }
      final identityKey = persistedProduct['identityKey'] as String? ?? '';
      final identityReference = identityKey.isEmpty
          ? null
          : _productIdentityReference(shopId, identityKey);
      final identitySnapshot = identityReference == null
          ? null
          : await transaction.get(identityReference);
      if (identityKey.isNotEmpty &&
          (!identitySnapshot!.exists ||
              identitySnapshot.data()?['productId'] != id)) {
        throw StateError('Product identity metadata is inconsistent.');
      }

      transaction.set(archiveReference, {
        'shopId': shopId,
        'resourceType': 'product',
        'resourceId': id,
        'data': persistedProduct,
        'deletedAt': FieldValue.serverTimestamp(),
      });
      transaction.delete(productReference);
      if (identityReference != null) transaction.delete(identityReference);
      transaction.update(counterReference, {
        'productCount': (counter['productCount'] as int) - 1,
        'lastMutation': 'product_delete',
        'lastMutationId': id,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    if (_shopId != shopId) return;
    _products.removeWhere((item) => item.id == id && item.shopId == shopId);
    await _productsBox.delete(_productCacheKey(product));
    notifyListeners();
  }

  // -----------------------------
  // PURCHASE METHODS
  // -----------------------------
  DocumentSnapshot? _lastPurchaseDoc;
  bool _hasMorePurchases = true;
  bool _isFetchingPurchases = false;

  bool get hasMorePurchases => _hasMorePurchases;

  Future<void> loadMorePurchases() async {
    final shopId = _shopId;
    if (shopId == null || _isFetchingPurchases || !_hasMorePurchases) return;

    _isFetchingPurchases = true;

    Query query = _firestore
        .collection("purchase_invoices")
        .where('shopId', isEqualTo: shopId)
        .orderBy("createdAt", descending: true)
        .limit(20);

    if (_lastPurchaseDoc != null) {
      query = query.startAfterDocument(_lastPurchaseDoc!);
    }

    final snapshot = await query.get();
    if (_shopId != shopId) return;

    if (snapshot.docs.isNotEmpty) {
      _lastPurchaseDoc = snapshot.docs.last;

      for (var doc in snapshot.docs) {
        final invoice = PurchaseInvoice.fromJson({
          ...doc.data() as Map<String, dynamic>,
          'id': doc.id,
        });

        _purchaseBox.put(_purchaseCacheKey(invoice), invoice);

        if (!_purchases.any((p) => p.id == invoice.id && p.shopId == shopId)) {
          _purchases.add(invoice);
        }
      }
    }

    if (snapshot.docs.length < 20) {
      _hasMorePurchases = false;
    }

    _isFetchingPurchases = false;

    notifyListeners();
  }

  Future<void> addPurchase(PurchaseInvoice invoice) async {
    final shopId = _shopId;
    if (shopId == null) {
      throw StateError(
        'A business owner must be assigned to record purchases.',
      );
    }
    invoice.shopId = shopId;
    for (final item in invoice.items) {
      _getOwnedProduct(item.productId);
    }

    await FirestoreInvoiceTransactions.createPurchaseInvoice(
      shopId: shopId,
      invoice: PurchaseInvoiceData(
        id: invoice.id,
        payload: invoice.toJson(),
        payloadHash: jsonEncode(invoice.toJson()),
      ),
    );
    _purchases.add(invoice);
    _purchaseBox.put(_purchaseCacheKey(invoice), invoice);
    notifyListeners();
  }

  Future<void> updatePurchase(
    PurchaseInvoice newInvoice,
    PurchaseInvoice oldInvoice,
  ) async {
    final shopId = _shopId;
    if (shopId == null ||
        oldInvoice.shopId != shopId ||
        (newInvoice.shopId != null && newInvoice.shopId != shopId)) {
      throw StateError('Purchase does not belong to the assigned business.');
    }
    newInvoice.shopId = shopId;
    for (final item in [...oldInvoice.items, ...newInvoice.items]) {
      _getOwnedProduct(item.productId);
    }

    await FirestoreInvoiceTransactions.updatePurchaseInvoice(
      shopId: shopId,
      newInvoice: PurchaseInvoiceData(
        id: newInvoice.id,
        payload: newInvoice.toJson(),
        payloadHash: jsonEncode(newInvoice.toJson()),
      ),
      oldInvoice: PurchaseInvoiceData(
        id: oldInvoice.id,
        payload: oldInvoice.toJson(),
        payloadHash: jsonEncode(oldInvoice.toJson()),
      ),
    );

    _purchaseBox.put(_purchaseCacheKey(newInvoice), newInvoice);

    final index = _purchases.indexWhere((p) => p.id == newInvoice.id);
    if (index != -1) {
      _purchases[index] = newInvoice;
    }

    notifyListeners();
  }

  Future<void> deletePurchase(String id) async {
    final invoice = _getOwnedPurchase(id);

    if (invoice != null && invoice.shopId == _shopId) {
      await FirestoreInvoiceTransactions.deleteInvoice(
        shopId: _shopId!,
        collectionName: 'purchase_invoices',
        invoiceId: id,
      );

      _purchases.removeWhere((p) => p.id == id);
      _purchaseBox.delete(_purchaseCacheKey(invoice));

      notifyListeners();
    }
  }

  Future<void> updatePurchasePayments(PurchaseInvoice invoice) async {
    if (_shopId == null || invoice.shopId != _shopId) {
      throw StateError('Purchase does not belong to the assigned business.');
    }
    // -----------------------------
    // Update Hive
    // -----------------------------
    _purchaseBox.put(_purchaseCacheKey(invoice), invoice);

    // -----------------------------
    // Update memory
    // -----------------------------
    final index = _purchases.indexWhere((p) => p.id == invoice.id);

    if (index != -1) {
      _purchases[index] = invoice;
    }

    notifyListeners();

    // -----------------------------
    // Update Firestore
    // -----------------------------
    await _firestore.collection('purchase_invoices').doc(invoice.id).update({
      'payments': invoice.payments.map((p) => p.toJson()).toList(),
      'paidAmount': invoice.paidAmount,
      'pendingAmount': invoice.pendingAmount,
    });
  }

  // -----------------------------
  // CART MANAGEMENT
  // -----------------------------
  void addToCart(Product product) {
    final productIndex = _products.indexWhere((p) => p.id == product.id);

    if (productIndex == -1) return;

    final inventoryProduct = _products[productIndex];

    if (inventoryProduct.isOutOfStock) return;

    inventoryProduct.quantity -= 1;

    final existing = _cart.where((item) => item.productId == product.id);

    if (existing.isNotEmpty) {
      existing.first.quantity += 1;

      existing.first.total = existing.first.quantity * existing.first.unitPrice;
    } else {
      _cart.add(
        PurchaseItem(
          productId: product.id,
          quantity: 1,
          unitPrice: product.sellingPrice,
          gstPercentage: 0,
          total: product.sellingPrice,
        ),
      );
    }

    notifyListeners();
  }

  void removeFromCart(String productId) {
    final cartItem = _cart.firstWhere((item) => item.productId == productId);

    final productIndex = _products.indexWhere((p) => p.id == productId);

    if (productIndex != -1) {
      _products[productIndex].quantity += cartItem.quantity;
    }

    _cart.removeWhere((item) => item.productId == productId);

    notifyListeners();
  }

  void clearCart() {
    for (var item in _cart) {
      final productIndex = _products.indexWhere((p) => p.id == item.productId);

      if (productIndex != -1) {
        _products[productIndex].quantity += item.quantity;
      }
    }
    _cart.clear();

    notifyListeners();
  }

  List<PurchaseItem> detachCartPreservingStock() {
    final items = _cart.map((item) => item.copyWith()).toList();
    _cart.clear();
    notifyListeners();
    return items;
  }

  void replaceCartPreservingStock(Iterable<PurchaseItem> items) {
    _cart
      ..clear()
      ..addAll(items.map((item) => item.copyWith()));
    notifyListeners();
  }

  void releaseReservedCartItems(Iterable<PurchaseItem> items) {
    for (final item in items) {
      final productIndex = _products.indexWhere(
        (product) => product.id == item.productId,
      );
      if (productIndex != -1) {
        _products[productIndex].quantity += item.quantity;
      }
    }
    notifyListeners();
  }

  void decreaseCartItem(String productId) {
    final cartItem = _cart.firstWhere((item) => item.productId == productId);

    final productIndex = _products.indexWhere((p) => p.id == productId);

    if (productIndex == -1) return;

    final product = _products[productIndex];

    if (cartItem.quantity > 1) {
      cartItem.quantity -= 1;

      cartItem.total = cartItem.quantity * cartItem.unitPrice;
    } else {
      _cart.remove(cartItem);
    }

    // 🔼 Restore stock
    product.quantity += 1;

    notifyListeners();
  }

  void clearCartAfterBill() {
    for (var product in _products) {
      _productsBox.put(_productCacheKey(product), product);
    }
    _cart.clear();

    notifyListeners();
  }

  Future<void> addSalesInvoice(SalesInvoice invoice) async {
    final shopId = _shopId;
    if (shopId == null ||
        (invoice.shopId != null && invoice.shopId != shopId)) {
      throw StateError('A business owner must be assigned to record sales.');
    }
    invoice.shopId = shopId;
    for (final item in invoice.items) {
      _getOwnedProduct(item.productId);
    }

    // 1️⃣ Save invoice locally
    _salesBox.put(_saleCacheKey(invoice), invoice);
    upsertSalesInvoiceById(_sales, invoice, insertAtFront: true);
    notifyListeners();

    notifyListeners();
  }

  // ✅ FIXED: Delete invoice and restore stock
  Future<void> deleteSalesInvoice(String invoiceId) async {
    final invoice = _getOwnedSale(invoiceId);

    if (invoice != null && invoice.shopId == _shopId) {
      await FirestoreInvoiceTransactions.deleteInvoice(
        shopId: _shopId!,
        collectionName: 'invoices',
        invoiceId: invoiceId,
      );
      _sales.removeWhere((s) => s.id == invoiceId);
      _salesBox.delete('${_shopId}_$invoiceId');
      notifyListeners();
    }
  }

  Map<String, double> getTopDealers() {
    final Map<String, double> dealerSales = {};

    for (var sale in sales) {
      if (sale.invoiceType != "B2B") continue;

      final dealer = sale.customerName;

      if (dealerSales.containsKey(dealer)) {
        dealerSales[dealer] = dealerSales[dealer]! + sale.grandTotal;
      } else {
        dealerSales[dealer] = sale.grandTotal;
      }
    }

    final sorted = dealerSales.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Map.fromEntries(sorted.take(5));
  }

  // -----------------------------
  // SALES SUMMARY
  // -----------------------------
  SalesSummary generateSalesSummary() {
    final now = DateTime.now();

    final startOfToday = DateTime(now.year, now.month, now.day);
    final startOfWeek = startOfToday.subtract(Duration(days: now.weekday - 1));
    final startOfMonth = DateTime(now.year, now.month);
    final startOfYear = DateTime(now.year);

    double todaySales = 0;
    double weekSales = 0;
    double monthSales = 0;
    double yearSales = 0;

    int todayItems = 0;
    int weekItems = 0;
    int monthItems = 0;
    int yearItems = 0;

    for (var sale in sales) {
      final saleDate = sale.date;

      if (saleDate.isAfter(startOfToday.subtract(const Duration(seconds: 1)))) {
        todaySales += sale.grandTotal;
        todayItems += sale.totalItems;
      }

      if (saleDate.isAfter(startOfWeek.subtract(const Duration(seconds: 1)))) {
        weekSales += sale.grandTotal;
        weekItems += sale.totalItems;
      }

      if (saleDate.isAfter(startOfMonth.subtract(const Duration(seconds: 1)))) {
        monthSales += sale.grandTotal;
        monthItems += sale.totalItems;
      }

      if (saleDate.isAfter(startOfYear.subtract(const Duration(seconds: 1)))) {
        yearSales += sale.grandTotal;
        yearItems += sale.totalItems;
      }
    }

    return SalesSummary(
      todaySales: todaySales,
      weekSales: weekSales,
      monthSales: monthSales,
      yearSales: yearSales,
      todayItems: todayItems,
      weekItems: weekItems,
      monthItems: monthItems,
      yearItems: yearItems,
      topSellingProducts: getTopSellingProducts(),
    );
  }

  // -----------------------------
  // Analytics
  // -----------------------------

  SalesAnalytics generateSalesAnalytics() {
    final now = DateTime.now();

    double today = 0;
    double week = 0;
    double month = 0;
    double year = 0;

    for (var sale in _sales) {
      final date = sale.date;

      if (date.year == now.year) {
        year += sale.grandTotal;

        if (date.month == now.month) {
          month += sale.grandTotal;

          if (date.day == now.day) {
            today += sale.grandTotal;
          }
        }

        if (date.isAfter(now.subtract(const Duration(days: 7))) &&
            date.isBefore(now.add(const Duration(days: 1)))) {
          week += sale.grandTotal;
        }
      }
    }

    return SalesAnalytics(
      today: today,
      yesterday: 0,
      week: week,
      month: month,
      year: year,
    );
  }

  List<SalesInvoice> getSalesBetween(DateTime start, DateTime end) {
    return _sales.where((sale) {
      return sale.date.isAfter(start.subtract(const Duration(days: 1))) &&
          sale.date.isBefore(end.add(const Duration(days: 1)));
    }).toList();
  }

  Map<DateTime, double> getDailySalesTrend(DateTime start, DateTime end) {
    final sales = getSalesBetween(start, end);

    Map<DateTime, double> trend = {};

    for (var sale in sales) {
      final day = DateTime(sale.date.year, sale.date.month, sale.date.day);

      trend[day] = (trend[day] ?? 0) + sale.grandTotal;
    }

    return trend;
  }

  double getSameDayLastYearSales() {
    final now = DateTime.now();
    final lastYear = DateTime(now.year - 1, now.month, now.day);

    return _sales
        .where(
          (sale) =>
              sale.date.year == lastYear.year &&
              sale.date.month == lastYear.month &&
              sale.date.day == lastYear.day,
        )
        .fold(0, (sun, sale) => sun + sale.grandTotal);
  }

  List<SalesInvoice> getSalesByDateRange(DateTimeRange range) {
    return sales.where((sale) {
      return sale.date.isAfter(range.start.subtract(const Duration(days: 1))) &&
          sale.date.isBefore(range.end.add(const Duration(days: 1)));
    }).toList();
  }

  double getSameMonthLastYearSales() {
    final now = DateTime.now();

    return _sales
        .where(
          (sale) =>
              sale.date.year == now.year - 1 && sale.date.month == now.month,
        )
        .fold(0, (sun, sale) => sun + sale.grandTotal);
  }

  List<Product> get lowStockProducts => lowStockProductsFor(_products);

  List<MapEntry<Product?, int>> getTopSellingProducts({
    List<SalesInvoice>? sales,
  }) {
    Map<String, int> productSales = {};

    for (var sale in sales ?? _sales) {
      for (var item in sale.items) {
        productSales[item.productId] =
            ((productSales[item.productId] ?? 0) + item.quantity);
      }
    }

    final sorted = productSales.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return sorted.take(5).map((entry) {
      final product = getProductById(entry.key);
      return MapEntry(product, entry.value);
    }).toList();
  }

  Map<DateTime, double> generateSalesTrend(DateTimeRange range) {
    final Map<DateTime, double> trend = {};

    for (var sale in _sales) {
      if (sale.date.isAfter(range.start.subtract(const Duration(days: 1))) &&
          sale.date.isBefore(range.end.add(const Duration(days: 1)))) {
        final dateKey = DateTime(
          sale.date.year,
          sale.date.month,
          sale.date.day,
        );

        trend.update(
          dateKey,
          (value) => value + sale.grandTotal,
          ifAbsent: () => sale.grandTotal,
        );
      }
    }

    return trend;
  }

  Future<void> generatePdfReport(DateTimeRange range) async {
    final pdf = pw.Document();
    final trend = generateSalesTrend(range);

    pdf.addPage(
      pw.Page(
        build: (pw.Context context) {
          return pw.Column(
            children: [
              pw.Text("Sales Report", style: pw.TextStyle(fontSize: 22)),
              pw.SizedBox(height: 20),
              ...trend.entries.map(
                (e) => pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("${e.key.toLocal()}"),
                    pw.Text("₹ ${e.value.toStringAsFixed(2)}"),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );

    await Printing.layoutPdf(onLayout: (format) async => pdf.save());
  }

  Future<void> generateFinancialPdfReport(DateTimeRange range) async {
    final pdf = pw.Document();

    final totalSales = getTotalSales(range);
    final totalPurchase = getTotalPurchase(range);
    final profit = totalSales - totalPurchase;

    pdf.addPage(
      pw.Page(
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text("Financial Report", style: pw.TextStyle(fontSize: 24)),
              pw.SizedBox(height: 20),
              pw.Text("Total Sales: ₹${totalSales.toStringAsFixed(2)}"),
              pw.Text("Total Purchase: ₹${totalPurchase.toStringAsFixed(2)}"),
              pw.Text("Net Profit: ₹${profit.toStringAsFixed(2)}"),
            ],
          );
        },
      ),
    );

    await Printing.layoutPdf(onLayout: (format) async => pdf.save());
  }

  Future<void> generateExcelReport(DateTimeRange range) async {
    final excel = Excel.createExcel();
    final sheet = excel['Sales Report'];

    final trend = generateFinancialTrend(range);

    sheet.appendRow([
      TextCellValue("Date"),
      TextCellValue("Sales"),
      TextCellValue("Purchase"),
      TextCellValue("Profit"),
    ]);

    final sortedEntries = trend.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    for (var entry in sortedEntries) {
      final sales = entry.value["sales"] ?? 0;
      final purchase = entry.value["purchase"] ?? 0;
      final profit = sales - purchase;

      sheet.appendRow([
        TextCellValue("${entry.key.day}-${entry.key.month}-${entry.key.year}"),
        DoubleCellValue(sales),
        DoubleCellValue(purchase),
        DoubleCellValue(profit),
      ]);
    }

    final fileBytes = excel.encode();

    if (fileBytes == null) {
      print("Excel encoding failed");
      return;
    }

    final directory = await getApplicationDocumentsDirectory();
    final filePath = "${directory.path}/sales_report.xlsx";

    final file = File(filePath);
    await file.writeAsBytes(fileBytes);

    print("Excel saved at: $filePath");
  }

  double compareWithLastYear(DateTimeRange range) {
    final lastYearRange = DateTimeRange(
      start: DateTime(range.start.year - 1, range.start.month, range.start.day),
      end: DateTime(range.end.year - 1, range.end.month, range.end.day),
    );

    final lastYearSales = generateSalesTrend(
      lastYearRange,
    ).values.fold(0.0, (sun, e) => sun + e);

    final currentSales = generateSalesTrend(
      range,
    ).values.fold(0.0, (sun, e) => sun + e);

    return currentSales - lastYearSales;
  }

  double getTotalSales(DateTimeRange range) {
    return _sales
        .where(
          (sale) =>
              sale.date.isAfter(
                range.start.subtract(const Duration(days: 1)),
              ) &&
              sale.date.isBefore(range.end.add(const Duration(days: 1))),
        )
        .fold(0.0, (sun, sale) => sun + sale.grandTotal);
  }

  double getTotalPurchase(DateTimeRange range) {
    return _purchases
        .where(
          (purchase) =>
              purchase.createdAt.isAfter(
                range.start.subtract(const Duration(days: 1)),
              ) &&
              purchase.createdAt.isBefore(
                range.end.add(const Duration(days: 1)),
              ),
        )
        .fold(0.0, (sun, purchase) => sun + purchase.grandTotal);
  }

  double getNetProfit(DateTimeRange range) {
    return getTotalSales(range) - getTotalPurchase(range);
  }

  Map<DateTime, Map<String, double>> generateFinancialTrend(
    DateTimeRange range,
  ) {
    final Map<DateTime, Map<String, double>> trend = {};

    for (var sale in _sales) {
      if (_isInRange(sale.date, range)) {
        final date = _normalizeDate(sale.date);

        trend.putIfAbsent(date, () => {"sales": 0, "purchase": 0});

        trend[date]!["sales"] = trend[date]!["sales"]! + sale.grandTotal;
      }
    }

    for (var purchase in _purchases) {
      if (_isInRange(purchase.createdAt, range)) {
        final date = _normalizeDate(purchase.createdAt);

        trend.putIfAbsent(date, () => {"sales": 0, "purchase": 0});

        trend[date]!["purchase"] =
            trend[date]!["purchase"]! + purchase.grandTotal;
      }
    }

    return trend;
  }

  bool _isInRange(DateTime date, DateTimeRange range) {
    return date.isAfter(range.start.subtract(const Duration(days: 1))) &&
        date.isBefore(range.end.add(const Duration(days: 1)));
  }

  DateTime _normalizeDate(DateTime date) {
    return DateTime(date.year, date.month, date.day);
  }

  Map<DateTime, double> generateSalesTrendByResolution(String resolution) {
    final Map<DateTime, double> trend = {};

    for (var sale in _sales) {
      final date = sale.date;
      DateTime key;

      if (resolution == "year") {
        key = DateTime(date.year);
      } else if (resolution == "month") {
        key = DateTime(date.year, date.month);
      } else {
        key = DateTime(date.year, date.month, date.day);
      }

      trend[key] = (trend[key] ?? 0) + sale.grandTotal;
    }

    return trend;
  }

  Future<void> generateBranchExcelReport({
    required String branch,
    required DateTimeRange range,
  }) async {
    final excel = Excel.createExcel();
    final sheet = excel['${branch} Report'];

    List<SalesInvoice> sales = _sales.where((sale) {
      if (branch == "KCP" || branch == "TGSoft" || branch.isNotEmpty) {
        return _isInRange(sale.date, range);
      }
      return false;
    }).toList();

    double totalSales = sales.fold(0, (sum, s) => sum + s.grandTotal);
    double totalPurchase = 0;

    if (branch == "OST") {
      totalPurchase = _purchases
          .where((p) => _isInRange(p.createdAt, range))
          .fold(0, (sum, p) => sum + p.grandTotal);
    }

    sheet.appendRow([TextCellValue("${branch} Business Report")]);
    sheet.appendRow([
      TextCellValue("Period:"),
      TextCellValue(
        "${range.start.day}-${range.start.month}-${range.start.year}"
        " to "
        "${range.end.day}-${range.end.month}-${range.end.year}",
      ),
    ]);
    sheet.appendRow([]);
    sheet.appendRow([TextCellValue("SUMMARY")]);
    sheet.appendRow([
      TextCellValue("Total Sales"),
      DoubleCellValue(totalSales),
    ]);

    if (branch == "OST") {
      sheet.appendRow([
        TextCellValue("Total Purchases"),
        DoubleCellValue(totalPurchase),
      ]);
      sheet.appendRow([
        TextCellValue("Est. Profit"),
        DoubleCellValue(totalSales - totalPurchase),
      ]);
    }

    sheet.appendRow([]);

    if (branch == "OST") {
      sheet.appendRow([
        TextCellValue("Invoice No"),
        TextCellValue("Customer"),
        TextCellValue("Phone"),
        TextCellValue("Date"),
        TextCellValue("Amount"),
      ]);
    } else {
      sheet.appendRow([
        TextCellValue("Invoice No"),
        TextCellValue("Customer"),
        TextCellValue("Phone"),
        TextCellValue("Date"),
        TextCellValue("Amount"),
      ]);
    }

    for (var sale in sales..sort((a, b) => b.date.compareTo(a.date))) {
      sheet.appendRow([
        TextCellValue(sale.invoiceNumber),
        TextCellValue(sale.customerName),
        TextCellValue(sale.customerPhone),
        TextCellValue("${sale.date.day}-${sale.date.month}-${sale.date.year}"),
        DoubleCellValue(sale.grandTotal),
      ]);
    }

    final fileBytes = excel.encode();
    if (fileBytes == null) return;

    final directory = await getApplicationDocumentsDirectory();
    final filePath = "${directory.path}/${branch}_report.xlsx";
    await File(filePath).writeAsBytes(fileBytes);

    print("Excel saved at: $filePath");
  }

  // ─────────────────────────────────────────────────────────────────────────────
  // CUSTOMER DATA EXPORT
  // ─────────────────────────────────────────────────────────────────────────────
  Future<List<Map<String, dynamic>>> _fetchCustomerDataFromFirestore(
    String branch, {
    String? shopId,
  }) async {
    final targetShopId = shopId ?? _shopId;
    if (targetShopId == null || targetShopId != _shopId) {
      return const [];
    }
    final snapshot = await _firestore
        .collection('invoices')
        .where('shopId', isEqualTo: targetShopId)
        .get();
    final invoiceType =
        (branch == "OST" || branch.toLowerCase().contains("b2b"))
        ? "B2B"
        : "B2C";

    final Map<String, Map<String, dynamic>> customerMap = {};

    for (var doc in snapshot.docs) {
      final data = doc.data();
      if (data['invoiceType'] != invoiceType) continue;
      final phone = data['customerPhone'] ?? '';

      String kidsDobStr = '';
      final rawDob = data['kidsDob'];
      if (rawDob is Timestamp) {
        final dt = rawDob.toDate();
        kidsDobStr =
            "${dt.day.toString().padLeft(2, '0')}-"
            "${dt.month.toString().padLeft(2, '0')}-"
            "${dt.year}";
      } else if (rawDob is String) {
        kidsDobStr = rawDob;
      }

      customerMap[phone] = {
        'customerName': data['customerName'] ?? '',
        'customerPhone': phone,
        'customerAddress': data['customerAddress'] ?? '',
        'kidsName': data['kidsName'] ?? '',
        'kidsDob': kidsDobStr,
      };
    }

    return customerMap.values.toList()..sort(
      (a, b) =>
          (a['customerName'] as String).compareTo(b['customerName'] as String),
    );
  }

  Future<void> generateCustomerExcelReport(String branch) async {
    final customers = await _fetchCustomerDataFromFirestore(
      branch,
      shopId: _shopId,
    );

    final excel = Excel.createExcel();
    final sheet = excel['${branch} Customers'];

    sheet.appendRow([
      TextCellValue("Customer Name"),
      TextCellValue("Phone"),
      TextCellValue("customerAddress"),
      TextCellValue("Kids Name"),
      TextCellValue("Kids DOB"),
    ]);

    for (var c in customers) {
      sheet.appendRow([
        TextCellValue(c['customerName']),
        TextCellValue(c['customerPhone']),
        TextCellValue(c['customerAddress']),
        TextCellValue(c['kidsName']),
        TextCellValue(c['kidsDob']),
      ]);
    }

    final fileBytes = excel.encode();
    if (fileBytes == null) return;

    final directory = Directory('/storage/emulated/0/Download');

    final filePath = "${directory.path}/${branch}_customers.xlsx";

    await File(filePath).writeAsBytes(fileBytes);

    print("Saved: $filePath");
  }

  Future<void> generateCustomerPdfReport(
    String branch, {
    String? shopId,
  }) async {
    final customers = await _fetchCustomerDataFromFirestore(
      branch,
      shopId: shopId,
    );
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        build: (context) => [
          pw.Text(
            "$branch Customer List",
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            "Total: ${customers.length} customers",
            style: const pw.TextStyle(fontSize: 12),
          ),
          pw.SizedBox(height: 16),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey300),
            columnWidths: {
              0: const pw.FlexColumnWidth(2),
              1: const pw.FlexColumnWidth(2),
              2: const pw.FlexColumnWidth(3),
              3: const pw.FlexColumnWidth(2),
              4: const pw.FlexColumnWidth(2),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  _pdfCell("Customer Name", bold: true),
                  _pdfCell("Phone", bold: true),
                  _pdfCell("customerAddress", bold: true),
                  _pdfCell("Kids Name", bold: true),
                  _pdfCell("Kids DOB", bold: true),
                ],
              ),
              ...customers.map(
                (c) => pw.TableRow(
                  children: [
                    _pdfCell(c['customerName']),
                    _pdfCell(c['customerPhone']),
                    _pdfCell(c['customerAddress']),
                    _pdfCell(c['kidsName']),
                    _pdfCell(c['kidsDob']),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );

    await Printing.layoutPdf(onLayout: (format) async => pdf.save());
  }

  pw.Widget _pdfCell(String text, {bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(6),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 10,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  // Future<void> generateBranchReport({
  //   required String branch,
  //   required DateTimeRange range,
  // }) async {
  //   final pdf = pw.Document();
  //
  //   List<SalesInvoice> sales = _salesBox.values.where((sale) {
  //     if (branch == legacyBranch) {
  //       return sale.invoiceType == "B2C" && _isInRange(sale.date, range);
  //     }
  //     if (branch == "OST") {
  //       return sale.invoiceType == "B2B" && _isInRange(sale.date, range);
  //     }
  //     return false;
  //   }).toList();
  //
  //   double totalSales = sales.fold(0, (sum, sale) => sum + sale.grandTotal);
  //   double totalPurchase = 0;
  //
  //   if (branch == "OST") {
  //     totalPurchase = _purchaseBox.values
  //         .where((p) => _isInRange(p.createdAt, range))
  //         .fold(0, (sum, p) => sum + p.grandTotal);
  //   }
  //
  //   double profit = totalSales - totalPurchase;
  //
  //   final lastYearRange = DateTimeRange(
  //     start: DateTime(range.start.year - 1, range.start.month, range.start.day),
  //     end: DateTime(range.end.year - 1, range.end.month, range.end.day),
  //   );
  //
  //   double lastYearSales = _salesBox.values
  //       .where((sale) {
  //         if (branch == legacyBranch) {
  //           return sale.invoiceType == "B2C" &&
  //               _isInRange(sale.date, lastYearRange);
  //         }
  //         if (branch == "OST") {
  //           return sale.invoiceType == "B2B" &&
  //               _isInRange(sale.date, lastYearRange);
  //         }
  //         return false;
  //       })
  //       .fold(0, (sum, sale) => sum + sale.grandTotal);
  //
  //   double lastYearComparison = totalSales - lastYearSales;
  //
  //   final topProducts = getTopSellingProducts();
  //
  //   pdf.addPage(
  //     pw.MultiPage(
  //       build: (context) => [
  //         pw.Text(
  //           "$branch Business Report",
  //           style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
  //         ),
  //         pw.SizedBox(height: 10),
  //         pw.Text(
  //           "Period: ${range.start.day}-${range.start.month}-${range.start.year}"
  //           " to "
  //           "${range.end.day}-${range.end.month}-${range.end.year}",
  //         ),
  //         pw.SizedBox(height: 20),
  //         pw.Text("Financial Summary", style: pw.TextStyle(fontSize: 18)),
  //         pw.SizedBox(height: 10),
  //         pw.Table(
  //           border: pw.TableBorder.all(),
  //           children: [
  //             _row("Total Sales", totalSales),
  //             if (branch == "OST") _row("Total Purchases", totalPurchase),
  //             if (branch == "OST") _row("Estimated Profit", profit),
  //             _row("Last Year Comparison", lastYearComparison),
  //           ],
  //         ),
  //         pw.SizedBox(height: 20),
  //         pw.Text("Top Selling Products", style: pw.TextStyle(fontSize: 18)),
  //         pw.SizedBox(height: 10),
  //         pw.Table(
  //           border: pw.TableBorder.all(),
  //           children: [
  //             pw.TableRow(
  //               children: [
  //                 pw.Padding(
  //                   padding: const pw.EdgeInsets.all(6),
  //                   child: pw.Text("Product"),
  //                 ),
  //                 pw.Padding(
  //                   padding: const pw.EdgeInsets.all(6),
  //                   child: pw.Text("Quantity Sold"),
  //                 ),
  //               ],
  //             ),
  //             ...topProducts.map((entry) {
  //               return pw.TableRow(
  //                 children: [
  //                   pw.Padding(
  //                     padding: const pw.EdgeInsets.all(6),
  //                     child: pw.Text(entry.key?.name ?? "Unknown"),
  //                   ),
  //                   pw.Padding(
  //                     padding: const pw.EdgeInsets.all(6),
  //                     child: pw.Text(entry.value.toString()),
  //                   ),
  //                 ],
  //               );
  //             }),
  //           ],
  //         ),
  //         pw.SizedBox(height: 20),
  //         pw.Text("Sales Details", style: pw.TextStyle(fontSize: 18)),
  //         pw.SizedBox(height: 10),
  //         pw.Table(
  //           border: pw.TableBorder.all(),
  //           children: [
  //             pw.TableRow(
  //               children: [
  //                 pw.Padding(
  //                   padding: const pw.EdgeInsets.all(6),
  //                   child: pw.Text("Invoice"),
  //                 ),
  //                 pw.Padding(
  //                   padding: const pw.EdgeInsets.all(6),
  //                   child: pw.Text("Customer"),
  //                 ),
  //                 pw.Padding(
  //                   padding: const pw.EdgeInsets.all(6),
  //                   child: pw.Text("Date"),
  //                 ),
  //                 pw.Padding(
  //                   padding: const pw.EdgeInsets.all(6),
  //                   child: pw.Text("Amount"),
  //                 ),
  //               ],
  //             ),
  //             ...sales.map((sale) {
  //               return pw.TableRow(
  //                 children: [
  //                   pw.Padding(
  //                     padding: const pw.EdgeInsets.all(6),
  //                     child: pw.Text(sale.invoiceNumber),
  //                   ),
  //                   pw.Padding(
  //                     padding: const pw.EdgeInsets.all(6),
  //                     child: pw.Text(sale.customerName),
  //                   ),
  //                   pw.Padding(
  //                     padding: const pw.EdgeInsets.all(6),
  //                     child: pw.Text(
  //                       "${sale.date.day}/${sale.date.month}/${sale.date.year}",
  //                     ),
  //                   ),
  //                   pw.Padding(
  //                     padding: const pw.EdgeInsets.all(6),
  //                     child: pw.Text(
  //                       "Rs.${sale.grandTotal.toStringAsFixed(2)}",
  //                     ),
  //                   ),
  //                 ],
  //               );
  //             }),
  //           ],
  //         ),
  //       ],
  //     ),
  //   );
  //
  //   await Printing.layoutPdf(onLayout: (format) async => pdf.save());
  // }

  Future<void> generateBranchReport({
    required String branch,
    required DateTimeRange range,
    String? shopId,
  }) async {
    final pdf = pw.Document();

    final targetShopId = shopId ?? _shopId;
    if (targetShopId == null || targetShopId != _shopId) return;
    final sales = _sales
        .where(
          (sale) => sale.shopId == targetShopId && _isInRange(sale.date, range),
        )
        .toList();

    final lastYearRange = DateTimeRange(
      start: DateTime(range.start.year - 1, range.start.month, range.start.day),
      end: DateTime(range.end.year - 1, range.end.month, range.end.day),
    );

    final lastYearSalesList = _sales
        .where(
          (sale) =>
              sale.shopId == targetShopId &&
              _isInRange(sale.date, lastYearRange),
        )
        .toList();

    // ── Fetch net amounts (subtotal - discount + gst) from Firestore ──
    final Map<String, double> netAmounts = await _fetchNetAmountsFor([
      ...sales,
      ...lastYearSalesList,
    ]);

    double totalSales = sales.fold(
      0,
      (sum, sale) =>
          sum + (netAmounts[sale.id] ?? (sale.grandTotal + sale.discount)),
    );

    double totalPurchase = 0;
    if (branch == "OST") {
      totalPurchase = _purchases
          .where((p) => _isInRange(p.createdAt, range))
          .fold(0, (sum, p) => sum + p.grandTotal);
    }

    double profit = totalSales - totalPurchase;

    double lastYearSales = lastYearSalesList.fold(
      0,
      (sum, sale) => sum + (netAmounts[sale.id] ?? sale.grandTotal),
    );

    double lastYearComparison = totalSales - lastYearSales;

    final topProducts = getTopSellingProducts(
      sales: _sales.where((sale) => sale.shopId == targetShopId).toList(),
    );

    pdf.addPage(
      pw.MultiPage(
        build: (context) => [
          pw.Text(
            "$branch Business Report",
            style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            "Period: ${range.start.day}-${range.start.month}-${range.start.year}"
            " to "
            "${range.end.day}-${range.end.month}-${range.end.year}",
          ),
          pw.SizedBox(height: 20),
          pw.Text("Financial Summary", style: pw.TextStyle(fontSize: 18)),
          pw.SizedBox(height: 10),
          pw.Table(
            border: pw.TableBorder.all(),
            children: [
              _row("Total Sales", totalSales),
              if (branch == "OST") _row("Total Purchases", totalPurchase),
              if (branch == "OST") _row("Estimated Profit", profit),
              _row("Last Year Comparison", lastYearComparison),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.Text("Top Selling Products", style: pw.TextStyle(fontSize: 18)),
          pw.SizedBox(height: 10),
          pw.Table(
            border: pw.TableBorder.all(),
            children: [
              pw.TableRow(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(6),
                    child: pw.Text("Product"),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(6),
                    child: pw.Text("Quantity Sold"),
                  ),
                ],
              ),
              ...topProducts.map((entry) {
                return pw.TableRow(
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Text(entry.key?.name ?? "Unknown"),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Text(entry.value.toString()),
                    ),
                  ],
                );
              }),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.Text("Sales Details", style: pw.TextStyle(fontSize: 18)),
          pw.SizedBox(height: 10),
          pw.Table(
            border: pw.TableBorder.all(),
            children: [
              pw.TableRow(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(6),
                    child: pw.Text("Invoice"),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(6),
                    child: pw.Text("Customer"),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(6),
                    child: pw.Text("Date"),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(6),
                    child: pw.Text("Amount"),
                  ),
                ],
              ),
              ...sales.map((sale) {
                final amount = netAmounts[sale.id] ?? sale.grandTotal;
                return pw.TableRow(
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Text(sale.invoiceNumber),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Text(sale.customerName),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Text(
                        "${sale.date.day}/${sale.date.month}/${sale.date.year}",
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Text("Rs.${amount.toStringAsFixed(2)}"),
                    ),
                  ],
                );
              }),
            ],
          ),
        ],
      ),
    );

    await Printing.layoutPdf(onLayout: (format) async => pdf.save());
  }

  // ── Helper: batch-fetch net amounts for a list of sales from Firestore ──
  Future<Map<String, double>> _fetchNetAmountsFor(
    List<SalesInvoice> salesList,
  ) async {
    final docs = await Future.wait(
      salesList.map(
        (s) =>
            FirebaseFirestore.instance.collection('invoices').doc(s.id).get(),
      ),
    );

    final Map<String, double> result = {};
    for (var i = 0; i < salesList.length; i++) {
      final data = docs[i].data();
      final discount = (data?['discount'] ?? 0.0) as num;
      final subtotal = (data?['subtotal'] ?? 0.0) as num;
      final gst = (data?['gst'] ?? 0.0) as num;
      result[salesList[i].id] = (subtotal + gst).toDouble();
    }
    return result;
  }

  pw.TableRow _row(String title, double value) {
    return pw.TableRow(
      children: [
        pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(title)),
        pw.Padding(
          padding: const pw.EdgeInsets.all(6),
          child: pw.Text("Rs.${value.toStringAsFixed(2)}"),
        ),
      ],
    );
  }

  DocumentSnapshot? _lastSalesDoc;
  bool _hasMoreSales = true;
  bool _isFetchingSales = false;

  bool get hasMoreSales => _hasMoreSales;

  bool get isFetchingSales => _isFetchingSales;

  Future<void> loadMoreSales({bool reset = false, String? shopId}) async {
    final targetShopId = _shopId;
    if (targetShopId == null ||
        (shopId != null && shopId.isNotEmpty && shopId != targetShopId)) {
      return;
    }

    if (reset) {
      _lastSalesDoc = null;
      _hasMoreSales = true;
      _sales.clear();
      notifyListeners();
    }

    if (_isFetchingSales || !_hasMoreSales) return;

    _isFetchingSales = true;
    notifyListeners();

    try {
      Query query = FirebaseFirestore.instance
          .collection('invoices')
          .where('shopId', isEqualTo: targetShopId)
          .orderBy('date', descending: true)
          .limit(50);

      if (_lastSalesDoc != null) {
        query = query.startAfterDocument(_lastSalesDoc!);
      }

      final snapshot = await query.get();
      if (_shopId != targetShopId) return;

      if (snapshot.docs.isNotEmpty) {
        _lastSalesDoc = snapshot.docs.last;

        for (var doc in snapshot.docs) {
          final data = doc.data() as Map<String, dynamic>;
          final itemsData = (data['items'] ?? []) as List;

          DateTime invoiceDate;
          if (data['date'] is Timestamp) {
            invoiceDate = (data['date'] as Timestamp).toDate();
          } else if (data['date'] is String) {
            invoiceDate = DateTime.tryParse(data['date']) ?? DateTime.now();
          } else {
            invoiceDate = DateTime.now();
          }

          final sale = SalesInvoice(
            id: doc.id,
            invoiceNumber: data['invoiceNumber'] ?? '',
            customerName: data['customerName'] ?? '',
            customerPhone: data['customerPhone'] ?? '',
            date: invoiceDate,
            billType: data['invoiceType'] == "B2B"
                ? BillType.b2b
                : BillType.b2c,
            invoiceType: data['invoiceType'] ?? '',
            grandTotal: ((data['grandTotal'] ?? data['subtotal'] ?? 0) as num)
                .toDouble(),
            totalItems: itemsData.length,
            paymentMode: PaymentMode.values.firstWhere(
              (e) => e.name == (data['paymentMode'] ?? 'cash'),
              orElse: () => PaymentMode.cash,
            ),
            items: itemsData
                .map((e) => InvoiceItem.fromJson(Map<String, dynamic>.from(e)))
                .toList(),
            kidsName: data['kidsName'],
            kidsDob: data['kidsDob'] != null
                ? (data['kidsDob'] is Timestamp
                      ? (data['kidsDob'] as Timestamp).toDate()
                      : DateTime.tryParse(data['kidsDob'].toString()))
                : null,
            shopId:
                (data['shopId'] ?? data['ownerId'] ?? data['userId'])
                    as String?,
          );

          if (!_sales.any((s) => s.id == sale.id)) {
            _sales.add(sale);
            _salesBox.put(_saleCacheKey(sale), sale);
          }
        }
      }

      _sales.sort((a, b) => b.date.compareTo(a.date));

      if (snapshot.docs.length < 50) {
        _hasMoreSales = false;
      }
    } catch (e) {
      print("❌ Error loading sales: $e");
      _hasMoreSales = false;
    } finally {
      _isFetchingSales = false;
      notifyListeners();
    }
  }

  // Map<String, dynamic> getSalesSummary() {
  //   final now = DateTime.now();
  //
  //   double todaySales = 0;
  //   double monthSales = 0;
  //   int todayBills = 0;
  //   int totalItems = 0;
  //
  //   for (var sale in sales) {
  //     if (sale.invoiceType != "B2C") continue;
  //
  //     if (sale.date.year == now.year &&
  //         sale.date.month == now.month &&
  //         sale.date.day == now.day) {
  //       todaySales += sale.grandTotal;
  //       todayBills++;
  //     }
  //
  //     if (sale.date.year == now.year && sale.date.month == now.month) {
  //       monthSales += sale.grandTotal;
  //     }
  //
  //     totalItems += sale.totalItems;
  //   }
  //
  //   return {
  //     "todaySales": todaySales,
  //     "monthSales": monthSales,
  //     "todayBills": todayBills,
  //     "items": totalItems,
  //   };
  // }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  Future<Map<String, dynamic>> getSalesSummary() async {
    final now = DateTime.now();

    try {
      // All sales in the current month
      final monthsSales = sales
          .where((s) => s.date.year == now.year && s.date.month == now.month)
          .toList();

      final docs = await Future.wait(
        monthsSales.map(
          (s) =>
              FirebaseFirestore.instance.collection('invoices').doc(s.id).get(),
        ),
      );

      double todaySales = 0;
      double monthSales = 0;
      int todayBills = 0;
      int totalItems = 0;

      for (var i = 0; i < monthsSales.length; i++) {
        final sale = monthsSales[i];
        final doc = docs[i];
        final data = doc.data();

        final subtotal = (data?['subtotal'] ?? sale.grandTotal) as num;
        final gst = (data?['gst'] ?? 0.0) as num;
        final netAmount = subtotal + gst;

        monthSales += netAmount;
        totalItems += sale.totalItems;

        if (_isSameDay(sale.date, now)) {
          todaySales += netAmount;
          todayBills++;
        }
      }

      return {
        "todaySales": todaySales,
        "monthSales": monthSales,
        "todayBills": todayBills,
        "items": totalItems,
      };
    } catch (e) {
      print("❌ Error in getSalesSummary: $e");
      return {
        "todaySales": 0.0,
        "monthSales": 0.0,
        "todayBills": 0,
        "items": 0,
      };
    }
  }

  Map<String, dynamic> getOstSummary() {
    final now = DateTime.now();

    double todaySales = 0;
    double monthSales = 0;
    double totalSales = 0;
    double totalPending = 0;

    for (var sale in sales) {
      if (sale.invoiceType != "B2B") continue;

      totalSales += sale.grandTotal;

      if (sale.date.year == now.year &&
          sale.date.month == now.month &&
          sale.date.day == now.day) {
        todaySales += sale.grandTotal;
      }

      if (sale.date.year == now.year && sale.date.month == now.month) {
        monthSales += sale.grandTotal;
      }

      if (sale.isCredit) {
        totalPending += sale.grandTotal;
      }
    }

    double totalPurchases = purchases.fold(0, (sum, p) => sum + p.grandTotal);
    double estimatedProfit = totalSales - totalPurchases;

    return {
      "todaySales": todaySales,
      "monthSales": monthSales,
      "totalSales": totalSales,
      "totalPurchases": totalPurchases,
      "pending": totalPending,
      "profit": estimatedProfit,
    };
  }

  Future<Map<String, dynamic>?> getInvoiceById(String invoiceId) async {
    try {
      final doc = await _firestore.collection('invoices').doc(invoiceId).get();
      final data = doc.data();
      if (doc.exists && data?['shopId'] == _shopId && _shopId != null) {
        return data;
      }
      return null;
    } catch (e) {
      print("Error fetching invoice: $e");
      return null;
    }
  }

  Future<void> updateInvoice(
    String invoiceId,
    Map<String, dynamic> updatedData,
  ) async {
    try {
      final oldDoc = await _firestore
          .collection('invoices')
          .doc(invoiceId)
          .get();
      final oldData = oldDoc.data();

      if (oldData != null) {
        if (_shopId == null ||
            oldData['shopId'] != _shopId ||
            (updatedData['shopId'] != null &&
                updatedData['shopId'] != _shopId)) {
          throw StateError('Invoice does not belong to the assigned business.');
        }
        await _firestore.collection('invoices').doc(invoiceId).update({
          ...updatedData,
          'shopId': _shopId,
          'updatedAt': FieldValue.serverTimestamp(),
        });

        final localIndex = _sales.indexWhere((s) => s.id == invoiceId);
        if (localIndex != -1) {
          final updatedSale = SalesInvoice(
            id: invoiceId,
            invoiceNumber:
                updatedData['invoiceNumber'] ??
                _sales[localIndex].invoiceNumber,
            customerName:
                updatedData['customerName'] ?? _sales[localIndex].customerName,
            customerPhone:
                updatedData['customerPhone'] ??
                _sales[localIndex].customerPhone,
            date: updatedData['date'] != null
                ? (updatedData['date'] as Timestamp).toDate()
                : _sales[localIndex].date,
            items: _sales[localIndex].items,
            billType: updatedData['invoiceType'] == "B2B"
                ? BillType.b2b
                : BillType.b2c,
            invoiceType:
                updatedData['invoiceType'] ?? _sales[localIndex].invoiceType,
            grandTotal: (updatedData['grandTotal'] ?? 0).toDouble(),
            totalItems: _sales[localIndex].totalItems,
            paymentMode: _sales[localIndex].paymentMode,
            kidsName: updatedData['kidsName'] ?? _sales[localIndex].kidsName,
            kidsDob: updatedData['kidsDob'] != null
                ? (updatedData['kidsDob'] as Timestamp).toDate()
                : _sales[localIndex].kidsDob,
            shopId: _shopId,
          );
          _sales[localIndex] = updatedSale;
          _salesBox.put(_saleCacheKey(updatedSale), updatedSale);
        }

        notifyListeners();
      }
    } catch (e) {
      print("Error updating invoice: $e");
      rethrow;
    }
  }

  Future<void> deleteInvoice(String invoiceId) async {
    try {
      final doc = await _firestore.collection('invoices').doc(invoiceId).get();
      final invoiceData = doc.data();

      if (invoiceData != null &&
          _shopId != null &&
          invoiceData['shopId'] == _shopId) {
        // Delete PDF from Storage if exists
        final pdfUrl = invoiceData['pdfUrl'];
        if (pdfUrl != null) {
          try {
            final storageRef = FirebaseStorage.instance.refFromURL(pdfUrl);
            await storageRef.delete();
          } catch (e) {
            print("Error deleting PDF: $e");
          }
        }

        await FirestoreInvoiceTransactions.deleteInvoice(
          shopId: _shopId!,
          collectionName: 'invoices',
          invoiceId: invoiceId,
        );

        // Remove from local list and Hive
        _sales.removeWhere((s) => s.id == invoiceId);
        _salesBox.delete('${_shopId}_$invoiceId');

        notifyListeners();
      }
    } catch (e) {
      print("Error deleting invoice: $e");
      rethrow;
    }
  }
}

// -----------------------------
// PURCHASE INVOICE HELPERS
// -----------------------------
extension PurchaseInvoiceHelpers on PurchaseInvoice {
  int get totalItems => items.fold(0, (sun, item) => sun + item.quantity);

  double get grandTotal => total;

  String dealerNameFrom(List<Dealer> dealers) {
    final dealer = dealers.firstWhere(
      (d) => d.id == dealerId,
      orElse: () => Dealer(
        id: dealerId,
        name: "Unknown",
        phone: '',
        email: '',
        address: '',
        gstin: '',
        paymentTerms: PaymentTerms.cash(),
      ),
    );
    return dealer.name;
  }
}

// import 'dart:async';
// import 'dart:io';
//
// import 'package:cloud_firestore/cloud_firestore.dart';
// import 'package:excel/excel.dart';
// import 'package:firebase_storage/firebase_storage.dart';
// import 'package:flutter/material.dart';
// import 'package:hive/hive.dart';
// import 'package:pdf/pdf.dart';
// import 'package:pdf/widgets.dart' as pw;
// import 'package:printing/printing.dart';
// import '../models/bill_type.dart';
// import '../models/invoice_item.dart';
// import '../models/payment_mode.dart';
// import '../models/payment_terms.dart';
// import '../models/product.dart';
// import '../models/dealer.dart';
// import '../models/purchase_invoice.dart';
// import '../models/purchase_item.dart';
// import '../models/sales.dart';
// import '../models/sales_analytics.dart';
// import '../models/sales_invoice.dart';
// import 'package:path_provider/path_provider.dart';
//
// class InventoryProvider extends ChangeNotifier {
//   // Hive boxes
//   late Box<Dealer> _dealerBox;
//   late Box<PurchaseInvoice> _purchaseBox;
//   late Box<SalesInvoice> _salesBox;
//   late Box<Product> _productsBox;
//
//   // Memory cache
//   final List<Product> _products = [];
//   final List<PurchaseInvoice> _purchases = [];
//   final List<PurchaseItem> _cart = [];
//   final List<SalesInvoice> _sales = [];
//
//   final FirebaseFirestore _firestore = FirebaseFirestore.instance;
//
//   // Real-time listeners
//   List<StreamSubscription> _subscriptions = [];
//
//   // -----------------------------
//   // CONSTRUCTOR
//   // -----------------------------
//   InventoryProvider() {
//     _dealerBox = Hive.box<Dealer>('dealersBox');
//     _purchaseBox = Hive.box<PurchaseInvoice>('purchaseBox');
//     _salesBox = Hive.box<SalesInvoice>('salesBox');
//     _productsBox = Hive.box<Product>('productsBox');
//
//     // Load Hive data into memory cache
//     _products.addAll(_productsBox.values);
//     _purchases.addAll(_purchaseBox.values);
//     _sales.addAll(_salesBox.values);
//
//     _purchases.sort((a, b) => b.createdAt.compareTo(a.createdAt));
//
//     // Setup real-time listeners
//     _setupRealtimeListeners();
//
//     syncAll();
//   }
//
//   void _setupRealtimeListeners() {
//     // Listen to products collection
//     _subscriptions.add(
//       _firestore.collection('products').snapshots().listen((snapshot) {
//         for (var docChange in snapshot.docChanges) {
//           final product = Product.fromJson(docChange.doc.data() as Map<String, dynamic>);
//
//           switch (docChange.type) {
//             case DocumentChangeType.added:
//             case DocumentChangeType.modified:
//             // Update local cache
//               final index = _products.indexWhere((p) => p.id == product.id);
//               if (index != -1) {
//                 _products[index] = product;
//               } else {
//                 _products.add(product);
//               }
//               // Update Hive
//               _productsBox.put(product.id, product);
//               break;
//
//             case DocumentChangeType.removed:
//             // Remove from local cache
//               _products.removeWhere((p) => p.id == product.id);
//               _productsBox.delete(product.id);
//               break;
//           }
//         }
//         notifyListeners();
//       }),
//     );
//
//     // Listen to purchases collection
//     _subscriptions.add(
//       _firestore.collection('purchase_invoices').snapshots().listen((snapshot) {
//         for (var docChange in snapshot.docChanges) {
//           final invoice = PurchaseInvoice.fromJson(docChange.doc.data() as Map<String, dynamic>);
//
//           switch (docChange.type) {
//             case DocumentChangeType.added:
//             case DocumentChangeType.modified:
//               final index = _purchases.indexWhere((p) => p.id == invoice.id);
//               if (index != -1) {
//                 _purchases[index] = invoice;
//               } else {
//                 _purchases.add(invoice);
//               }
//               _purchaseBox.put(invoice.id, invoice);
//               break;
//
//             case DocumentChangeType.removed:
//               _purchases.removeWhere((p) => p.id == invoice.id);
//               _purchaseBox.delete(invoice.id);
//               break;
//           }
//         }
//         _purchases.sort((a, b) => b.createdAt.compareTo(a.createdAt));
//         notifyListeners();
//       }),
//     );
//
//     // Listen to sales/invoices collection
//     _subscriptions.add(
//       _firestore.collection('invoices').snapshots().listen((snapshot) {
//         for (var docChange in snapshot.docChanges) {
//           final data = docChange.doc.data() as Map<String, dynamic>;
//           final itemsData = (data['items'] ?? []) as List;
//
//           final sale = SalesInvoice(
//             id: docChange.doc.id,
//             invoiceNumber: data['invoiceNumber'] ?? '',
//             customerName: data['customerName'] ?? '',
//             customerPhone: data['customerPhone'] ?? '',
//             date: (data['date'] as Timestamp).toDate(),
//             billType: data['invoiceType'] == "B2B" ? BillType.b2b : BillType.b2c,
//             invoiceType: data['invoiceType'] ?? '',
//             grandTotal: (data['grandTotal'] ?? 0).toDouble(),
//             totalItems: itemsData.length,
//             paymentMode: PaymentMode.values.firstWhere(
//                   (e) => e.name == (data['paymentMode'] ?? 'cash'),
//               orElse: () => PaymentMode.cash,
//             ),
//             items: itemsData
//                 .map((e) => InvoiceItem.fromJson(Map<String, dynamic>.from(e)))
//                 .toList(),
//           );
//
//           switch (docChange.type) {
//             case DocumentChangeType.added:
//             case DocumentChangeType.modified:
//               final index = _sales.indexWhere((s) => s.id == sale.id);
//               if (index != -1) {
//                 _sales[index] = sale;
//               } else {
//                 _sales.add(sale);
//               }
//               _salesBox.put(sale.id, sale);
//               break;
//
//             case DocumentChangeType.removed:
//               _sales.removeWhere((s) => s.id == sale.id);
//               _salesBox.delete(sale.id);
//               break;
//           }
//         }
//         notifyListeners();
//       }),
//     );
//   }
//
//   @override
//   void dispose() {
//     for (var subscription in _subscriptions) {
//       subscription.cancel();
//     }
//     super.dispose();
//   }
//
//   Future<void> fetchPurchasesFromFirebase() async {
//     try {
//       final snapshot = await _firestore.collection("purchase_invoices").get();
//
//       for (var doc in snapshot.docs) {
//         final data = doc.data();
//
//         final invoice = PurchaseInvoice.fromJson(data);
//
//         // Save to Hive
//         _purchaseBox.put(invoice.id, invoice);
//       }
//
//       // Refresh memory
//       _purchases.clear();
//       _purchases.addAll(_purchaseBox.values);
//
//       notifyListeners();
//     } catch (e) {
//       print("Fetch purchases failed: $e");
//     }
//   }
//
//   Future<void> syncAll() async {
//     await syncDealers();
//
//     for (var product in _products) {
//       try {
//         await _firestore
//             .collection("products")
//             .doc(product.id)
//             .set(product.toJson());
//       } catch (_) {}
//     }
//
//     for (var purchase in _purchases) {
//       try {
//         await _firestore
//             .collection("purchase_invoices")
//             .doc(purchase.id)
//             .set(purchase.toJson());
//       } catch (_) {}
//     }
//
//     for (var sale in _sales) {
//       try {
//         await _firestore.collection("invoices").doc(sale.id).set(sale.toJson());
//       } catch (_) {}
//     }
//   }
//
//   // -----------------------------
//   // GETTERS
//   // -----------------------------
//   List<Dealer> get dealers => _dealerBox.values.toList();
//
//   List<Product> get products => _products; // memory cache
//   List<PurchaseInvoice> get purchases => _purchases; // memory cache
//   List<SalesInvoice> get sales => _sales;
//
//   // List<PurchaseInvoice> get purchaseInvoices => _purchaseBox.values.toList();
//
//   List<PurchaseItem> get cart => _cart;
//
//   Product? getProductById(String id) {
//     try {
//       return products.firstWhere((p) => p.id == id);
//     } catch (_) {
//       return null;
//     }
//   }
//
//   // -----------------------------
//   // DEALER METHODS
//   // -----------------------------
//   DocumentSnapshot? _lastDealerDoc;
//   bool _hasMoreDealers = true;
//   bool _isFetchingDealers = false;
//
//   bool get hasMoreDealers => _hasMoreDealers;
//
//   Future<void> loadMoreDealers() async {
//     if (_isFetchingDealers || !_hasMoreDealers) return;
//
//     _isFetchingDealers = true;
//
//     Query query = _firestore.collection("dealers").orderBy("name").limit(20);
//
//     if (_lastDealerDoc != null) {
//       query = query.startAfterDocument(_lastDealerDoc!);
//     }
//
//     final snapshot = await query.get();
//
//     if (snapshot.docs.isNotEmpty) {
//       _lastDealerDoc = snapshot.docs.last;
//
//       for (var doc in snapshot.docs) {
//         final dealer = Dealer.fromJson(doc.data() as Map<String, dynamic>);
//
//         _dealerBox.put(dealer.id, dealer);
//       }
//     }
//
//     if (snapshot.docs.length < 20) {
//       _hasMoreDealers = false;
//     }
//
//     notifyListeners();
//
//     _isFetchingDealers = false;
//   }
//
//   Future<void> addDealer(Dealer dealer) async {
//     // Local Hive
//     _dealerBox.put(dealer.id, dealer);
//
//     // Firebase Firestore
//     await _firestore.collection("dealers").doc(dealer.id).set(dealer.toJson());
//
//     notifyListeners();
//   }
//
//   Future<void> updateDealer(Dealer dealer) async {
//     dealer.save(); // Hive update
//
//     await _firestore
//         .collection("dealers")
//         .doc(dealer.id)
//         .update(dealer.toJson());
//
//     notifyListeners();
//   }
//
//   Future<void> deleteDealer(String id) async {
//     _dealerBox.delete(id);
//
//     await _firestore.collection("dealers").doc(id).delete();
//
//     notifyListeners();
//   }
//
//   Future<void> syncDealers() async {
//     var dealers = _dealerBox.values.toList();
//
//     for (var dealer in dealers) {
//       try {
//         await _firestore
//             .collection("dealers")
//             .doc(dealer.id)
//             .set(dealer.toJson());
//       } catch (e) {
//         print("Sync failed for ${dealer.id}");
//       }
//     }
//   }
//
//   // -----------------------------
//   // PRODUCT METHODS
//   // -----------------------------
//   DocumentSnapshot? _lastProductDoc;
//   bool _hasMoreProducts = true;
//   bool _isFetchingProducts = false;
//
//   bool get hasMoreProducts => _hasMoreProducts;
//
//   Future<void> loadMoreProducts() async {
//     if (_isFetchingProducts || !_hasMoreProducts) return;
//
//     _isFetchingProducts = true;
//
//     Query query = _firestore.collection("products").orderBy("name").limit(20);
//
//     if (_lastProductDoc != null) {
//       query = query.startAfterDocument(_lastProductDoc!);
//     }
//
//     final snapshot = await query.get();
//
//     if (snapshot.docs.isNotEmpty) {
//       _lastProductDoc = snapshot.docs.last;
//
//       for (var doc in snapshot.docs) {
//         final product = Product.fromJson(doc.data() as Map<String, dynamic>);
//
//         _productsBox.put(product.id, product);
//
//         if (!_products.any((p) => p.id == product.id)) {
//           _products.add(product);
//         }
//       }
//     }
//
//     if (snapshot.docs.length < 20) {
//       _hasMoreProducts = false;
//     }
//
//     notifyListeners();
//
//     _isFetchingProducts = false;
//   }
//
//   Future<void> addProduct(Product product) async {
//     // 1️⃣ Save locally
//     _products.add(product);
//     _productsBox.put(product.id, product);
//
//     notifyListeners();
//
//     // 2️⃣ Save to Firestore (will be synced to other devices via listener)
//     try {
//       await _firestore
//           .collection("products")
//           .doc(product.id)
//           .set(product.toJson());
//     } catch (e) {
//       print("Offline: Product saved locally");
//     }
//   }
//
//   Future<void> updateProduct(Product product) async {
//     final index = _products.indexWhere((p) => p.id == product.id);
//     if (index != -1) {
//       _products[index] = product;
//     }
//
//     product.save(); // Hive
//
//     notifyListeners();
//
//     try {
//       await _firestore
//           .collection("products")
//           .doc(product.id)
//           .update(product.toJson());
//     } catch (e) {
//       print("Offline: Update will sync later");
//     }
//   }
//
//   Future<void> deleteProduct(String id) async {
//     _products.removeWhere((p) => p.id == id);
//     _productsBox.delete(id);
//
//     notifyListeners();
//
//     try {
//       await _firestore.collection("products").doc(id).delete();
//     } catch (e) {
//       print("Offline: Delete will sync later");
//     }
//   }
//
//   // -----------------------------
//   // PURCHASE METHODS
//   // -----------------------------
//   DocumentSnapshot? _lastPurchaseDoc;
//   bool _hasMorePurchases = true;
//   bool _isFetchingPurchases = false;
//
//   bool get hasMorePurchases => _hasMorePurchases;
//
//   Future<void> loadMorePurchases() async {
//     if (_isFetchingPurchases || !_hasMorePurchases) return;
//
//     _isFetchingPurchases = true;
//
//     Query query = _firestore
//         .collection("purchase_invoices")
//         .orderBy("createdAt", descending: true)
//         .limit(20);
//
//     if (_lastPurchaseDoc != null) {
//       query = query.startAfterDocument(_lastPurchaseDoc!);
//     }
//
//     final snapshot = await query.get();
//
//     if (snapshot.docs.isNotEmpty) {
//       _lastPurchaseDoc = snapshot.docs.last;
//
//       for (var doc in snapshot.docs) {
//         final invoice = PurchaseInvoice.fromJson(
//           doc.data() as Map<String, dynamic>,
//         );
//
//         _purchaseBox.put(invoice.id, invoice);
//
//         if (!_purchases.any((p) => p.id == invoice.id)) {
//           _purchases.add(invoice);
//         }
//       }
//     }
//
//     if (snapshot.docs.length < 20) {
//       _hasMorePurchases = false;
//     }
//
//     _isFetchingPurchases = false;
//
//     notifyListeners();
//   }
//
//   Future<void> addPurchase(PurchaseInvoice invoice) async {
//     // -----------------------------
//     // Save in memory
//     // -----------------------------
//     _purchases.add(invoice);
//
//     // -----------------------------
//     // Save in Hive
//     // -----------------------------
//     _purchaseBox.put(invoice.id, invoice);
//
//     // -----------------------------
//     // Update stock
//     // -----------------------------
//     for (var item in invoice.items) {
//       final product = _products.firstWhere(
//             (p) => p.id == item.productId,
//         orElse: () => Product.empty(),
//       );
//
//       product.quantity += item.quantity;
//       await updateProduct(product);
//     }
//
//     notifyListeners();
//
//     // -----------------------------
//     // Save to Firestore
//     // -----------------------------
//     try {
//       await _firestore
//           .collection('purchase_invoices')
//           .doc(invoice.id)
//           .set(invoice.toJson());
//     } catch (e) {
//       // Offline → ignore (data already in Hive)
//       print("Firestore Sync Failed: $e");
//     }
//   }
//
//   Future<void> updatePurchase(
//       PurchaseInvoice newInvoice,
//       PurchaseInvoice oldInvoice,
//       ) async {
//     // revert stock
//     for (var item in oldInvoice.items) {
//       final product = _products.firstWhere(
//             (p) => p.id == item.productId,
//         orElse: () => Product.empty(),
//       );
//
//       product.quantity -= item.quantity;
//       product.save();
//     }
//
//     // apply new stock
//     for (var item in newInvoice.items) {
//       final product = _products.firstWhere(
//             (p) => p.id == item.productId,
//         orElse: () => Product.empty(),
//       );
//
//       product.quantity += item.quantity;
//       product.save();
//     }
//
//     _purchaseBox.put(newInvoice.id, newInvoice);
//
//     final index = _purchases.indexWhere((p) => p.id == newInvoice.id);
//     if (index != -1) {
//       _purchases[index] = newInvoice;
//     }
//
//     notifyListeners();
//
//     try {
//       await _firestore
//           .collection("purchase_invoices")
//           .doc(newInvoice.id)
//           .set(newInvoice.toJson());
//     } catch (e) {
//       print("Firestore update failed");
//     }
//   }
//
//   Future<void> deletePurchase(String id) async {
//     final invoice = _purchaseBox.get(id);
//
//     if (invoice != null) {
//       for (var item in invoice.items) {
//         final product = _products.firstWhere(
//               (p) => p.id == item.productId,
//           orElse: () => Product.empty(),
//         );
//
//         product.quantity -= item.quantity;
//         await updateProduct(product);
//       }
//
//       _purchases.removeWhere((p) => p.id == id);
//       _purchaseBox.delete(id);
//
//       notifyListeners();
//
//       try {
//         await _firestore.collection("purchase_invoices").doc(id).delete();
//       } catch (e) {
//         print("Firestore delete failed");
//       }
//     }
//   }
//
//   Future<void> updatePurchasePayments(PurchaseInvoice invoice) async {
//     // -----------------------------
//     // Update Hive
//     // -----------------------------
//     _purchaseBox.put(invoice.id, invoice);
//
//     // -----------------------------
//     // Update memory
//     // -----------------------------
//     final index = _purchases.indexWhere((p) => p.id == invoice.id);
//
//     if (index != -1) {
//       _purchases[index] = invoice;
//     }
//
//     notifyListeners();
//
//     // -----------------------------
//     // Update Firestore
//     // -----------------------------
//     try {
//       await _firestore.collection('purchase_invoices').doc(invoice.id).update({
//         'payments': invoice.payments.map((p) => p.toJson()).toList(),
//         'paidAmount': invoice.paidAmount,
//         'pendingAmount': invoice.pendingAmount,
//       });
//     } catch (e) {
//       // Offline mode
//       print("Payment sync failed: $e");
//     }
//   }
//
//   // -----------------------------
//   // CART MANAGEMENT
//   // -----------------------------
//   void addToCart(Product product) {
//     final productIndex = _products.indexWhere((p) => p.id == product.id);
//
//     if (productIndex == -1) return;
//
//     final inventoryProduct = _products[productIndex];
//
//     if (inventoryProduct.isOutOfStock) return;
//
//     inventoryProduct.quantity -= 1;
//
//     final existing = _cart.where((item) => item.productId == product.id);
//
//     if (existing.isNotEmpty) {
//       existing.first.quantity += 1;
//
//       existing.first.total = existing.first.quantity * existing.first.unitPrice;
//     } else {
//       _cart.add(
//         PurchaseItem(
//           productId: product.id,
//           quantity: 1,
//           unitPrice: product.sellingPrice,
//           gstPercentage: 0,
//           total: product.sellingPrice,
//         ),
//       );
//     }
//
//     notifyListeners();
//   }
//
//   void removeFromCart(String productId) {
//     final cartItem = _cart.firstWhere((item) => item.productId == productId);
//
//     final productIndex = _products.indexWhere((p) => p.id == productId);
//
//     if (productIndex != -1) {
//       _products[productIndex].quantity += cartItem.quantity;
//     }
//
//     _cart.removeWhere((item) => item.productId == productId);
//
//     notifyListeners();
//   }
//
//   void clearCart() {
//     for (var item in _cart) {
//       final productIndex = _products.indexWhere((p) => p.id == item.productId);
//
//       if (productIndex != -1) {
//         _products[productIndex].quantity += item.quantity;
//       }
//     }
//
//     _cart.clear();
//
//     notifyListeners();
//   }
//
//   void decreaseCartItem(String productId) {
//     final cartItem = _cart.firstWhere((item) => item.productId == productId);
//
//     final productIndex = _products.indexWhere((p) => p.id == productId);
//
//     if (productIndex == -1) return;
//
//     final product = _products[productIndex];
//
//     if (cartItem.quantity > 1) {
//       cartItem.quantity -= 1;
//
//       cartItem.total = cartItem.quantity * cartItem.unitPrice;
//     } else {
//       _cart.remove(cartItem);
//     }
//
//     // 🔼 Restore stock
//     product.quantity += 1;
//
//     notifyListeners();
//   }
//
//   void clearCartAfterBill() {
//     for (var product in _products) {
//       _productsBox.put(product.id, product); // ✅ safe Hive update
//     }
//
//     _cart.clear();
//
//     notifyListeners();
//   }
//
//   Future<void> addSalesInvoice(SalesInvoice invoice) async {
//     _salesBox.put(invoice.id, invoice);
//
//     _sales.insert(0, invoice);
//
//     notifyListeners();
//
//     try {
//       await _firestore
//           .collection("invoices")
//           .doc(invoice.id)
//           .set(invoice.toJson());
//     } catch (e) {
//       print("Sales sync failed: $e");
//     }
//   }
//
//   Map<String, double> getTopDealers() {
//     final Map<String, double> dealerSales = {};
//
//     for (var sale in sales) {
//       if (sale.invoiceType != "B2B") continue;
//
//       final dealer = sale.customerName;
//
//       if (dealerSales.containsKey(dealer)) {
//         dealerSales[dealer] = dealerSales[dealer]! + sale.grandTotal;
//       } else {
//         dealerSales[dealer] = sale.grandTotal;
//       }
//     }
//
//     // Sort by highest sales
//     final sorted = dealerSales.entries.toList()
//       ..sort((a, b) => b.value.compareTo(a.value));
//
//     return Map.fromEntries(sorted.take(5)); // Top 5 dealers
//   }
//
//   // -----------------------------
//   // SALES SUMMARY
//   // -----------------------------
//   SalesSummary generateSalesSummary() {
//     final now = DateTime.now();
//
//     final startOfToday = DateTime(now.year, now.month, now.day);
//     final startOfWeek = startOfToday.subtract(Duration(days: now.weekday - 1));
//     final startOfMonth = DateTime(now.year, now.month);
//     final startOfYear = DateTime(now.year);
//
//     double todaySales = 0;
//     double weekSales = 0;
//     double monthSales = 0;
//     double yearSales = 0;
//
//     int todayItems = 0;
//     int weekItems = 0;
//     int monthItems = 0;
//     int yearItems = 0;
//
//     for (var sale in sales) {
//       final saleDate = sale.date;
//
//       if (saleDate.isAfter(startOfToday.subtract(const Duration(seconds: 1)))) {
//         todaySales += sale.grandTotal;
//         todayItems += sale.totalItems;
//       }
//
//       if (saleDate.isAfter(startOfWeek.subtract(const Duration(seconds: 1)))) {
//         weekSales += sale.grandTotal;
//         weekItems += sale.totalItems;
//       }
//
//       if (saleDate.isAfter(startOfMonth.subtract(const Duration(seconds: 1)))) {
//         monthSales += sale.grandTotal;
//         monthItems += sale.totalItems;
//       }
//
//       if (saleDate.isAfter(startOfYear.subtract(const Duration(seconds: 1)))) {
//         yearSales += sale.grandTotal;
//         yearItems += sale.totalItems;
//       }
//     }
//
//     return SalesSummary(
//       todaySales: todaySales,
//       weekSales: weekSales,
//       monthSales: monthSales,
//       yearSales: yearSales,
//       todayItems: todayItems,
//       weekItems: weekItems,
//       monthItems: monthItems,
//       yearItems: yearItems,
//       topSellingProducts: getTopSellingProducts(),
//     );
//   }
//
//   // -----------------------------
//   // Analytics
//   // -----------------------------
//
//   SalesAnalytics generateSalesAnalytics() {
//     final now = DateTime.now();
//
//     double today = 0;
//     double week = 0;
//     double month = 0;
//     double year = 0;
//
//     for (var sale in _sales) {
//       final date = sale.date;
//
//       if (date.year == now.year) {
//         year += sale.grandTotal;
//
//         if (date.month == now.month) {
//           month += sale.grandTotal;
//
//           if (date.day == now.day) {
//             today += sale.grandTotal;
//           }
//         }
//
//         if (date.isAfter(now.subtract(const Duration(days: 7))) &&
//             date.isBefore(now.add(const Duration(days: 1)))) {
//           week += sale.grandTotal;
//         }
//       }
//     }
//
//     return SalesAnalytics(
//       today: today,
//       yesterday: 0,
//       week: week,
//       month: month,
//       year: year,
//     );
//   }
//
//   List<SalesInvoice> getSalesBetween(DateTime start, DateTime end) {
//     return _sales.where((sale) {
//       return sale.date.isAfter(start.subtract(const Duration(days: 1))) &&
//           sale.date.isBefore(end.add(const Duration(days: 1)));
//     }).toList();
//   }
//
//   Map<DateTime, double> getDailySalesTrend(DateTime start, DateTime end) {
//     final sales = getSalesBetween(start, end);
//
//     Map<DateTime, double> trend = {};
//
//     for (var sale in sales) {
//       final day = DateTime(sale.date.year, sale.date.month, sale.date.day);
//
//       trend[day] = (trend[day] ?? 0) + sale.grandTotal;
//     }
//
//     return trend;
//   }
//
//   double getSameDayLastYearSales() {
//     final now = DateTime.now();
//     final lastYear = DateTime(now.year - 1, now.month, now.day);
//
//     return _sales
//         .where(
//           (sale) =>
//       sale.date.year == lastYear.year &&
//           sale.date.month == lastYear.month &&
//           sale.date.day == lastYear.day,
//     )
//         .fold(0, (sun, sale) => sun + sale.grandTotal);
//   }
//
//   List<SalesInvoice> getSalesByDateRange(DateTimeRange range) {
//     return sales.where((sale) {
//       return sale.date.isAfter(range.start.subtract(const Duration(days: 1))) &&
//           sale.date.isBefore(range.end.add(const Duration(days: 1)));
//     }).toList();
//   }
//
//   double getSameMonthLastYearSales() {
//     final now = DateTime.now();
//
//     return _sales
//         .where(
//           (sale) =>
//       sale.date.year == now.year - 1 && sale.date.month == now.month,
//     )
//         .fold(0, (sun, sale) => sun + sale.grandTotal);
//   }
//
//   List<Product> get lowStockProducts =>
//       _products.where((p) => p.quantity <= 5).toList();
//
//   List<MapEntry<Product?, int>> getTopSellingProducts() {
//     Map<String, int> productSales = {};
//
//     for (var sale in _sales) {
//       for (var item in sale.items) {
//         productSales[item.productId] =
//         ((productSales[item.productId] ?? 0) + item.quantity);
//       }
//     }
//
//     final sorted = productSales.entries.toList()
//       ..sort((a, b) => b.value.compareTo(a.value));
//
//     return sorted.take(5).map((entry) {
//       final product = getProductById(entry.key);
//       return MapEntry(product, entry.value);
//     }).toList();
//   }
//
//   Map<DateTime, double> generateSalesTrend(DateTimeRange range) {
//     final Map<DateTime, double> trend = {};
//
//     for (var sale in _sales) {
//       if (sale.date.isAfter(range.start.subtract(const Duration(days: 1))) &&
//           sale.date.isBefore(range.end.add(const Duration(days: 1)))) {
//         final dateKey = DateTime(
//           sale.date.year,
//           sale.date.month,
//           sale.date.day,
//         );
//
//         trend.update(
//           dateKey,
//               (value) => value + sale.grandTotal,
//           ifAbsent: () => sale.grandTotal,
//         );
//       }
//     }
//
//     return trend;
//   }
//
//   Future<void> generatePdfReport(DateTimeRange range) async {
//     final pdf = pw.Document();
//     final trend = generateSalesTrend(range);
//
//     pdf.addPage(
//       pw.Page(
//         build: (pw.Context context) {
//           return pw.Column(
//             children: [
//               pw.Text("Sales Report", style: pw.TextStyle(fontSize: 22)),
//               pw.SizedBox(height: 20),
//               ...trend.entries.map(
//                     (e) => pw.Row(
//                   mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
//                   children: [
//                     pw.Text("${e.key.toLocal()}"),
//                     pw.Text("₹ ${e.value.toStringAsFixed(2)}"),
//                   ],
//                 ),
//               ),
//             ],
//           );
//         },
//       ),
//     );
//
//     await Printing.layoutPdf(onLayout: (format) async => pdf.save());
//   }
//
//   Future<void> generateFinancialPdfReport(DateTimeRange range) async {
//     final pdf = pw.Document();
//
//     final totalSales = getTotalSales(range);
//     final totalPurchase = getTotalPurchase(range);
//     final profit = totalSales - totalPurchase;
//
//     pdf.addPage(
//       pw.Page(
//         build: (context) {
//           return pw.Column(
//             crossAxisAlignment: pw.CrossAxisAlignment.start,
//             children: [
//               pw.Text("Financial Report", style: pw.TextStyle(fontSize: 24)),
//
//               pw.SizedBox(height: 20),
//
//               pw.Text("Total Sales: ₹${totalSales.toStringAsFixed(2)}"),
//               pw.Text("Total Purchase: ₹${totalPurchase.toStringAsFixed(2)}"),
//               pw.Text("Net Profit: ₹${profit.toStringAsFixed(2)}"),
//             ],
//           );
//         },
//       ),
//     );
//
//     await Printing.layoutPdf(onLayout: (format) async => pdf.save());
//   }
//
//   Future<void> generateExcelReport(DateTimeRange range) async {
//     final excel = Excel.createExcel();
//     final sheet = excel['Sales Report'];
//
//     final trend = generateFinancialTrend(range);
//
//     // Header row
//     sheet.appendRow([
//       TextCellValue("Date"),
//       TextCellValue("Sales"),
//       TextCellValue("Purchase"),
//       TextCellValue("Profit"),
//     ]);
//
//     final sortedEntries = trend.entries.toList()
//       ..sort((a, b) => a.key.compareTo(b.key));
//
//     for (var entry in sortedEntries) {
//       final sales = entry.value["sales"] ?? 0;
//       final purchase = entry.value["purchase"] ?? 0;
//       final profit = sales - purchase;
//
//       sheet.appendRow([
//         TextCellValue("${entry.key.day}-${entry.key.month}-${entry.key.year}"),
//         DoubleCellValue(sales),
//         DoubleCellValue(purchase),
//         DoubleCellValue(profit),
//       ]);
//     }
//
//     final fileBytes = excel.encode();
//
//     if (fileBytes == null) {
//       print("Excel encoding failed");
//       return;
//     }
//
//     final directory = await getApplicationDocumentsDirectory();
//     final filePath = "${directory.path}/sales_report.xlsx";
//
//     final file = File(filePath);
//     await file.writeAsBytes(fileBytes);
//
//     print("Excel saved at: $filePath");
//   }
//
//   double compareWithLastYear(DateTimeRange range) {
//     final lastYearRange = DateTimeRange(
//       start: DateTime(range.start.year - 1, range.start.month, range.start.day),
//       end: DateTime(range.end.year - 1, range.end.month, range.end.day),
//     );
//
//     final lastYearSales = generateSalesTrend(
//       lastYearRange,
//     ).values.fold(0.0, (sun, e) => sun + e);
//
//     final currentSales = generateSalesTrend(
//       range,
//     ).values.fold(0.0, (sun, e) => sun + e);
//
//     return currentSales - lastYearSales;
//   }
//
//   double getTotalSales(DateTimeRange range) {
//     return _sales
//         .where(
//           (sale) =>
//       sale.date.isAfter(
//         range.start.subtract(const Duration(days: 1)),
//       ) &&
//           sale.date.isBefore(range.end.add(const Duration(days: 1))),
//     )
//         .fold(0.0, (sun, sale) => sun + sale.grandTotal);
//   }
//
//   double getTotalPurchase(DateTimeRange range) {
//     return _purchaseBox.values
//         .where(
//           (purchase) =>
//       purchase.createdAt.isAfter(
//         range.start.subtract(const Duration(days: 1)),
//       ) &&
//           purchase.createdAt.isBefore(
//             range.end.add(const Duration(days: 1)),
//           ),
//     )
//         .fold(0.0, (sun, purchase) => sun + purchase.grandTotal);
//   }
//
//   double getNetProfit(DateTimeRange range) {
//     return getTotalSales(range) - getTotalPurchase(range);
//   }
//
//   Map<DateTime, Map<String, double>> generateFinancialTrend(
//       DateTimeRange range,
//       ) {
//     final Map<DateTime, Map<String, double>> trend = {};
//
//     for (var sale in _sales) {
//       if (_isInRange(sale.date, range)) {
//         final date = _normalizeDate(sale.date);
//
//         trend.putIfAbsent(date, () => {"sales": 0, "purchase": 0});
//
//         trend[date]!["sales"] = trend[date]!["sales"]! + sale.grandTotal;
//       }
//     }
//
//     for (var purchase in _purchaseBox.values) {
//       if (_isInRange(purchase.createdAt, range)) {
//         final date = _normalizeDate(purchase.createdAt);
//
//         trend.putIfAbsent(date, () => {"sales": 0, "purchase": 0});
//
//         trend[date]!["purchase"] =
//             trend[date]!["purchase"]! + purchase.grandTotal;
//       }
//     }
//
//     return trend;
//   }
//
//   bool _isInRange(DateTime date, DateTimeRange range) {
//     return date.isAfter(range.start.subtract(const Duration(days: 1))) &&
//         date.isBefore(range.end.add(const Duration(days: 1)));
//   }
//
//   DateTime _normalizeDate(DateTime date) {
//     return DateTime(date.year, date.month, date.day);
//   }
//
//   Map<DateTime, double> generateSalesTrendByResolution(String resolution) {
//     final Map<DateTime, double> trend = {};
//
//     for (var sale in _sales) {
//       final date = sale.date;
//       DateTime key;
//
//       if (resolution == "year") {
//         key = DateTime(date.year);
//       } else if (resolution == "month") {
//         key = DateTime(date.year, date.month);
//       } else {
//         key = DateTime(date.year, date.month, date.day);
//       }
//
//       trend[key] = (trend[key] ?? 0) + sale.grandTotal;
//     }
//
//     return trend;
//   }
//
//   Future<void> generateBranchExcelReport({
//     required String branch,
//     required DateTimeRange range,
//   }) async {
//     final excel = Excel.createExcel();
//     final sheet = excel['${branch} Report'];
//
//     // Filter sales by branch
//     List<SalesInvoice> sales = _salesBox.values.where((sale) {
//       if (branch == legacyBranch)
//         return sale.invoiceType == "B2C" && _isInRange(sale.date, range);
//       if (branch == "OST")
//         return sale.invoiceType == "B2B" && _isInRange(sale.date, range);
//       return false;
//     }).toList();
//
//     double totalSales = sales.fold(0, (sum, s) => sum + s.grandTotal);
//     double totalPurchase = 0;
//
//     if (branch == "OST") {
//       totalPurchase = _purchaseBox.values
//           .where((p) => _isInRange(p.createdAt, range))
//           .fold(0, (sum, p) => sum + p.grandTotal);
//     }
//
//     // ── Summary section ──
//     sheet.appendRow([TextCellValue("${branch} Business Report")]);
//     sheet.appendRow([
//       TextCellValue("Period:"),
//       TextCellValue(
//         "${range.start.day}-${range.start.month}-${range.start.year}"
//             " to "
//             "${range.end.day}-${range.end.month}-${range.end.year}",
//       ),
//     ]);
//     sheet.appendRow([]);
//     sheet.appendRow([TextCellValue("SUMMARY")]);
//     sheet.appendRow([
//       TextCellValue("Total Sales"),
//       DoubleCellValue(totalSales),
//     ]);
//
//     if (branch == "OST") {
//       sheet.appendRow([
//         TextCellValue("Total Purchases"),
//         DoubleCellValue(totalPurchase),
//       ]);
//       sheet.appendRow([
//         TextCellValue("Est. Profit"),
//         DoubleCellValue(totalSales - totalPurchase),
//       ]);
//     }
//
//     sheet.appendRow([]);
//
//     // ── Invoice details header ──
//     if (branch == "OST") {
//       sheet.appendRow([
//         TextCellValue("Invoice No"),
//         TextCellValue("Customer"),
//         TextCellValue("Phone"),
//         TextCellValue("Date"),
//         TextCellValue("Amount"),
//       ]);
//     } else {
//       sheet.appendRow([
//         TextCellValue("Invoice No"),
//         TextCellValue("Customer"),
//         TextCellValue("Phone"),
//         TextCellValue("Date"),
//         TextCellValue("Amount"),
//       ]);
//     }
//
//     // ── Invoice rows ──
//     for (var sale in sales..sort((a, b) => b.date.compareTo(a.date))) {
//       sheet.appendRow([
//         TextCellValue(sale.invoiceNumber),
//         TextCellValue(sale.customerName),
//         TextCellValue(sale.customerPhone),
//         TextCellValue("${sale.date.day}-${sale.date.month}-${sale.date.year}"),
//         DoubleCellValue(sale.grandTotal),
//       ]);
//     }
//
//     // ── Save file ──
//     final fileBytes = excel.encode();
//     if (fileBytes == null) return;
//
//     final directory = await getApplicationDocumentsDirectory();
//     final filePath = "${directory.path}/${branch}_report.xlsx";
//     await File(filePath).writeAsBytes(fileBytes);
//
//     print("Excel saved at: $filePath");
//   }
//
//   // ─────────────────────────────────────────────────────────────────────────────
//   // CUSTOMER DATA EXPORT (reads kidsName & kidsDob from Firestore invoices)
//   // ─────────────────────────────────────────────────────────────────────────────
//   Future<List<Map<String, dynamic>>> _fetchCustomerDataFromFirestore(
//       String branch,
//       ) async {
//     final String invoiceType = branch == legacyBranch ? "B2C" : "B2B";
//
//     final snapshot = await _firestore
//         .collection('invoices')
//         .where('invoiceType', isEqualTo: invoiceType)
//         .get();
//
//     final Map<String, Map<String, dynamic>> customerMap = {};
//
//     for (var doc in snapshot.docs) {
//       final data = doc.data();
//       final phone = data['customerPhone'] ?? '';
//
//       // ── Safely parse kidsDob ──────────────────────────────
//       String kidsDobStr = '';
//       final rawDob = data['kidsDob'];
//       if (rawDob is Timestamp) {
//         final dt = rawDob.toDate();
//         kidsDobStr =
//         "${dt.day.toString().padLeft(2, '0')}-"
//             "${dt.month.toString().padLeft(2, '0')}-"
//             "${dt.year}";
//       } else if (rawDob is String) {
//         kidsDobStr = rawDob; // already a string, use as-is
//       }
//       // ─────────────────────────────────────────────────────
//
//       customerMap[phone] = {
//         'customerName': data['customerName'] ?? '',
//         'customerPhone': phone,
//         'customerAddress': data['customerAddress'] ?? '', // ← add this
//         'kidsName': data['kidsName'] ?? '',
//         'kidsDob': kidsDobStr,
//       };
//     }
//
//     return customerMap.values.toList()..sort(
//           (a, b) =>
//           (a['customerName'] as String).compareTo(b['customerName'] as String),
//     );
//   }
//
//   Future<void> generateCustomerExcelReport(String branch) async {
//     final customers = await _fetchCustomerDataFromFirestore(branch);
//
//     final excel = Excel.createExcel();
//     final sheet = excel['${branch} Customers'];
//
//     // Header
//     sheet.appendRow([
//       TextCellValue("Customer Name"),
//       TextCellValue("Phone"),
//       TextCellValue("customerAddress"), // ← add this
//       TextCellValue("Kids Name"),
//       TextCellValue("Kids DOB"),
//     ]);
//
//     // Data rows
//     for (var c in customers) {
//       sheet.appendRow([
//         TextCellValue(c['customerName']),
//         TextCellValue(c['customerPhone']),
//         TextCellValue(c['customerAddress']), // ← add this
//         TextCellValue(c['kidsName']),
//         TextCellValue(c['kidsDob']),
//       ]);
//     }
//
//     final fileBytes = excel.encode();
//     if (fileBytes == null) return;
//
//     final directory = Directory('/storage/emulated/0/Download');
//
//     final filePath = "${directory.path}/${branch}_customers.xlsx";
//
//     await File(filePath).writeAsBytes(fileBytes);
//
//     print("Saved: $filePath");
//   }
//
//   Future<void> generateCustomerPdfReport(String branch) async {
//     final customers = await _fetchCustomerDataFromFirestore(branch);
//     final pdf = pw.Document();
//
//     pdf.addPage(
//       pw.MultiPage(
//         build: (context) => [
//           pw.Text(
//             "$branch Customer List",
//             style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
//           ),
//           pw.SizedBox(height: 6),
//           pw.Text(
//             "Total: ${customers.length} customers",
//             style: const pw.TextStyle(fontSize: 12),
//           ),
//           pw.SizedBox(height: 16),
//           pw.Table(
//             border: pw.TableBorder.all(color: PdfColors.grey300),
//             // Column widths — 5 columns now
//             columnWidths: {
//               0: const pw.FlexColumnWidth(2),
//               1: const pw.FlexColumnWidth(2),
//               2: const pw.FlexColumnWidth(3), // address gets more space
//               3: const pw.FlexColumnWidth(2),
//               4: const pw.FlexColumnWidth(2),
//             },
//             children: [
//               // Header row
//               pw.TableRow(
//                 decoration: const pw.BoxDecoration(color: PdfColors.grey200),
//                 children: [
//                   _pdfCell("Customer Name", bold: true),
//                   _pdfCell("Phone", bold: true),
//                   _pdfCell("customerAddress", bold: true), // ← add this
//                   _pdfCell("Kids Name", bold: true),
//                   _pdfCell("Kids DOB", bold: true),
//                 ],
//               ),
//
//               // Data rows
//               ...customers.map(
//                     (c) => pw.TableRow(
//                   children: [
//                     _pdfCell(c['customerName']),
//                     _pdfCell(c['customerPhone']),
//                     _pdfCell(c['customerAddress']), // ← add this
//                     _pdfCell(c['kidsName']),
//                     _pdfCell(c['kidsDob']),
//                   ],
//                 ),
//               ),
//             ],
//           ),
//         ],
//       ),
//     );
//
//     await Printing.layoutPdf(onLayout: (format) async => pdf.save());
//   }
//
//   // Helper for PDF table cells
//   pw.Widget _pdfCell(String text, {bool bold = false}) {
//     return pw.Padding(
//       padding: const pw.EdgeInsets.all(6),
//       child: pw.Text(
//         text,
//         style: pw.TextStyle(
//           fontSize: 10,
//           fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
//         ),
//       ),
//     );
//   }
//
//   // pdf code
//   Future<void> generateBranchReport({
//     required String branch,
//     required DateTimeRange range,
//   }) async {
//     final pdf = pw.Document();
//
//     List<SalesInvoice> sales = _salesBox.values.where((sale) {
//       if (branch == legacyBranch) {
//         return sale.invoiceType == "B2C" && _isInRange(sale.date, range);
//       }
//
//       if (branch == "OST") {
//         return sale.invoiceType == "B2B" && _isInRange(sale.date, range);
//       }
//
//       return false;
//     }).toList();
//
//     double totalSales = sales.fold(0, (sum, sale) => sum + sale.grandTotal);
//
//     double totalPurchase = 0;
//
//     if (branch == "OST") {
//       totalPurchase = _purchaseBox.values
//           .where((p) => _isInRange(p.createdAt, range))
//           .fold(0, (sum, p) => sum + p.grandTotal);
//     }
//
//     double profit = totalSales - totalPurchase;
//
//     final lastYearRange = DateTimeRange(
//       start: DateTime(range.start.year - 1, range.start.month, range.start.day),
//       end: DateTime(range.end.year - 1, range.end.month, range.end.day),
//     );
//
//     double lastYearSales = _salesBox.values
//         .where((sale) {
//       if (branch == legacyBranch) {
//         return sale.invoiceType == "B2C" &&
//             _isInRange(sale.date, lastYearRange);
//       }
//
//       if (branch == "OST") {
//         return sale.invoiceType == "B2B" &&
//             _isInRange(sale.date, lastYearRange);
//       }
//
//       return false;
//     })
//         .fold(0, (sum, sale) => sum + sale.grandTotal);
//
//     double lastYearComparison = totalSales - lastYearSales;
//
//     final topProducts = getTopSellingProducts();
//
//     pdf.addPage(
//       pw.MultiPage(
//         build: (context) => [
//           pw.Text(
//             "$branch Business Report",
//             style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
//           ),
//
//           pw.SizedBox(height: 10),
//
//           pw.Text(
//             "Period: ${range.start.day}-${range.start.month}-${range.start.year}"
//                 " to "
//                 "${range.end.day}-${range.end.month}-${range.end.year}",
//           ),
//
//           pw.SizedBox(height: 20),
//
//           pw.Text("Financial Summary", style: pw.TextStyle(fontSize: 18)),
//
//           pw.SizedBox(height: 10),
//
//           pw.Table(
//             border: pw.TableBorder.all(),
//             children: [
//               _row("Total Sales", totalSales),
//
//               if (branch == "OST") _row("Total Purchases", totalPurchase),
//
//               if (branch == "OST") _row("Estimated Profit", profit),
//
//               _row("Last Year Comparison", lastYearComparison),
//             ],
//           ),
//
//           pw.SizedBox(height: 20),
//
//           pw.Text("Top Selling Products", style: pw.TextStyle(fontSize: 18)),
//
//           pw.SizedBox(height: 10),
//
//           pw.Table(
//             border: pw.TableBorder.all(),
//             children: [
//               pw.TableRow(
//                 children: [
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Product"),
//                   ),
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Quantity Sold"),
//                   ),
//                 ],
//               ),
//
//               ...topProducts.map((entry) {
//                 return pw.TableRow(
//                   children: [
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(entry.key?.name ?? "Unknown"),
//                     ),
//
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(entry.value.toString()),
//                     ),
//                   ],
//                 );
//               }),
//             ],
//           ),
//
//           pw.SizedBox(height: 20),
//
//           pw.Text("Sales Details", style: pw.TextStyle(fontSize: 18)),
//
//           pw.SizedBox(height: 10),
//
//           pw.Table(
//             border: pw.TableBorder.all(),
//             children: [
//               pw.TableRow(
//                 children: [
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Invoice"),
//                   ),
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Customer"),
//                   ),
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Date"),
//                   ),
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Amount"),
//                   ),
//                 ],
//               ),
//
//               ...sales.map((sale) {
//                 return pw.TableRow(
//                   children: [
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(sale.invoiceNumber),
//                     ),
//
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(sale.customerName),
//                     ),
//
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(
//                         "${sale.date.day}/${sale.date.month}/${sale.date.year}",
//                       ),
//                     ),
//
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(
//                         "Rs.${sale.grandTotal.toStringAsFixed(2)}",
//                       ),
//                     ),
//                   ],
//                 );
//               }),
//             ],
//           ),
//         ],
//       ),
//     );
//
//     await Printing.layoutPdf(onLayout: (format) async => pdf.save());
//   }
//
//   pw.TableRow _row(String title, double value) {
//     return pw.TableRow(
//       children: [
//         pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(title)),
//         pw.Padding(
//           padding: const pw.EdgeInsets.all(6),
//           child: pw.Text("Rs.${value.toStringAsFixed(2)}"),
//         ),
//       ],
//     );
//   }
//
//   DocumentSnapshot? _lastSalesDoc;
//   bool _hasMoreSales = true;
//   bool _isFetchingSales = false;
//
//   // bool _isLoadingSales = false;
//   //
//   // bool get isLoadingSales => _isLoadingSales;
//
//   bool get hasMoreSales => _hasMoreSales;
//
//   bool get isFetchingSales => _isFetchingSales;
//
//   Future<void> loadMoreSales({bool reset = false}) async {
//     if (reset) {
//       _lastSalesDoc = null;
//       _hasMoreSales = true;
//       _sales.clear();
//       _salesBox.clear();
//       notifyListeners();
//     }
//
//     if (_isFetchingSales || !_hasMoreSales) return;
//
//     _isFetchingSales = true;
//     notifyListeners();
//
//     Query query = FirebaseFirestore.instance
//         .collection('invoices')
//         .orderBy('date', descending: true)
//         .limit(20);
//
//     if (_lastSalesDoc != null) {
//       query = query.startAfterDocument(_lastSalesDoc!);
//     }
//
//     final snapshot = await query.get();
//
//     if (snapshot.docs.isNotEmpty) {
//       _lastSalesDoc = snapshot.docs.last;
//
//       for (var doc in snapshot.docs) {
//         final data = doc.data() as Map<String, dynamic>;
//
//         final itemsData = (data['items'] ?? []) as List;
//
//         final sale = SalesInvoice(
//           id: doc.id,
//           invoiceNumber: data['invoiceNumber'] ?? '',
//           customerName: data['customerName'] ?? '',
//           customerPhone: data['customerPhone'] ?? '',
//           date: (data['date'] as Timestamp).toDate(),
//           billType: data['invoiceType'] == "B2B" ? BillType.b2b : BillType.b2c,
//           invoiceType: data['invoiceType'] ?? '',
//           grandTotal: (data['grandTotal'] ?? 0).toDouble(),
//           totalItems: itemsData.length,
//           paymentMode: PaymentMode.values.firstWhere(
//                 (e) => e.name == (data['paymentMode'] ?? 'cash'),
//             orElse: () => PaymentMode.cash,
//           ),
//           items: itemsData
//               .map((e) => InvoiceItem.fromJson(Map<String, dynamic>.from(e)))
//               .toList(),
//         );
//
//         if (!_sales.any((s) => s.id == sale.id)) {
//           _sales.add(sale); // ← was: _sales.insert(0, sale)
//
//           _salesBox.put(sale.id, sale);
//         }
//       }
//     }
//
//     if (snapshot.docs.length < 20) {
//       _hasMoreSales = false;
//     }
//
//     _isFetchingSales = false;
//     notifyListeners();
//   }
//
//   // Future<void> fetchSalesFromFirebase() async {
//   //
//   //   final snapshot = await FirebaseFirestore.instance
//   //       .collection('invoices')
//   //       .orderBy('date', descending: true)
//   //       .get();
//   //
//   //   final box = Hive.box<SalesInvoice>('salesBox');
//   //
//   //   for (var doc in snapshot.docs) {
//   //
//   //     final data = doc.data();
//   //
//   //     final sale = SalesInvoice.fromJson(data, doc.id);
//   //
//   //     box.put(sale.id, sale);
//   //
//   //   }
//   //
//   //   notifyListeners();
//   // }
//
//   Map<String, dynamic> getSalesSummary() {
//     final now = DateTime.now();
//
//     double todaySales = 0;
//     double monthSales = 0;
//     int todayBills = 0;
//     int totalItems = 0;
//
//     for (var sale in sales) {
//       if (sale.invoiceType != "B2C") continue;
//
//       if (sale.date.year == now.year &&
//           sale.date.month == now.month &&
//           sale.date.day == now.day) {
//         todaySales += sale.grandTotal;
//         todayBills++;
//       }
//
//       if (sale.date.year == now.year && sale.date.month == now.month) {
//         monthSales += sale.grandTotal;
//       }
//
//       totalItems += sale.totalItems;
//     }
//
//     return {
//       "todaySales": todaySales,
//       "monthSales": monthSales,
//       "todayBills": todayBills,
//       "items": totalItems,
//     };
//   }
//
//   Map<String, dynamic> getOstSummary() {
//     final now = DateTime.now();
//
//     double todaySales = 0;
//     double monthSales = 0;
//     double totalSales = 0;
//     double totalPending = 0;
//
//     for (var sale in sales) {
//       if (sale.invoiceType != "B2B") continue;
//
//       totalSales += sale.grandTotal;
//
//       if (sale.date.year == now.year &&
//           sale.date.month == now.month &&
//           sale.date.day == now.day) {
//         todaySales += sale.grandTotal;
//       }
//
//       if (sale.date.year == now.year && sale.date.month == now.month) {
//         monthSales += sale.grandTotal;
//       }
//
//       if (sale.isCredit) {
//         totalPending += sale.grandTotal;
//       }
//     }
//
//     double totalPurchases = purchases.fold(0, (sum, p) => sum + p.grandTotal);
//
//     double estimatedProfit = totalSales - totalPurchases;
//
//     return {
//       "todaySales": todaySales,
//       "monthSales": monthSales,
//       "totalSales": totalSales,
//       "totalPurchases": totalPurchases,
//       "pending": totalPending,
//       "profit": estimatedProfit,
//     };
//   }
//
//   // Get single invoice by ID
//   Future<Map<String, dynamic>?> getInvoiceById(String invoiceId) async {
//     try {
//       final doc = await _firestore.collection('invoices').doc(invoiceId).get();
//       if (doc.exists) {
//         return doc.data();
//       }
//       return null;
//     } catch (e) {
//       print("Error fetching invoice: $e");
//       return null;
//     }
//   }
//
//   // Update invoice in Firestore
//   Future<void> updateInvoice(
//       String invoiceId,
//       Map<String, dynamic> updatedData,
//       ) async {
//     try {
//       // Get old invoice data first for sales calculations
//       final oldDoc = await _firestore
//           .collection('invoices')
//           .doc(invoiceId)
//           .get();
//       final oldData = oldDoc.data();
//
//       if (oldData != null) {
//         final oldGrandTotal = (oldData['grandTotal'] ?? 0).toDouble();
//         final newGrandTotal = (updatedData['grandTotal'] ?? 0).toDouble();
//
//         // Update the invoice
//         await _firestore.collection('invoices').doc(invoiceId).update({
//           ...updatedData,
//           'updatedAt': FieldValue.serverTimestamp(),
//         });
//
//         // Update local sales list
//         final localIndex = _sales.indexWhere((s) => s.id == invoiceId);
//         if (localIndex != -1) {
//           // Update local SalesInvoice object
//           final updatedSale = SalesInvoice(
//             id: invoiceId,
//             invoiceNumber:
//             updatedData['invoiceNumber'] ??
//                 _sales[localIndex].invoiceNumber,
//             customerName:
//             updatedData['customerName'] ?? _sales[localIndex].customerName,
//             customerPhone:
//             updatedData['customerPhone'] ??
//                 _sales[localIndex].customerPhone,
//             date: updatedData['date'] != null
//                 ? (updatedData['date'] as Timestamp).toDate()
//                 : _sales[localIndex].date,
//             items: _sales[localIndex].items,
//             // Keep existing items or update
//             billType: updatedData['invoiceType'] == "B2B"
//                 ? BillType.b2b
//                 : BillType.b2c,
//             invoiceType:
//             updatedData['invoiceType'] ?? _sales[localIndex].invoiceType,
//             grandTotal: newGrandTotal,
//             totalItems: _sales[localIndex].totalItems,
//             paymentMode: _sales[localIndex].paymentMode,
//           );
//           _sales[localIndex] = updatedSale;
//
//           // Update Hive
//           _salesBox.put(invoiceId, updatedSale);
//         }
//
//         notifyListeners();
//       }
//     } catch (e) {
//       print("Error updating invoice: $e");
//       rethrow;
//     }
//   }
//
//   // Delete invoice from Firestore
//   Future<void> deleteInvoice(String invoiceId) async {
//     try {
//       final doc = await _firestore.collection('invoices').doc(invoiceId).get();
//       final invoiceData = doc.data();
//
//       if (invoiceData != null) {
//         // ── Restore product stock ──────────────────────────────
//         final itemsData = (invoiceData['items'] ?? []) as List;
//
//         for (var itemMap in itemsData) {
//           final productId = itemMap['productId'] as String?;
//           final qty = (itemMap['quantity'] ?? 0) as int;
//
//           if (productId == null) continue;
//
//           // Update in memory
//           final index = _products.indexWhere((p) => p.id == productId);
//           if (index != -1) {
//             _products[index].quantity += qty;
//             _productsBox.put(productId, _products[index]);
//
//             // Sync restored stock to Firestore
//             await _firestore.collection('products').doc(productId).update({
//               'quantity': _products[index].quantity,
//             });
//           }
//         }
//         // ──────────────────────────────────────────────────────
//
//         // Delete PDF from Storage if exists
//         final pdfUrl = invoiceData['pdfUrl'];
//         if (pdfUrl != null) {
//           try {
//             final storageRef = FirebaseStorage.instance.refFromURL(pdfUrl);
//             await storageRef.delete();
//           } catch (e) {
//             print("Error deleting PDF: $e");
//           }
//         }
//
//         // Delete invoice from Firestore
//         await _firestore.collection('invoices').doc(invoiceId).delete();
//
//         // Remove from local list and Hive
//         _sales.removeWhere((s) => s.id == invoiceId);
//         _salesBox.delete(invoiceId);
//
//         notifyListeners();
//       }
//     } catch (e) {
//       print("Error deleting invoice: $e");
//       rethrow;
//     }
//   }
// }
//
// // -----------------------------
// // PURCHASE INVOICE HELPERS
// // -----------------------------
// extension PurchaseInvoiceHelpers on PurchaseInvoice {
//   int get totalItems => items.fold(0, (sun, item) => sun + item.quantity);
//
//   double get grandTotal => total; // or subtotal + gstAmount
//
//   String dealerNameFrom(List<Dealer> dealers) {
//     final dealer = dealers.firstWhere(
//           (d) => d.id == dealerId,
//       orElse: () => Dealer(
//         id: dealerId,
//         name: "Unknown",
//         phone: '',
//         email: '',
//         address: '',
//         gstin: '',
//         paymentTerms: PaymentTerms.cash(),
//       ),
//     );
//     return dealer.name;
//   }
// }

// import 'dart:io';
//
// import 'package:cloud_firestore/cloud_firestore.dart';
// import 'package:excel/excel.dart';
// import 'package:firebase_storage/firebase_storage.dart';
// import 'package:flutter/material.dart';
// import 'package:hive/hive.dart';
// import 'package:pdf/pdf.dart';
// import 'package:pdf/widgets.dart' as pw;
// import 'package:printing/printing.dart';
// import '../models/bill_type.dart';
// import '../models/invoice_item.dart';
// import '../models/payment_mode.dart';
// import '../models/payment_terms.dart';
// import '../models/product.dart';
// import '../models/dealer.dart';
// import '../models/purchase_invoice.dart';
// import '../models/purchase_item.dart';
// import '../models/sales.dart';
// import '../models/sales_analytics.dart';
// import '../models/sales_invoice.dart';
// import 'package:path_provider/path_provider.dart';
//
// class InventoryProvider extends ChangeNotifier {
//   // Hive boxes
//   late Box<Dealer> _dealerBox;
//   late Box<PurchaseInvoice> _purchaseBox;
//   late Box<SalesInvoice> _salesBox;
//   late Box<Product> _productsBox;
//
//   // Memory cache
//   final List<Product> _products = [];
//   final List<PurchaseInvoice> _purchases = [];
//   final List<PurchaseItem> _cart = [];
//   final List<SalesInvoice> _sales = [];
//
//   final FirebaseFirestore _firestore = FirebaseFirestore.instance;
//
//   // -----------------------------
//   // CONSTRUCTOR
//   // -----------------------------
//   InventoryProvider() {
//     _dealerBox = Hive.box<Dealer>('dealersBox');
//     _purchaseBox = Hive.box<PurchaseInvoice>('purchaseBox');
//     _salesBox = Hive.box<SalesInvoice>('salesBox');
//     _productsBox = Hive.box<Product>('productsBox');
//
//     // Load Hive data into memory cache
//     _products.addAll(_productsBox.values);
//     _purchases.addAll(_purchaseBox.values);
//     _sales.addAll(_salesBox.values);
//
//     _purchases.sort((a, b) => b.createdAt.compareTo(a.createdAt));
//
//     syncAll();
//   }
//
//   Future<void> fetchPurchasesFromFirebase() async {
//     try {
//       final snapshot = await _firestore.collection("purchase_invoices").get();
//
//       for (var doc in snapshot.docs) {
//         final data = doc.data();
//
//         final invoice = PurchaseInvoice.fromJson(data);
//
//         // Save to Hive
//         _purchaseBox.put(invoice.id, invoice);
//       }
//
//       // Refresh memory
//       _purchases.clear();
//       _purchases.addAll(_purchaseBox.values);
//
//       notifyListeners();
//     } catch (e) {
//       print("Fetch purchases failed: $e");
//     }
//   }
//
//   Future<void> syncAll() async {
//     await syncDealers();
//
//     for (var product in _products) {
//       try {
//         await _firestore
//             .collection("products")
//             .doc(product.id)
//             .set(product.toJson());
//       } catch (_) {}
//     }
//
//     for (var purchase in _purchases) {
//       try {
//         await _firestore
//             .collection("purchase_invoices")
//             .doc(purchase.id)
//             .set(purchase.toJson());
//       } catch (_) {}
//     }
//
//     for (var sale in _sales) {
//       try {
//         await _firestore.collection("invoices").doc(sale.id).set(sale.toJson());
//       } catch (_) {}
//     }
//   }
//
//   // -----------------------------
//   // GETTERS
//   // -----------------------------
//   List<Dealer> get dealers => _dealerBox.values.toList();
//
//   List<Product> get products => _products; // memory cache
//   List<PurchaseInvoice> get purchases => _purchases; // memory cache
//   List<SalesInvoice> get sales => _sales;
//
//   // List<PurchaseInvoice> get purchaseInvoices => _purchaseBox.values.toList();
//
//   List<PurchaseItem> get cart => _cart;
//
//   Product? getProductById(String id) {
//     try {
//       return products.firstWhere((p) => p.id == id);
//     } catch (_) {
//       return null;
//     }
//   }
//
//   // -----------------------------
//   // DEALER METHODS
//   // -----------------------------
//   DocumentSnapshot? _lastDealerDoc;
//   bool _hasMoreDealers = true;
//   bool _isFetchingDealers = false;
//
//   bool get hasMoreDealers => _hasMoreDealers;
//
//   Future<void> loadMoreDealers() async {
//     if (_isFetchingDealers || !_hasMoreDealers) return;
//
//     _isFetchingDealers = true;
//
//     Query query = _firestore.collection("dealers").orderBy("name").limit(20);
//
//     if (_lastDealerDoc != null) {
//       query = query.startAfterDocument(_lastDealerDoc!);
//     }
//
//     final snapshot = await query.get();
//
//     if (snapshot.docs.isNotEmpty) {
//       _lastDealerDoc = snapshot.docs.last;
//
//       for (var doc in snapshot.docs) {
//         final dealer = Dealer.fromJson(doc.data() as Map<String, dynamic>);
//
//         _dealerBox.put(dealer.id, dealer);
//       }
//     }
//
//     if (snapshot.docs.length < 20) {
//       _hasMoreDealers = false;
//     }
//
//     notifyListeners();
//
//     _isFetchingDealers = false;
//   }
//
//   Future<void> addDealer(Dealer dealer) async {
//     // Local Hive
//     _dealerBox.put(dealer.id, dealer);
//
//     // Firebase Firestore
//     await _firestore.collection("dealers").doc(dealer.id).set(dealer.toJson());
//
//     notifyListeners();
//   }
//
//   Future<void> updateDealer(Dealer dealer) async {
//     dealer.save(); // Hive update
//
//     await _firestore
//         .collection("dealers")
//         .doc(dealer.id)
//         .update(dealer.toJson());
//
//     notifyListeners();
//   }
//
//   Future<void> deleteDealer(String id) async {
//     _dealerBox.delete(id);
//
//     await _firestore.collection("dealers").doc(id).delete();
//
//     notifyListeners();
//   }
//
//   Future<void> syncDealers() async {
//     var dealers = _dealerBox.values.toList();
//
//     for (var dealer in dealers) {
//       try {
//         await _firestore
//             .collection("dealers")
//             .doc(dealer.id)
//             .set(dealer.toJson());
//       } catch (e) {
//         print("Sync failed for ${dealer.id}");
//       }
//     }
//   }
//
//   // -----------------------------
//   // PRODUCT METHODS
//   // -----------------------------
//   DocumentSnapshot? _lastProductDoc;
//   bool _hasMoreProducts = true;
//   bool _isFetchingProducts = false;
//
//   bool get hasMoreProducts => _hasMoreProducts;
//
//   Future<void> loadMoreProducts() async {
//     if (_isFetchingProducts || !_hasMoreProducts) return;
//
//     _isFetchingProducts = true;
//
//     Query query = _firestore.collection("products").orderBy("name").limit(20);
//
//     if (_lastProductDoc != null) {
//       query = query.startAfterDocument(_lastProductDoc!);
//     }
//
//     final snapshot = await query.get();
//
//     if (snapshot.docs.isNotEmpty) {
//       _lastProductDoc = snapshot.docs.last;
//
//       for (var doc in snapshot.docs) {
//         final product = Product.fromJson(doc.data() as Map<String, dynamic>);
//
//         _productsBox.put(product.id, product);
//
//         if (!_products.any((p) => p.id == product.id)) {
//           _products.add(product);
//         }
//       }
//     }
//
//     if (snapshot.docs.length < 20) {
//       _hasMoreProducts = false;
//     }
//
//     notifyListeners();
//
//     _isFetchingProducts = false;
//   }
//
//   Future<void> addProduct(Product product) async {
//     // 1️⃣ Save locally
//     _products.add(product);
//     _productsBox.put(product.id, product);
//
//     notifyListeners();
//
//     // 2️⃣ Try cloud sync
//     try {
//       await _firestore
//           .collection("products")
//           .doc(product.id)
//           .set(product.toJson());
//     } catch (e) {
//       print("Offline: Product saved locally");
//     }
//   }
//
//   Future<void> updateProduct(Product product) async {
//     final index = _products.indexWhere((p) => p.id == product.id);
//     if (index != -1) {
//       _products[index] = product;
//     }
//
//     product.save(); // Hive
//
//     notifyListeners();
//
//     try {
//       await _firestore
//           .collection("products")
//           .doc(product.id)
//           .update(product.toJson());
//     } catch (e) {
//       print("Offline: Update will sync later");
//     }
//   }
//
//   Future<void> deleteProduct(String id) async {
//     _products.removeWhere((p) => p.id == id);
//     _productsBox.delete(id);
//
//     notifyListeners();
//
//     try {
//       await _firestore.collection("products").doc(id).delete();
//     } catch (e) {
//       print("Offline: Delete will sync later");
//     }
//   }
//
//   // -----------------------------
//   // PURCHASE METHODS
//   // -----------------------------
//   DocumentSnapshot? _lastPurchaseDoc;
//   bool _hasMorePurchases = true;
//   bool _isFetchingPurchases = false;
//
//   bool get hasMorePurchases => _hasMorePurchases;
//
//   Future<void> loadMorePurchases() async {
//     if (_isFetchingPurchases || !_hasMorePurchases) return;
//
//     _isFetchingPurchases = true;
//
//     Query query = _firestore
//         .collection("purchase_invoices")
//         .orderBy("createdAt", descending: true)
//         .limit(20);
//
//     if (_lastPurchaseDoc != null) {
//       query = query.startAfterDocument(_lastPurchaseDoc!);
//     }
//
//     final snapshot = await query.get();
//
//     if (snapshot.docs.isNotEmpty) {
//       _lastPurchaseDoc = snapshot.docs.last;
//
//       for (var doc in snapshot.docs) {
//         final invoice = PurchaseInvoice.fromJson(
//           doc.data() as Map<String, dynamic>,
//         );
//
//         _purchaseBox.put(invoice.id, invoice);
//
//         if (!_purchases.any((p) => p.id == invoice.id)) {
//           _purchases.add(invoice);
//         }
//       }
//     }
//
//     if (snapshot.docs.length < 20) {
//       _hasMorePurchases = false;
//     }
//
//     _isFetchingPurchases = false;
//
//     notifyListeners();
//   }
//
//   Future<void> addPurchase(PurchaseInvoice invoice) async {
//     // -----------------------------
//     // Save in memory
//     // -----------------------------
//     _purchases.add(invoice);
//
//     // -----------------------------
//     // Save in Hive
//     // -----------------------------
//     _purchaseBox.put(invoice.id, invoice);
//
//     // -----------------------------
//     // Update stock
//     // -----------------------------
//     for (var item in invoice.items) {
//       final product = _products.firstWhere(
//         (p) => p.id == item.productId,
//         orElse: () => Product.empty(),
//       );
//
//       product.quantity += item.quantity;
//       await updateProduct(product);
//     }
//
//     notifyListeners();
//
//     // -----------------------------
//     // Save to Firestore
//     // -----------------------------
//     try {
//       await _firestore
//           .collection('purchase_invoices')
//           .doc(invoice.id)
//           .set(invoice.toJson());
//     } catch (e) {
//       // Offline → ignore (data already in Hive)
//       print("Firestore Sync Failed: $e");
//     }
//   }
//
//   Future<void> updatePurchase(
//     PurchaseInvoice newInvoice,
//     PurchaseInvoice oldInvoice,
//   ) async {
//     // revert stock
//     for (var item in oldInvoice.items) {
//       final product = _products.firstWhere(
//         (p) => p.id == item.productId,
//         orElse: () => Product.empty(),
//       );
//
//       product.quantity -= item.quantity;
//       product.save();
//     }
//
//     // apply new stock
//     for (var item in newInvoice.items) {
//       final product = _products.firstWhere(
//         (p) => p.id == item.productId,
//         orElse: () => Product.empty(),
//       );
//
//       product.quantity += item.quantity;
//       product.save();
//     }
//
//     _purchaseBox.put(newInvoice.id, newInvoice);
//
//     final index = _purchases.indexWhere((p) => p.id == newInvoice.id);
//     if (index != -1) {
//       _purchases[index] = newInvoice;
//     }
//
//     notifyListeners();
//
//     try {
//       await _firestore
//           .collection("purchase_invoices")
//           .doc(newInvoice.id)
//           .set(newInvoice.toJson());
//     } catch (e) {
//       print("Firestore update failed");
//     }
//   }
//
//   Future<void> deletePurchase(String id) async {
//     final invoice = _purchaseBox.get(id);
//
//     if (invoice != null) {
//       for (var item in invoice.items) {
//         final product = _products.firstWhere(
//           (p) => p.id == item.productId,
//           orElse: () => Product.empty(),
//         );
//
//         product.quantity -= item.quantity;
//         await updateProduct(product);
//       }
//
//       _purchases.removeWhere((p) => p.id == id);
//       _purchaseBox.delete(id);
//
//       notifyListeners();
//
//       try {
//         await _firestore.collection("purchase_invoices").doc(id).delete();
//       } catch (e) {
//         print("Firestore delete failed");
//       }
//     }
//   }
//
//   Future<void> updatePurchasePayments(PurchaseInvoice invoice) async {
//     // -----------------------------
//     // Update Hive
//     // -----------------------------
//     _purchaseBox.put(invoice.id, invoice);
//
//     // -----------------------------
//     // Update memory
//     // -----------------------------
//     final index = _purchases.indexWhere((p) => p.id == invoice.id);
//
//     if (index != -1) {
//       _purchases[index] = invoice;
//     }
//
//     notifyListeners();
//
//     // -----------------------------
//     // Update Firestore
//     // -----------------------------
//     try {
//       await _firestore.collection('purchase_invoices').doc(invoice.id).update({
//         'payments': invoice.payments.map((p) => p.toJson()).toList(),
//         'paidAmount': invoice.paidAmount,
//         'pendingAmount': invoice.pendingAmount,
//       });
//     } catch (e) {
//       // Offline mode
//       print("Payment sync failed: $e");
//     }
//   }
//
//   // Future<void> addPaymentToPurchase(
//   //     PurchaseInvoice invoice,
//   //     PaymentRecord payment,
//   //     ) async {
//   //
//   //   // -------------------------
//   //   // Update local Hive
//   //   // -------------------------
//   //   invoice.payments = List.from(invoice.payments)..add(payment);
//   //
//   //   _purchaseBox.put(invoice.id, invoice);
//   //
//   //   final index = _purchases.indexWhere((p) => p.id == invoice.id);
//   //   if (index != -1) {
//   //     _purchases[index] = invoice;
//   //   }
//   //
//   //   notifyListeners();
//   //
//   //   // -------------------------
//   //   // Save payment in Firestore
//   //   // -------------------------
//   //   try {
//   //
//   //     await _firestore
//   //         .collection("purchase_invoices")
//   //         .doc(invoice.id)
//   //         .collection("payments")
//   //         .doc(payment.id)
//   //         .set(payment.toJson());
//   //
//   //     // update totals
//   //     await _firestore
//   //         .collection("purchase_invoices")
//   //         .doc(invoice.id)
//   //         .update({
//   //       "paidAmount": invoice.paidAmount,
//   //       "pendingAmount": invoice.pendingAmount
//   //     });
//   //
//   //   } catch (e) {
//   //     print("Payment sync failed: $e");
//   //   }
//   // }
//
//   // -----------------------------
//   // CART MANAGEMENT
//   // -----------------------------
//   void addToCart(Product product) {
//     final productIndex = _products.indexWhere((p) => p.id == product.id);
//
//     if (productIndex == -1) return;
//
//     final inventoryProduct = _products[productIndex];
//
//     if (inventoryProduct.isOutOfStock) return;
//
//     inventoryProduct.quantity -= 1;
//
//     final existing = _cart.where((item) => item.productId == product.id);
//
//     if (existing.isNotEmpty) {
//       existing.first.quantity += 1;
//
//       existing.first.total = existing.first.quantity * existing.first.unitPrice;
//     } else {
//       _cart.add(
//         PurchaseItem(
//           productId: product.id,
//           quantity: 1,
//           unitPrice: product.sellingPrice,
//           gstPercentage: 0,
//           total: product.sellingPrice,
//         ),
//       );
//     }
//
//     notifyListeners();
//   }
//
//   void removeFromCart(String productId) {
//     final cartItem = _cart.firstWhere((item) => item.productId == productId);
//
//     final productIndex = _products.indexWhere((p) => p.id == productId);
//
//     if (productIndex != -1) {
//       _products[productIndex].quantity += cartItem.quantity;
//     }
//
//     _cart.removeWhere((item) => item.productId == productId);
//
//     notifyListeners();
//   }
//
//   void clearCart() {
//     for (var item in _cart) {
//       final productIndex = _products.indexWhere((p) => p.id == item.productId);
//
//       if (productIndex != -1) {
//         _products[productIndex].quantity += item.quantity;
//       }
//     }
//
//     _cart.clear();
//
//     notifyListeners();
//   }
//
//   void decreaseCartItem(String productId) {
//     final cartItem = _cart.firstWhere((item) => item.productId == productId);
//
//     final productIndex = _products.indexWhere((p) => p.id == productId);
//
//     if (productIndex == -1) return;
//
//     final product = _products[productIndex];
//
//     if (cartItem.quantity > 1) {
//       cartItem.quantity -= 1;
//
//       cartItem.total = cartItem.quantity * cartItem.unitPrice;
//     } else {
//       _cart.remove(cartItem);
//     }
//
//     // 🔼 Restore stock
//     product.quantity += 1;
//
//     notifyListeners();
//   }
//
//   void clearCartAfterBill() {
//     for (var product in _products) {
//       _productsBox.put(product.id, product); // ✅ safe Hive update
//     }
//
//     _cart.clear();
//
//     notifyListeners();
//   }
//
//   Future<void> addSalesInvoice(SalesInvoice invoice) async {
//     _salesBox.put(invoice.id, invoice);
//
//     _sales.insert(0, invoice);
//
//     notifyListeners();
//
//     // try {
//     //
//     //   await _firestore
//     //       .collection("invoices")
//     //       .doc(invoice.id)
//     //       .set(invoice.toJson());
//     //
//     // } catch (e) {
//     //
//     //   print("Sales sync failed: $e");
//     //
//     // }
//   }
//
//   Map<String, double> getTopDealers() {
//     final Map<String, double> dealerSales = {};
//
//     for (var sale in sales) {
//       if (sale.invoiceType != "B2B") continue;
//
//       final dealer = sale.customerName;
//
//       if (dealerSales.containsKey(dealer)) {
//         dealerSales[dealer] = dealerSales[dealer]! + sale.grandTotal;
//       } else {
//         dealerSales[dealer] = sale.grandTotal;
//       }
//     }
//
//     // Sort by highest sales
//     final sorted = dealerSales.entries.toList()
//       ..sort((a, b) => b.value.compareTo(a.value));
//
//     return Map.fromEntries(sorted.take(5)); // Top 5 dealers
//   }
//
//   // -----------------------------
//   // SALES SUMMARY
//   // -----------------------------
//   SalesSummary generateSalesSummary() {
//     final now = DateTime.now();
//
//     final startOfToday = DateTime(now.year, now.month, now.day);
//     final startOfWeek = startOfToday.subtract(Duration(days: now.weekday - 1));
//     final startOfMonth = DateTime(now.year, now.month);
//     final startOfYear = DateTime(now.year);
//
//     double todaySales = 0;
//     double weekSales = 0;
//     double monthSales = 0;
//     double yearSales = 0;
//
//     int todayItems = 0;
//     int weekItems = 0;
//     int monthItems = 0;
//     int yearItems = 0;
//
//     for (var sale in sales) {
//       final saleDate = sale.date;
//
//       if (saleDate.isAfter(startOfToday.subtract(const Duration(seconds: 1)))) {
//         todaySales += sale.grandTotal;
//         todayItems += sale.totalItems;
//       }
//
//       if (saleDate.isAfter(startOfWeek.subtract(const Duration(seconds: 1)))) {
//         weekSales += sale.grandTotal;
//         weekItems += sale.totalItems;
//       }
//
//       if (saleDate.isAfter(startOfMonth.subtract(const Duration(seconds: 1)))) {
//         monthSales += sale.grandTotal;
//         monthItems += sale.totalItems;
//       }
//
//       if (saleDate.isAfter(startOfYear.subtract(const Duration(seconds: 1)))) {
//         yearSales += sale.grandTotal;
//         yearItems += sale.totalItems;
//       }
//     }
//
//     return SalesSummary(
//       todaySales: todaySales,
//       weekSales: weekSales,
//       monthSales: monthSales,
//       yearSales: yearSales,
//       todayItems: todayItems,
//       weekItems: weekItems,
//       monthItems: monthItems,
//       yearItems: yearItems,
//       topSellingProducts: getTopSellingProducts(),
//     );
//   }
//
//   // -----------------------------
//   // Analytics
//   // -----------------------------
//
//   SalesAnalytics generateSalesAnalytics() {
//     final now = DateTime.now();
//
//     double today = 0;
//     double week = 0;
//     double month = 0;
//     double year = 0;
//
//     for (var sale in _sales) {
//       final date = sale.date;
//
//       if (date.year == now.year) {
//         year += sale.grandTotal;
//
//         if (date.month == now.month) {
//           month += sale.grandTotal;
//
//           if (date.day == now.day) {
//             today += sale.grandTotal;
//           }
//         }
//
//         if (date.isAfter(now.subtract(const Duration(days: 7))) &&
//             date.isBefore(now.add(const Duration(days: 1)))) {
//           week += sale.grandTotal;
//         }
//       }
//     }
//
//     return SalesAnalytics(
//       today: today,
//       yesterday: 0,
//       week: week,
//       month: month,
//       year: year,
//     );
//   }
//
//   List<SalesInvoice> getSalesBetween(DateTime start, DateTime end) {
//     return _sales.where((sale) {
//       return sale.date.isAfter(start.subtract(const Duration(days: 1))) &&
//           sale.date.isBefore(end.add(const Duration(days: 1)));
//     }).toList();
//   }
//
//   Map<DateTime, double> getDailySalesTrend(DateTime start, DateTime end) {
//     final sales = getSalesBetween(start, end);
//
//     Map<DateTime, double> trend = {};
//
//     for (var sale in sales) {
//       final day = DateTime(sale.date.year, sale.date.month, sale.date.day);
//
//       trend[day] = (trend[day] ?? 0) + sale.grandTotal;
//     }
//
//     return trend;
//   }
//
//   double getSameDayLastYearSales() {
//     final now = DateTime.now();
//     final lastYear = DateTime(now.year - 1, now.month, now.day);
//
//     return _sales
//         .where(
//           (sale) =>
//               sale.date.year == lastYear.year &&
//               sale.date.month == lastYear.month &&
//               sale.date.day == lastYear.day,
//         )
//         .fold(0, (sun, sale) => sun + sale.grandTotal);
//   }
//
//   List<SalesInvoice> getSalesByDateRange(DateTimeRange range) {
//     return sales.where((sale) {
//       return sale.date.isAfter(range.start.subtract(const Duration(days: 1))) &&
//           sale.date.isBefore(range.end.add(const Duration(days: 1)));
//     }).toList();
//   }
//
//   double getSameMonthLastYearSales() {
//     final now = DateTime.now();
//
//     return _sales
//         .where(
//           (sale) =>
//               sale.date.year == now.year - 1 && sale.date.month == now.month,
//         )
//         .fold(0, (sun, sale) => sun + sale.grandTotal);
//   }
//
//   List<Product> get lowStockProducts =>
//       _products.where((p) => p.quantity <= 5).toList();
//
//   List<MapEntry<Product?, int>> getTopSellingProducts() {
//     Map<String, int> productSales = {};
//
//     for (var sale in _sales) {
//       for (var item in sale.items) {
//         productSales[item.productId] =
//             ((productSales[item.productId] ?? 0) + item.quantity);
//       }
//     }
//
//     final sorted = productSales.entries.toList()
//       ..sort((a, b) => b.value.compareTo(a.value));
//
//     return sorted.take(5).map((entry) {
//       final product = getProductById(entry.key);
//       return MapEntry(product, entry.value);
//     }).toList();
//   }
//
//   Map<DateTime, double> generateSalesTrend(DateTimeRange range) {
//     final Map<DateTime, double> trend = {};
//
//     for (var sale in _sales) {
//       if (sale.date.isAfter(range.start.subtract(const Duration(days: 1))) &&
//           sale.date.isBefore(range.end.add(const Duration(days: 1)))) {
//         final dateKey = DateTime(
//           sale.date.year,
//           sale.date.month,
//           sale.date.day,
//         );
//
//         trend.update(
//           dateKey,
//           (value) => value + sale.grandTotal,
//           ifAbsent: () => sale.grandTotal,
//         );
//       }
//     }
//
//     return trend;
//   }
//
//   Future<void> generatePdfReport(DateTimeRange range) async {
//     final pdf = pw.Document();
//     final trend = generateSalesTrend(range);
//
//     pdf.addPage(
//       pw.Page(
//         build: (pw.Context context) {
//           return pw.Column(
//             children: [
//               pw.Text("Sales Report", style: pw.TextStyle(fontSize: 22)),
//               pw.SizedBox(height: 20),
//               ...trend.entries.map(
//                 (e) => pw.Row(
//                   mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
//                   children: [
//                     pw.Text("${e.key.toLocal()}"),
//                     pw.Text("₹ ${e.value.toStringAsFixed(2)}"),
//                   ],
//                 ),
//               ),
//             ],
//           );
//         },
//       ),
//     );
//
//     await Printing.layoutPdf(onLayout: (format) async => pdf.save());
//   }
//
//   Future<void> generateFinancialPdfReport(DateTimeRange range) async {
//     final pdf = pw.Document();
//
//     final totalSales = getTotalSales(range);
//     final totalPurchase = getTotalPurchase(range);
//     final profit = totalSales - totalPurchase;
//
//     pdf.addPage(
//       pw.Page(
//         build: (context) {
//           return pw.Column(
//             crossAxisAlignment: pw.CrossAxisAlignment.start,
//             children: [
//               pw.Text("Financial Report", style: pw.TextStyle(fontSize: 24)),
//
//               pw.SizedBox(height: 20),
//
//               pw.Text("Total Sales: ₹${totalSales.toStringAsFixed(2)}"),
//               pw.Text("Total Purchase: ₹${totalPurchase.toStringAsFixed(2)}"),
//               pw.Text("Net Profit: ₹${profit.toStringAsFixed(2)}"),
//             ],
//           );
//         },
//       ),
//     );
//
//     await Printing.layoutPdf(onLayout: (format) async => pdf.save());
//   }
//
//   Future<void> generateExcelReport(DateTimeRange range) async {
//     final excel = Excel.createExcel();
//     final sheet = excel['Sales Report'];
//
//     final trend = generateFinancialTrend(range);
//
//     // Header row
//     sheet.appendRow([
//       TextCellValue("Date"),
//       TextCellValue("Sales"),
//       TextCellValue("Purchase"),
//       TextCellValue("Profit"),
//     ]);
//
//     final sortedEntries = trend.entries.toList()
//       ..sort((a, b) => a.key.compareTo(b.key));
//
//     for (var entry in sortedEntries) {
//       final sales = entry.value["sales"] ?? 0;
//       final purchase = entry.value["purchase"] ?? 0;
//       final profit = sales - purchase;
//
//       sheet.appendRow([
//         TextCellValue("${entry.key.day}-${entry.key.month}-${entry.key.year}"),
//         DoubleCellValue(sales),
//         DoubleCellValue(purchase),
//         DoubleCellValue(profit),
//       ]);
//     }
//
//     final fileBytes = excel.encode();
//
//     if (fileBytes == null) {
//       print("Excel encoding failed");
//       return;
//     }
//
//     final directory = await getApplicationDocumentsDirectory();
//     final filePath = "${directory.path}/sales_report.xlsx";
//
//     final file = File(filePath);
//     await file.writeAsBytes(fileBytes);
//
//     print("Excel saved at: $filePath");
//   }
//
//   double compareWithLastYear(DateTimeRange range) {
//     final lastYearRange = DateTimeRange(
//       start: DateTime(range.start.year - 1, range.start.month, range.start.day),
//       end: DateTime(range.end.year - 1, range.end.month, range.end.day),
//     );
//
//     final lastYearSales = generateSalesTrend(
//       lastYearRange,
//     ).values.fold(0.0, (sun, e) => sun + e);
//
//     final currentSales = generateSalesTrend(
//       range,
//     ).values.fold(0.0, (sun, e) => sun + e);
//
//     return currentSales - lastYearSales;
//   }
//
//   double getTotalSales(DateTimeRange range) {
//     return _sales
//         .where(
//           (sale) =>
//               sale.date.isAfter(
//                 range.start.subtract(const Duration(days: 1)),
//               ) &&
//               sale.date.isBefore(range.end.add(const Duration(days: 1))),
//         )
//         .fold(0.0, (sun, sale) => sun + sale.grandTotal);
//   }
//
//   double getTotalPurchase(DateTimeRange range) {
//     return _purchaseBox.values
//         .where(
//           (purchase) =>
//               purchase.createdAt.isAfter(
//                 range.start.subtract(const Duration(days: 1)),
//               ) &&
//               purchase.createdAt.isBefore(
//                 range.end.add(const Duration(days: 1)),
//               ),
//         )
//         .fold(0.0, (sun, purchase) => sun + purchase.grandTotal);
//   }
//
//   double getNetProfit(DateTimeRange range) {
//     return getTotalSales(range) - getTotalPurchase(range);
//   }
//
//   Map<DateTime, Map<String, double>> generateFinancialTrend(
//     DateTimeRange range,
//   ) {
//     final Map<DateTime, Map<String, double>> trend = {};
//
//     for (var sale in _sales) {
//       if (_isInRange(sale.date, range)) {
//         final date = _normalizeDate(sale.date);
//
//         trend.putIfAbsent(date, () => {"sales": 0, "purchase": 0});
//
//         trend[date]!["sales"] = trend[date]!["sales"]! + sale.grandTotal;
//       }
//     }
//
//     for (var purchase in _purchaseBox.values) {
//       if (_isInRange(purchase.createdAt, range)) {
//         final date = _normalizeDate(purchase.createdAt);
//
//         trend.putIfAbsent(date, () => {"sales": 0, "purchase": 0});
//
//         trend[date]!["purchase"] =
//             trend[date]!["purchase"]! + purchase.grandTotal;
//       }
//     }
//
//     return trend;
//   }
//
//   bool _isInRange(DateTime date, DateTimeRange range) {
//     return date.isAfter(range.start.subtract(const Duration(days: 1))) &&
//         date.isBefore(range.end.add(const Duration(days: 1)));
//   }
//
//   DateTime _normalizeDate(DateTime date) {
//     return DateTime(date.year, date.month, date.day);
//   }
//
//   Map<DateTime, double> generateSalesTrendByResolution(String resolution) {
//     final Map<DateTime, double> trend = {};
//
//     for (var sale in _sales) {
//       final date = sale.date;
//       DateTime key;
//
//       if (resolution == "year") {
//         key = DateTime(date.year);
//       } else if (resolution == "month") {
//         key = DateTime(date.year, date.month);
//       } else {
//         key = DateTime(date.year, date.month, date.day);
//       }
//
//       trend[key] = (trend[key] ?? 0) + sale.grandTotal;
//     }
//
//     return trend;
//   }
//
//   Future<void> generateBranchExcelReport({
//     required String branch,
//     required DateTimeRange range,
//   }) async {
//     final excel = Excel.createExcel();
//     final sheet = excel['${branch} Report'];
//
//     // Filter sales by branch
//     List<SalesInvoice> sales = _salesBox.values.where((sale) {
//       if (branch == legacyBranch)
//         return sale.invoiceType == "B2C" && _isInRange(sale.date, range);
//       if (branch == "OST")
//         return sale.invoiceType == "B2B" && _isInRange(sale.date, range);
//       return false;
//     }).toList();
//
//     double totalSales = sales.fold(0, (sum, s) => sum + s.grandTotal);
//     double totalPurchase = 0;
//
//     if (branch == "OST") {
//       totalPurchase = _purchaseBox.values
//           .where((p) => _isInRange(p.createdAt, range))
//           .fold(0, (sum, p) => sum + p.grandTotal);
//     }
//
//     // ── Summary section ──
//     sheet.appendRow([TextCellValue("${branch} Business Report")]);
//     sheet.appendRow([
//       TextCellValue("Period:"),
//       TextCellValue(
//         "${range.start.day}-${range.start.month}-${range.start.year}"
//         " to "
//         "${range.end.day}-${range.end.month}-${range.end.year}",
//       ),
//     ]);
//     sheet.appendRow([]);
//     sheet.appendRow([TextCellValue("SUMMARY")]);
//     sheet.appendRow([
//       TextCellValue("Total Sales"),
//       DoubleCellValue(totalSales),
//     ]);
//
//     if (branch == "OST") {
//       sheet.appendRow([
//         TextCellValue("Total Purchases"),
//         DoubleCellValue(totalPurchase),
//       ]);
//       sheet.appendRow([
//         TextCellValue("Est. Profit"),
//         DoubleCellValue(totalSales - totalPurchase),
//       ]);
//     }
//
//     sheet.appendRow([]);
//
//     // ── Invoice details header ──
//     if (branch == "OST") {
//       sheet.appendRow([
//         TextCellValue("Invoice No"),
//         TextCellValue("Customer"),
//         TextCellValue("Phone"),
//         TextCellValue("Date"),
//         TextCellValue("Amount"),
//       ]);
//     } else {
//       sheet.appendRow([
//         TextCellValue("Invoice No"),
//         TextCellValue("Customer"),
//         TextCellValue("Phone"),
//         TextCellValue("Date"),
//         TextCellValue("Amount"),
//       ]);
//     }
//
//     // ── Invoice rows ──
//     for (var sale in sales..sort((a, b) => b.date.compareTo(a.date))) {
//       sheet.appendRow([
//         TextCellValue(sale.invoiceNumber),
//         TextCellValue(sale.customerName),
//         TextCellValue(sale.customerPhone),
//         TextCellValue("${sale.date.day}-${sale.date.month}-${sale.date.year}"),
//         DoubleCellValue(sale.grandTotal),
//       ]);
//     }
//
//     // ── Save file ──
//     final fileBytes = excel.encode();
//     if (fileBytes == null) return;
//
//     final directory = await getApplicationDocumentsDirectory();
//     final filePath = "${directory.path}/${branch}_report.xlsx";
//     await File(filePath).writeAsBytes(fileBytes);
//
//     print("Excel saved at: $filePath");
//   }
//
//   // ─────────────────────────────────────────────────────────────────────────────
//   // CUSTOMER DATA EXPORT (reads kidsName & kidsDob from Firestore invoices)
//   // ─────────────────────────────────────────────────────────────────────────────
//   Future<List<Map<String, dynamic>>> _fetchCustomerDataFromFirestore(
//     String branch,
//   ) async {
//     final String invoiceType = branch == legacyBranch ? "B2C" : "B2B";
//
//     final snapshot = await _firestore
//         .collection('invoices')
//         .where('invoiceType', isEqualTo: invoiceType)
//         .get();
//
//     final Map<String, Map<String, dynamic>> customerMap = {};
//
//     for (var doc in snapshot.docs) {
//       final data = doc.data();
//       final phone = data['customerPhone'] ?? '';
//
//       // ── Safely parse kidsDob ──────────────────────────────
//       String kidsDobStr = '';
//       final rawDob = data['kidsDob'];
//       if (rawDob is Timestamp) {
//         final dt = rawDob.toDate();
//         kidsDobStr =
//             "${dt.day.toString().padLeft(2, '0')}-"
//             "${dt.month.toString().padLeft(2, '0')}-"
//             "${dt.year}";
//       } else if (rawDob is String) {
//         kidsDobStr = rawDob; // already a string, use as-is
//       }
//       // ─────────────────────────────────────────────────────
//
//       customerMap[phone] = {
//         'customerName': data['customerName'] ?? '',
//         'customerPhone': phone,
//         'customerAddress': data['customerAddress'] ?? '', // ← add this
//         'kidsName': data['kidsName'] ?? '',
//         'kidsDob': kidsDobStr,
//       };
//     }
//
//     return customerMap.values.toList()..sort(
//       (a, b) =>
//           (a['customerName'] as String).compareTo(b['customerName'] as String),
//     );
//   }
//
//   Future<void> generateCustomerExcelReport(String branch) async {
//     final customers = await _fetchCustomerDataFromFirestore(branch);
//
//     final excel = Excel.createExcel();
//     final sheet = excel['${branch} Customers'];
//
//     // Header
//     sheet.appendRow([
//       TextCellValue("Customer Name"),
//       TextCellValue("Phone"),
//       TextCellValue("customerAddress"), // ← add this
//       TextCellValue("Kids Name"),
//       TextCellValue("Kids DOB"),
//     ]);
//
//     // Data rows
//     for (var c in customers) {
//       sheet.appendRow([
//         TextCellValue(c['customerName']),
//         TextCellValue(c['customerPhone']),
//         TextCellValue(c['customerAddress']), // ← add this
//         TextCellValue(c['kidsName']),
//         TextCellValue(c['kidsDob']),
//       ]);
//     }
//
//     final fileBytes = excel.encode();
//     if (fileBytes == null) return;
//
//     final directory = Directory('/storage/emulated/0/Download');
//
//     final filePath = "${directory.path}/${branch}_customers.xlsx";
//
//     await File(filePath).writeAsBytes(fileBytes);
//
//     print("Saved: $filePath");
//   }
//
//   Future<void> generateCustomerPdfReport(String branch) async {
//     final customers = await _fetchCustomerDataFromFirestore(branch);
//     final pdf = pw.Document();
//
//     pdf.addPage(
//       pw.MultiPage(
//         build: (context) => [
//           pw.Text(
//             "$branch Customer List",
//             style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
//           ),
//           pw.SizedBox(height: 6),
//           pw.Text(
//             "Total: ${customers.length} customers",
//             style: const pw.TextStyle(fontSize: 12),
//           ),
//           pw.SizedBox(height: 16),
//           pw.Table(
//             border: pw.TableBorder.all(color: PdfColors.grey300),
//             // Column widths — 5 columns now
//             columnWidths: {
//               0: const pw.FlexColumnWidth(2),
//               1: const pw.FlexColumnWidth(2),
//               2: const pw.FlexColumnWidth(3), // address gets more space
//               3: const pw.FlexColumnWidth(2),
//               4: const pw.FlexColumnWidth(2),
//             },
//             children: [
//               // Header row
//               pw.TableRow(
//                 decoration: const pw.BoxDecoration(color: PdfColors.grey200),
//                 children: [
//                   _pdfCell("Customer Name", bold: true),
//                   _pdfCell("Phone", bold: true),
//                   _pdfCell("customerAddress", bold: true), // ← add this
//                   _pdfCell("Kids Name", bold: true),
//                   _pdfCell("Kids DOB", bold: true),
//                 ],
//               ),
//
//               // Data rows
//               ...customers.map(
//                 (c) => pw.TableRow(
//                   children: [
//                     _pdfCell(c['customerName']),
//                     _pdfCell(c['customerPhone']),
//                     _pdfCell(c['customerAddress']), // ← add this
//                     _pdfCell(c['kidsName']),
//                     _pdfCell(c['kidsDob']),
//                   ],
//                 ),
//               ),
//             ],
//           ),
//         ],
//       ),
//     );
//
//     await Printing.layoutPdf(onLayout: (format) async => pdf.save());
//   }
//
//   // Helper for PDF table cells
//   pw.Widget _pdfCell(String text, {bool bold = false}) {
//     return pw.Padding(
//       padding: const pw.EdgeInsets.all(6),
//       child: pw.Text(
//         text,
//         style: pw.TextStyle(
//           fontSize: 10,
//           fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
//         ),
//       ),
//     );
//   }
//
//   // pdf code
//   Future<void> generateBranchReport({
//     required String branch,
//     required DateTimeRange range,
//   }) async {
//     final pdf = pw.Document();
//
//     List<SalesInvoice> sales = _salesBox.values.where((sale) {
//       if (branch == legacyBranch) {
//         return sale.invoiceType == "B2C" && _isInRange(sale.date, range);
//       }
//
//       if (branch == "OST") {
//         return sale.invoiceType == "B2B" && _isInRange(sale.date, range);
//       }
//
//       return false;
//     }).toList();
//
//     double totalSales = sales.fold(0, (sum, sale) => sum + sale.grandTotal);
//
//     double totalPurchase = 0;
//
//     if (branch == "OST") {
//       totalPurchase = _purchaseBox.values
//           .where((p) => _isInRange(p.createdAt, range))
//           .fold(0, (sum, p) => sum + p.grandTotal);
//     }
//
//     double profit = totalSales - totalPurchase;
//
//     final lastYearRange = DateTimeRange(
//       start: DateTime(range.start.year - 1, range.start.month, range.start.day),
//       end: DateTime(range.end.year - 1, range.end.month, range.end.day),
//     );
//
//     double lastYearSales = _salesBox.values
//         .where((sale) {
//           if (branch == legacyBranch) {
//             return sale.invoiceType == "B2C" &&
//                 _isInRange(sale.date, lastYearRange);
//           }
//
//           if (branch == "OST") {
//             return sale.invoiceType == "B2B" &&
//                 _isInRange(sale.date, lastYearRange);
//           }
//
//           return false;
//         })
//         .fold(0, (sum, sale) => sum + sale.grandTotal);
//
//     double lastYearComparison = totalSales - lastYearSales;
//
//     final topProducts = getTopSellingProducts();
//
//     pdf.addPage(
//       pw.MultiPage(
//         build: (context) => [
//           pw.Text(
//             "$branch Business Report",
//             style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
//           ),
//
//           pw.SizedBox(height: 10),
//
//           pw.Text(
//             "Period: ${range.start.day}-${range.start.month}-${range.start.year}"
//             " to "
//             "${range.end.day}-${range.end.month}-${range.end.year}",
//           ),
//
//           pw.SizedBox(height: 20),
//
//           pw.Text("Financial Summary", style: pw.TextStyle(fontSize: 18)),
//
//           pw.SizedBox(height: 10),
//
//           pw.Table(
//             border: pw.TableBorder.all(),
//             children: [
//               _row("Total Sales", totalSales),
//
//               if (branch == "OST") _row("Total Purchases", totalPurchase),
//
//               if (branch == "OST") _row("Estimated Profit", profit),
//
//               _row("Last Year Comparison", lastYearComparison),
//             ],
//           ),
//
//           pw.SizedBox(height: 20),
//
//           pw.Text("Top Selling Products", style: pw.TextStyle(fontSize: 18)),
//
//           pw.SizedBox(height: 10),
//
//           pw.Table(
//             border: pw.TableBorder.all(),
//             children: [
//               pw.TableRow(
//                 children: [
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Product"),
//                   ),
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Quantity Sold"),
//                   ),
//                 ],
//               ),
//
//               ...topProducts.map((entry) {
//                 return pw.TableRow(
//                   children: [
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(entry.key?.name ?? "Unknown"),
//                     ),
//
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(entry.value.toString()),
//                     ),
//                   ],
//                 );
//               }),
//             ],
//           ),
//
//           pw.SizedBox(height: 20),
//
//           pw.Text("Sales Details", style: pw.TextStyle(fontSize: 18)),
//
//           pw.SizedBox(height: 10),
//
//           pw.Table(
//             border: pw.TableBorder.all(),
//             children: [
//               pw.TableRow(
//                 children: [
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Invoice"),
//                   ),
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Customer"),
//                   ),
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Date"),
//                   ),
//                   pw.Padding(
//                     padding: const pw.EdgeInsets.all(6),
//                     child: pw.Text("Amount"),
//                   ),
//                 ],
//               ),
//
//               ...sales.map((sale) {
//                 return pw.TableRow(
//                   children: [
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(sale.invoiceNumber),
//                     ),
//
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(sale.customerName),
//                     ),
//
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(
//                         "${sale.date.day}/${sale.date.month}/${sale.date.year}",
//                       ),
//                     ),
//
//                     pw.Padding(
//                       padding: const pw.EdgeInsets.all(6),
//                       child: pw.Text(
//                         "Rs.${sale.grandTotal.toStringAsFixed(2)}",
//                       ),
//                     ),
//                   ],
//                 );
//               }),
//             ],
//           ),
//         ],
//       ),
//     );
//
//     await Printing.layoutPdf(onLayout: (format) async => pdf.save());
//   }
//
//   pw.TableRow _row(String title, double value) {
//     return pw.TableRow(
//       children: [
//         pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(title)),
//         pw.Padding(
//           padding: const pw.EdgeInsets.all(6),
//           child: pw.Text("Rs.${value.toStringAsFixed(2)}"),
//         ),
//       ],
//     );
//   }
//
//   DocumentSnapshot? _lastSalesDoc;
//   bool _hasMoreSales = true;
//   bool _isFetchingSales = false;
//
//   // bool _isLoadingSales = false;
//   //
//   // bool get isLoadingSales => _isLoadingSales;
//
//   bool get hasMoreSales => _hasMoreSales;
//
//   bool get isFetchingSales => _isFetchingSales;
//
//   Future<void> loadMoreSales({bool reset = false}) async {
//     if (reset) {
//       _lastSalesDoc = null;
//       _hasMoreSales = true;
//       _sales.clear();
//       _salesBox.clear();
//       notifyListeners();
//     }
//
//     if (_isFetchingSales || !_hasMoreSales) return;
//
//     _isFetchingSales = true;
//     notifyListeners();
//
//     Query query = FirebaseFirestore.instance
//         .collection('invoices')
//         .orderBy('date', descending: true)
//         .limit(20);
//
//     if (_lastSalesDoc != null) {
//       query = query.startAfterDocument(_lastSalesDoc!);
//     }
//
//     final snapshot = await query.get();
//
//     if (snapshot.docs.isNotEmpty) {
//       _lastSalesDoc = snapshot.docs.last;
//
//       for (var doc in snapshot.docs) {
//         final data = doc.data() as Map<String, dynamic>;
//
//         final itemsData = (data['items'] ?? []) as List;
//
//         final sale = SalesInvoice(
//           id: doc.id,
//           invoiceNumber: data['invoiceNumber'] ?? '',
//           customerName: data['customerName'] ?? '',
//           customerPhone: data['customerPhone'] ?? '',
//           date: (data['date'] as Timestamp).toDate(),
//           billType: data['invoiceType'] == "B2B" ? BillType.b2b : BillType.b2c,
//           invoiceType: data['invoiceType'] ?? '',
//           grandTotal: (data['grandTotal'] ?? 0).toDouble(),
//           totalItems: itemsData.length,
//           paymentMode: PaymentMode.values.firstWhere(
//             (e) => e.name == (data['paymentMode'] ?? 'cash'),
//             orElse: () => PaymentMode.cash,
//           ),
//           items: itemsData
//               .map((e) => InvoiceItem.fromJson(Map<String, dynamic>.from(e)))
//               .toList(),
//         );
//
//         if (!_sales.any((s) => s.id == sale.id)) {
//           _sales.add(sale); // ← was: _sales.insert(0, sale)
//
//           _salesBox.put(sale.id, sale);
//         }
//       }
//     }
//
//     if (snapshot.docs.length < 20) {
//       _hasMoreSales = false;
//     }
//
//     _isFetchingSales = false;
//     notifyListeners();
//   }
//
//   // Future<void> fetchSalesFromFirebase() async {
//   //
//   //   final snapshot = await FirebaseFirestore.instance
//   //       .collection('invoices')
//   //       .orderBy('date', descending: true)
//   //       .get();
//   //
//   //   final box = Hive.box<SalesInvoice>('salesBox');
//   //
//   //   for (var doc in snapshot.docs) {
//   //
//   //     final data = doc.data();
//   //
//   //     final sale = SalesInvoice.fromJson(data, doc.id);
//   //
//   //     box.put(sale.id, sale);
//   //
//   //   }
//   //
//   //   notifyListeners();
//   // }
//
//   Map<String, dynamic> getSalesSummary() {
//     final now = DateTime.now();
//
//     double todaySales = 0;
//     double monthSales = 0;
//     int todayBills = 0;
//     int totalItems = 0;
//
//     for (var sale in sales) {
//       if (sale.invoiceType != "B2C") continue;
//
//       if (sale.date.year == now.year &&
//           sale.date.month == now.month &&
//           sale.date.day == now.day) {
//         todaySales += sale.grandTotal;
//         todayBills++;
//       }
//
//       if (sale.date.year == now.year && sale.date.month == now.month) {
//         monthSales += sale.grandTotal;
//       }
//
//       totalItems += sale.totalItems;
//     }
//
//     return {
//       "todaySales": todaySales,
//       "monthSales": monthSales,
//       "todayBills": todayBills,
//       "items": totalItems,
//     };
//   }
//
//   Map<String, dynamic> getOstSummary() {
//     final now = DateTime.now();
//
//     double todaySales = 0;
//     double monthSales = 0;
//     double totalSales = 0;
//     double totalPending = 0;
//
//     for (var sale in sales) {
//       if (sale.invoiceType != "B2B") continue;
//
//       totalSales += sale.grandTotal;
//
//       if (sale.date.year == now.year &&
//           sale.date.month == now.month &&
//           sale.date.day == now.day) {
//         todaySales += sale.grandTotal;
//       }
//
//       if (sale.date.year == now.year && sale.date.month == now.month) {
//         monthSales += sale.grandTotal;
//       }
//
//       if (sale.isCredit) {
//         totalPending += sale.grandTotal;
//       }
//     }
//
//     double totalPurchases = purchases.fold(0, (sum, p) => sum + p.grandTotal);
//
//     double estimatedProfit = totalSales - totalPurchases;
//
//     return {
//       "todaySales": todaySales,
//       "monthSales": monthSales,
//       "totalSales": totalSales,
//       "totalPurchases": totalPurchases,
//       "pending": totalPending,
//       "profit": estimatedProfit,
//     };
//   }
//
//   // Get single invoice by ID
//   Future<Map<String, dynamic>?> getInvoiceById(String invoiceId) async {
//     try {
//       final doc = await _firestore.collection('invoices').doc(invoiceId).get();
//       if (doc.exists) {
//         return doc.data();
//       }
//       return null;
//     } catch (e) {
//       print("Error fetching invoice: $e");
//       return null;
//     }
//   }
//
//   // Update invoice in Firestore
//   Future<void> updateInvoice(
//     String invoiceId,
//     Map<String, dynamic> updatedData,
//   ) async {
//     try {
//       // Get old invoice data first for sales calculations
//       final oldDoc = await _firestore
//           .collection('invoices')
//           .doc(invoiceId)
//           .get();
//       final oldData = oldDoc.data();
//
//       if (oldData != null) {
//         final oldGrandTotal = (oldData['grandTotal'] ?? 0).toDouble();
//         final newGrandTotal = (updatedData['grandTotal'] ?? 0).toDouble();
//
//         // Update the invoice
//         await _firestore.collection('invoices').doc(invoiceId).update({
//           ...updatedData,
//           'updatedAt': FieldValue.serverTimestamp(),
//         });
//
//         // Update local sales list
//         final localIndex = _sales.indexWhere((s) => s.id == invoiceId);
//         if (localIndex != -1) {
//           // Update local SalesInvoice object
//           final updatedSale = SalesInvoice(
//             id: invoiceId,
//             invoiceNumber:
//                 updatedData['invoiceNumber'] ??
//                 _sales[localIndex].invoiceNumber,
//             customerName:
//                 updatedData['customerName'] ?? _sales[localIndex].customerName,
//             customerPhone:
//                 updatedData['customerPhone'] ??
//                 _sales[localIndex].customerPhone,
//             date: updatedData['date'] != null
//                 ? (updatedData['date'] as Timestamp).toDate()
//                 : _sales[localIndex].date,
//             items: _sales[localIndex].items,
//             // Keep existing items or update
//             billType: updatedData['invoiceType'] == "B2B"
//                 ? BillType.b2b
//                 : BillType.b2c,
//             invoiceType:
//                 updatedData['invoiceType'] ?? _sales[localIndex].invoiceType,
//             grandTotal: newGrandTotal,
//             totalItems: _sales[localIndex].totalItems,
//             paymentMode: _sales[localIndex].paymentMode,
//           );
//           _sales[localIndex] = updatedSale;
//
//           // Update Hive
//           _salesBox.put(invoiceId, updatedSale);
//         }
//
//         notifyListeners();
//       }
//     } catch (e) {
//       print("Error updating invoice: $e");
//       rethrow;
//     }
//   }
//
//   // Delete invoice from Firestore
//   Future<void> deleteInvoice(String invoiceId) async {
//     try {
//       final doc = await _firestore.collection('invoices').doc(invoiceId).get();
//       final invoiceData = doc.data();
//
//       if (invoiceData != null) {
//         // ── Restore product stock ──────────────────────────────
//         final itemsData = (invoiceData['items'] ?? []) as List;
//
//         for (var itemMap in itemsData) {
//           final productId = itemMap['productId'] as String?;
//           final qty = (itemMap['quantity'] ?? 0) as int;
//
//           if (productId == null) continue;
//
//           // Update in memory
//           final index = _products.indexWhere((p) => p.id == productId);
//           if (index != -1) {
//             _products[index].quantity += qty;
//             _productsBox.put(productId, _products[index]);
//
//             // Sync restored stock to Firestore
//             await _firestore.collection('products').doc(productId).update({
//               'quantity': _products[index].quantity,
//             });
//           }
//         }
//         // ──────────────────────────────────────────────────────
//
//         // Delete PDF from Storage if exists
//         final pdfUrl = invoiceData['pdfUrl'];
//         if (pdfUrl != null) {
//           try {
//             final storageRef = FirebaseStorage.instance.refFromURL(pdfUrl);
//             await storageRef.delete();
//           } catch (e) {
//             print("Error deleting PDF: $e");
//           }
//         }
//
//         // Delete invoice from Firestore
//         await _firestore.collection('invoices').doc(invoiceId).delete();
//
//         // Remove from local list and Hive
//         _sales.removeWhere((s) => s.id == invoiceId);
//         _salesBox.delete(invoiceId);
//
//         notifyListeners();
//       }
//     } catch (e) {
//       print("Error deleting invoice: $e");
//       rethrow;
//     }
//   }
// }
//
// // -----------------------------
// // PURCHASE INVOICE HELPERS
// // -----------------------------
// extension PurchaseInvoiceHelpers on PurchaseInvoice {
//   int get totalItems => items.fold(0, (sun, item) => sun + item.quantity);
//
//   double get grandTotal => total; // or subtotal + gstAmount
//
//   String dealerNameFrom(List<Dealer> dealers) {
//     final dealer = dealers.firstWhere(
//       (d) => d.id == dealerId,
//       orElse: () => Dealer(
//         id: dealerId,
//         name: "Unknown",
//         phone: '',
//         email: '',
//         address: '',
//         gstin: '',
//         paymentTerms: PaymentTerms.cash(),
//       ),
//     );
//     return dealer.name;
//   }
// }
