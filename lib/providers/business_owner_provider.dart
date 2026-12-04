import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/business_owner.dart';

class BusinessOwnerProvider with ChangeNotifier {
  BusinessOwner? _currentOwner;
  String? _resolvedBusinessName;
  bool _isLoading = false;
  String? _errorMessage;
  String? _deactivationMessage;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _ownerStatusSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _subscriptionStatusSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _planStatusSubscription;
  bool _ownerStatusVerified = false;
  bool _subscriptionStatusVerified = false;
  bool _planStatusVerified = false;
  String? _accessVerificationError;
  String? _watchedPlanId;
  bool _hasRefreshedTokenForSession = false;

  BusinessOwner? get currentOwner => _currentOwner;
  String? get deactivationMessage => _deactivationMessage;
  String? get accessVerificationError => _accessVerificationError;
  bool get isAccessVerified =>
      _ownerStatusVerified &&
      _subscriptionStatusVerified &&
      _planStatusVerified;
  String? get shopId => _currentOwner?.shopId;
  String? get businessName =>
      _currentOwner?.businessName ?? _resolvedBusinessName;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  final _auth = FirebaseAuth.instance;
  final _firestore = FirebaseFirestore.instance;

  // ─── Sign In ───────────────────────────────────────────────────────────────
  Future<bool> signIn(String emailOrPhone, String password) async {
    _currentOwner = null;
    _resolvedBusinessName = null;
    _errorMessage = null;
    _deactivationMessage = null;
    _accessVerificationError = null;
    _ownerStatusVerified = false;
    _subscriptionStatusVerified = false;
    _planStatusVerified = false;
    _hasRefreshedTokenForSession = false;
    _setLoading(true);

    try {
      // Determine whether the input looks like an email or phone
      final String emailToUse = emailOrPhone.contains('@')
          ? emailOrPhone.trim()
          : emailOrPhone.trim(); // phone-based lookup handled below

      UserCredential cred;
      if (emailOrPhone.contains('@')) {
        cred = await _auth.signInWithEmailAndPassword(
          email: emailToUse,
          password: password.trim(),
        );
      } else {
        // Mobile number: look up the email in Firestore first
        final snap = await _firestore
            .collection('business_owners')
            .where('mobileNumber', isEqualTo: emailOrPhone.trim())
            .limit(1)
            .get(const GetOptions(source: Source.server));

        if (snap.docs.isEmpty) {
          _errorMessage = 'No account found for this mobile number.';
          _setLoading(false);
          return false;
        }
        final email = snap.docs.first['email'] as String;
        cred = await _auth.signInWithEmailAndPassword(
          email: email,
          password: password.trim(),
        );
      }

      await _loadProfile(cred.user!.uid);
      if (_currentOwner == null) {
        await _auth.signOut();
        _setLoading(false);
        return false;
      }
      _setLoading(false);
      return true;
    } on FirebaseAuthException catch (e) {
      _errorMessage = _authErrorMessage(e.code);
      _setLoading(false);
      return false;
    } catch (e) {
      _errorMessage = 'Login failed. Please try again.';
      _setLoading(false);
      return false;
    }
  }

  // ─── Load profile from Firestore ──────────────────────────────────────────
  Future<void> _loadProfile(String uid) async {
    _currentOwner = null;
    _resolvedBusinessName = null;
    try {
      final adminDoc = await _firestore
          .collection('admins')
          .doc(uid)
          .get(const GetOptions(source: Source.server));
      if (adminDoc.exists) {
        final data = adminDoc.data();
        final assignedShopId =
            (data?['shopId'] ?? data?['businessId'] ?? data?['ownerId'])
                as String?;
        if (assignedShopId != null && assignedShopId.isNotEmpty) {
          final shopDoc = await _firestore
              .collection('business_owners')
              .doc(assignedShopId)
              .get(const GetOptions(source: Source.server));
          final shopData = shopDoc.data();
          if (shopData != null) {
            _acceptOwnerProfile(shopData);
            return;
          }
        }
        _errorMessage = 'No business owner is assigned to this admin.';
        notifyListeners();
        return;
      }

      final ownerDoc = await _firestore
          .collection('business_owners')
          .doc(uid)
          .get(const GetOptions(source: Source.server));
      if (ownerDoc.exists) {
        final data = ownerDoc.data();
        if (data != null) {
          final linkedShopId =
              (data['shopId'] ?? data['businessId'] ?? data['ownerId'])
                  as String?;
          if (linkedShopId != null &&
              linkedShopId.isNotEmpty &&
              linkedShopId != uid) {
            final shopDoc = await _firestore
                .collection('business_owners')
                .doc(linkedShopId)
                .get(const GetOptions(source: Source.server));
            if (shopDoc.exists) {
              final shopData = shopDoc.data();
              if (shopData != null) {
                _acceptOwnerProfile(shopData);
                return;
              }
            }
            _errorMessage = 'The assigned business owner could not be found.';
            notifyListeners();
            return;
          }
          _acceptOwnerProfile(data);
          return;
        }
      }
    } catch (_) {
      _errorMessage = 'Unable to load the assigned business owner.';
    }
    notifyListeners();
  }

  void _acceptOwnerProfile(Map<String, dynamic> data) {
    final status = data['accountStatus']?.toString();
    if (data['archivedAt'] != null ||
        status == 'inactive' ||
        status == 'suspended') {
      _deactivationMessage =
          'Your account has been deactivated. Please contact your admin.';
      _errorMessage = _deactivationMessage;
      return;
    }
    _currentOwner = BusinessOwner.fromJson(data);
    _resolvedBusinessName = _currentOwner?.businessName;
    final owner = _currentOwner;
    if (owner != null && owner.uid.isNotEmpty) {
      _watchOwnerAccess(owner.uid, owner.shopId);
    }
    notifyListeners();
  }

  void _watchOwnerAccess(String uid, String shopId) {
    unawaited(_ownerStatusSubscription?.cancel());
    unawaited(_subscriptionStatusSubscription?.cancel());
    unawaited(_planStatusSubscription?.cancel());
    _ownerStatusVerified = false;
    _subscriptionStatusVerified = false;
    _planStatusVerified = false;
    _watchedPlanId = null;
    _accessVerificationError = 'Verifying your account access with Firebase…';

    _ownerStatusSubscription = _firestore
        .collection('business_owners')
        .doc(uid)
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snapshot) {
            if (snapshot.metadata.isFromCache) {
              _ownerStatusVerified = false;
              _setAccessVerificationError(null, 'business_owners/$uid');
              notifyListeners();
              return;
            }
            final data = snapshot.data();
            final status = data?['accountStatus']?.toString();
            if (!snapshot.exists || data == null) {
              _ownerStatusVerified = false;
              _accessVerificationError =
                  'Required account information is missing. Contact support.';
              notifyListeners();
              return;
            }
            if (data['archivedAt'] != null || status == 'inactive') {
              _deactivationMessage =
                  'Your account is deactivated. Contact Super Admin.';
              _errorMessage = _deactivationMessage;
              _accessVerificationError = _deactivationMessage;
              _ownerStatusVerified = false;
              notifyListeners();
              return;
            }
            if (status != null && status != 'active') {
              _ownerStatusVerified = false;
              _accessVerificationError = status == 'suspended'
                  ? 'Your account is suspended. Contact Super Admin.'
                  : 'Account configuration error. Contact support.';
              _errorMessage = _accessVerificationError;
              notifyListeners();
              return;
            }
            _deactivationMessage = null;
            if (_errorMessage != null &&
                _errorMessage!.contains('deactivated')) {
              _errorMessage = null;
            }
            _ownerStatusVerified = true;
            _clearAccessVerificationErrorWhenVerified();
            notifyListeners();
          },
          onError: (Object error, StackTrace stackTrace) {
            _ownerStatusVerified = false;
            _setAccessVerificationError(error, 'business_owners/$uid');
            notifyListeners();
          },
        );

    _subscriptionStatusSubscription = _firestore
        .collection('subscriptions')
        .doc(uid)
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snapshot) {
            if (snapshot.metadata.isFromCache) {
              _subscriptionStatusVerified = false;
              _planStatusVerified = false;
              _setAccessVerificationError(null, 'subscriptions/$uid');
              notifyListeners();
              return;
            }
            final data = snapshot.data();
            final now = DateTime.now();
            final startAt = _asDateTime(data?['startAt']);
            final expiresAt = _asDateTime(data?['expiresAt']);
            if (!snapshot.exists || data == null) {
              _subscriptionStatusVerified = false;
              _planStatusVerified = false;
              _accessVerificationError =
                  'Required subscription information is missing. Contact support.';
              _errorMessage = _accessVerificationError;
              notifyListeners();
              return;
            }
            if (data['ownerUid'] != uid || data['shopId'] != shopId) {
              _subscriptionStatusVerified = false;
              _planStatusVerified = false;
              _accessVerificationError =
                  'Account configuration error. Contact support.';
              _errorMessage = _accessVerificationError;
              notifyListeners();
              return;
            }
            if (data['status'] == 'suspended') {
              _subscriptionStatusVerified = false;
              _planStatusVerified = false;
              _accessVerificationError =
                  'Your subscription is currently suspended.';
              _errorMessage = _accessVerificationError;
              notifyListeners();
              return;
            }
            if (data['status'] != 'active' ||
                expiresAt == null ||
                !expiresAt.isAfter(now)) {
              _subscriptionStatusVerified = false;
              _planStatusVerified = false;
              _accessVerificationError =
                  'Your subscription has expired or is not active. Contact Super Admin.';
              _errorMessage = _accessVerificationError;
              notifyListeners();
              return;
            }
            if ((data['startAt'] != null && startAt == null) ||
                (startAt != null && startAt.isAfter(now)) ||
                data['planId'] is! String) {
              _subscriptionStatusVerified = false;
              _planStatusVerified = false;
              _accessVerificationError =
                  'Account configuration error. Contact support.';
              _errorMessage = _accessVerificationError;
              notifyListeners();
              return;
            }
            _subscriptionStatusVerified = true;
            final planId = data['planId'] as String;
            if (_watchedPlanId != planId) _watchAssignedPlan(planId);
            _clearAccessVerificationErrorWhenVerified();
            notifyListeners();
          },
          onError: (Object error, StackTrace stackTrace) {
            _subscriptionStatusVerified = false;
            _planStatusVerified = false;
            _setAccessVerificationError(error, 'subscriptions/$uid');
            notifyListeners();
          },
        );
  }

  void _watchAssignedPlan(String planId) {
    unawaited(_planStatusSubscription?.cancel());
    _watchedPlanId = planId;
    _planStatusVerified = false;
    _planStatusSubscription = _firestore
        .collection('super_admin_subscription_plans')
        .doc(planId)
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snapshot) {
            if (snapshot.metadata.isFromCache) {
              _planStatusVerified = false;
              _setAccessVerificationError(
                null,
                'super_admin_subscription_plans/$planId',
              );
              notifyListeners();
              return;
            }
            final limits = snapshot.data()?['limits'];
            if (!snapshot.exists || limits is! Map) {
              _planStatusVerified = false;
              _accessVerificationError =
                  'Required subscription plan information is missing. Contact support.';
              notifyListeners();
              return;
            }
            if (snapshot.data()?['active'] != true) {
              _planStatusVerified = false;
              _accessVerificationError =
                  'The assigned subscription plan is inactive. Contact Super Admin.';
              notifyListeners();
              return;
            }
            _planStatusVerified = true;
            _clearAccessVerificationErrorWhenVerified();
            notifyListeners();
          },
          onError: (Object error, StackTrace stackTrace) {
            _planStatusVerified = false;
            _setAccessVerificationError(
              error,
              'super_admin_subscription_plans/$planId',
            );
            notifyListeners();
          },
        );
  }

  DateTime? _asDateTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  void _setAccessVerificationError(Object? error, String documentPath) {
    final diagnosticReference = DateTime.now().microsecondsSinceEpoch
        .toRadixString(36);
    final code = error is FirebaseException ? error.code : null;
    if (kDebugMode) {
      debugPrint(
        '[OwnerAccess][$diagnosticReference] operation=read '
        'path=$documentPath firebaseCode=${code ?? 'cache'}',
      );
    }
    if (code == 'unauthenticated') {
      unawaited(_refreshExpiredSessionOnce());
    }
    _accessVerificationError = switch (code) {
      'permission-denied' =>
        'Firebase denied an account verification read. Contact support with reference $diagnosticReference.',
      'unauthenticated' =>
        'Your session has expired. Please sign in again. Reference: $diagnosticReference.',
      'unavailable' || 'deadline-exceeded' || 'network-request-failed' =>
        'No internet connection. Check your connection and retry. Reference: $diagnosticReference.',
      null when error == null =>
        'Waiting for a server connection to verify account access…',
      _ =>
        'Unable to verify account access. Contact support with reference $diagnosticReference.',
    };
  }

  Future<void> _refreshExpiredSessionOnce() async {
    if (_hasRefreshedTokenForSession) return;
    final user = _auth.currentUser;
    if (user == null) return;
    _hasRefreshedTokenForSession = true;
    try {
      await user.getIdToken(true).timeout(const Duration(seconds: 15));
      if (_auth.currentUser?.uid == user.uid &&
          _currentOwner?.uid == user.uid) {
        _watchOwnerAccess(_currentOwner!.uid, _currentOwner!.shopId);
      }
    } on FirebaseAuthException catch (error) {
      if (kDebugMode) {
        debugPrint(
          '[OwnerAccess] One token refresh attempt failed: ${error.code}',
        );
      }
    } on TimeoutException {
      if (kDebugMode) {
        debugPrint('[OwnerAccess] Token refresh timed out.');
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[OwnerAccess] Token refresh failed: ${error.runtimeType}');
      }
    }
  }

  void _clearAccessVerificationErrorWhenVerified() {
    if (isAccessVerified) _accessVerificationError = null;
  }

  Future<void> retryAccessCheck() async {
    final owner = _currentOwner;
    if (owner != null) {
      _watchOwnerAccess(owner.uid, owner.shopId);
      return;
    }
    final uid = _auth.currentUser?.uid;
    if (uid != null) await _loadProfile(uid);
  }

  Future<void> loadProfileForCurrentUser() async {
    final user = _auth.currentUser;
    if (user != null &&
        _currentOwner == null &&
        _resolvedBusinessName == null) {
      await _loadProfile(user.uid);
      if (_deactivationMessage != null) await signOut();
    }
  }

  // ─── Sign Out ─────────────────────────────────────────────────────────────
  Future<void> signOut() async {
    unawaited(_ownerStatusSubscription?.cancel());
    unawaited(_subscriptionStatusSubscription?.cancel());
    unawaited(_planStatusSubscription?.cancel());
    _ownerStatusSubscription = null;
    _subscriptionStatusSubscription = null;
    _planStatusSubscription = null;
    _ownerStatusVerified = false;
    _subscriptionStatusVerified = false;
    _planStatusVerified = false;
    _watchedPlanId = null;
    _hasRefreshedTokenForSession = false;
    await _auth.signOut();
    _currentOwner = null;
    _resolvedBusinessName = null;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_ownerStatusSubscription?.cancel());
    unawaited(_subscriptionStatusSubscription?.cancel());
    unawaited(_planStatusSubscription?.cancel());
    super.dispose();
  }

  // ─── Helpers ──────────────────────────────────────────────────────────────
  void _setLoading(bool val) {
    _isLoading = val;
    notifyListeners();
  }

  String _authErrorMessage(String code) {
    switch (code) {
      case 'user-not-found':
        return 'No account found with this email.';
      case 'wrong-password':
        return 'Incorrect password.';
      case 'invalid-email':
        return 'Invalid email address.';
      case 'email-already-in-use':
        return 'An account with this email already exists.';
      case 'weak-password':
        return 'Password must be at least 6 characters.';
      case 'invalid-credential':
        return 'Invalid credentials. Please check and try again.';
      default:
        return 'Authentication error. Please try again.';
    }
  }
}
