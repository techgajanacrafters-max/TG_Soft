import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tgsoft/main.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/business_owner_provider.dart';
import '../providers/inventory_provider.dart';
import '../services/admin_pin_service.dart';
import 'employee_form_page.dart';
import '../themeData/colors.dart';
import 'bank_page.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';
import '../widgets/tgsoft_watermark.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();

    final totalProducts = provider.products.length;
    final totalSales = provider.sales.length;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text("Admin Profile"),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: Stack(
        children: [
          const TgSoftWatermark(size: 300, opacity: 0.035),
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const EmployeeFormPage()),
                      );
                    },
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Add Employees'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.brand600,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _buildStatsCard(
                  totalProducts: totalProducts,
                  totalSales: totalSales,
                  inventoryProvider: provider,
                ),
                const SizedBox(height: 16),
                _SubscriptionDetailsCard(
                  ownerUid: context
                      .watch<BusinessOwnerProvider>()
                      .currentOwner
                      ?.uid,
                  shopId: context.watch<BusinessOwnerProvider>().shopId,
                ),
                const SizedBox(height: 16),
                _buildSettingsCard(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ================= STATS CARD =================

  Widget _buildStatsCard({
    required int totalProducts,
    required int totalSales,
    required InventoryProvider inventoryProvider,
  }) {
    return Card(
      elevation: 23,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.brand400, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Business Overview",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildStatItem("Products", totalProducts.toString()),
                ),
                Expanded(
                  child: _buildStatItem(
                    "Sales Invoices",
                    totalSales.toString(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(children: [_buildLowStockStat(inventoryProvider)]),
          ],
        ),
      ),
    );
  }

  Widget _buildLowStockStat(InventoryProvider provider) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("Low Stock Items", style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 4),
          if (provider.productLoadError != null)
            Row(
              children: [
                const Text(
                  'Unavailable',
                  style: TextStyle(color: Colors.red, fontSize: 12),
                ),
                TextButton(
                  onPressed: provider.retryProducts,
                  child: const Text('Retry'),
                ),
              ],
            )
          else if (provider.isLoadingProducts &&
              !provider.hasLoadedInitialProductBatch)
            const SizedBox(
              width: 18,
              height: 18,
              child: GlobalLoadingAnimation(strokeWidth: 2),
            )
          else
            Text(
              provider.lowStockProducts.length.toString(),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
        ],
      ),
    );
  }

  Widget _buildStatItem(String title, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(color: Colors.grey)),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  // ================= SETTINGS CARD =================

  Widget _buildSettingsCard(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Colors.grey, width: 1),
      ),

      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.account_balance),
            title: const Text("Manage Banks"),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const BankPage()),
              );
            },
          ),
          // const Divider(height: 1),
          // ListTile(
          //   leading: const Icon(Icons.lock),
          //   title: const Text("Change Password"),
          //   onTap: () {
          //     ScaffoldMessenger.of(context).showSnackBar(
          //       const SnackBar(content: Text("Change Password Coming Soon")),
          //     );
          //   },
          // ),
          // const Divider(height: 1),
          // ListTile(
          //   leading: const Icon(Icons.settings),
          //   title: const Text("App Settings"),
          //   onTap: () {
          //     ScaffoldMessenger.of(context).showSnackBar(
          //       const SnackBar(content: Text("Settings Coming Soon")),
          //     );
          //   },
          // ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.lock_reset_rounded),
            title: const Text('Reset Admin PIN'),
            onTap: () => _showAdminPinResetDialog(context),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.logout, color: AppColors.error),
            title: const Text(
              "Logout",
              style: TextStyle(color: AppColors.error),
            ),
            onTap: () => _showLogoutDialog(context),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.asset(
                    'assets/logo/tg logo.jpeg',
                    width: 22,
                    height: 22,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  "TGSoft Platform",
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.black45,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showAdminPinResetDialog(BuildContext context) async {
    final currentUser = FirebaseAuth.instance.currentUser;
    final ownerProvider = Provider.of<BusinessOwnerProvider>(
      context,
      listen: false,
    );
    final ownerEmail = currentUser?.email ?? ownerProvider.currentOwner?.email;

    final bool? resetSuccess = await showDialog<bool>(
      context: context,
      builder: (_) => AdminPinResetDialog(
        ownerEmail: ownerEmail,
        onReset: (password, newPin) async {
          if (currentUser == null || ownerEmail == null || ownerEmail.isEmpty) {
            throw StateError('Owner session not found. Please sign in again.');
          }
          final credential = EmailAuthProvider.credential(
            email: ownerEmail,
            password: password,
          );
          await currentUser.reauthenticateWithCredential(credential);
          await AdminPinService().setPin(newPin);
        },
      ),
    );

    if (resetSuccess == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Admin PIN reset successfully.'),
          backgroundColor: AppColors.brand700,
        ),
      );
    }
  }

  // ================= LOGOUT DIALOG =================

  void _showLogoutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Confirm Logout"),
        content: const Text("Are you sure you want to logout?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () async {
              Navigator.pop(dialogContext);
              final ownerProvider = context.read<BusinessOwnerProvider>();

              // Clear login flag & sign out from Firebase
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool("isLoggedIn", false);
              await ownerProvider.signOut();

              if (!context.mounted) return;

              // Navigate to Login Page and clear stack
              Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const AuthWrapper()),
                (route) => false,
              );
            },
            child: const Text("Logout"),
          ),
        ],
      ),
    );
  }
}

class _SubscriptionDetailsCard extends StatefulWidget {
  const _SubscriptionDetailsCard({
    required this.ownerUid,
    required this.shopId,
  });

  final String? ownerUid;
  final String? shopId;

  @override
  State<_SubscriptionDetailsCard> createState() =>
      _SubscriptionDetailsCardState();
}

class _SubscriptionDetailsCardState extends State<_SubscriptionDetailsCard> {
  @override
  Widget build(BuildContext context) {
    final uid = widget.ownerUid;
    final shopId = widget.shopId;
    if (uid == null || uid.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Subscription details are unavailable.'),
        ),
      );
    }

    final firestore = FirebaseFirestore.instance;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: firestore.collection('business_owners').doc(uid).snapshots(),
      builder: (context, ownerSnapshot) {
        final owner = ownerSnapshot.data?.data();
        final accountStatus = owner?['accountStatus']?.toString();
        final archived = owner?['archivedAt'] != null;
        final deactivated =
            archived ||
            accountStatus == 'inactive' ||
            accountStatus == 'suspended';

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: firestore.collection('subscriptions').doc(uid).snapshots(),
          builder: (context, subscriptionSnapshot) {
            final subscription = subscriptionSnapshot.data?.data();
            if (subscription == null) {
              return const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Subscription details are unavailable.'),
                ),
              );
            }

            final plan = subscription['planSnapshot'];
            final planData = plan is Map<String, dynamic>
                ? plan
                : <String, dynamic>{};
            final planName = planData['name']?.toString() ?? 'Unknown plan';
            final price = planData['priceAmount'];
            final currency = planData['currencyCode']?.toString() ?? '';
            final duration = planData['durationDays'];
            final expires = _timestampToDate(subscription['expiresAt']);
            final start = _timestampToDate(subscription['startAt']);
            final features = planData['features'];
            final limits = planData['limits'] is Map
                ? Map<String, dynamic>.from(planData['limits'] as Map)
                : <String, dynamic>{};

            final remaining = expires
                ?.difference(DateTime.now())
                .inMilliseconds;
            final remainingDays = remaining == null
                ? null
                : (remaining / Duration.millisecondsPerDay).ceil();
            final expired = expires == null || expires.isBefore(DateTime.now());
            final warning =
                !expired && remainingDays != null && remainingDays <= 5;

            return Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Colors.grey, width: 1),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Subscription Details',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (deactivated)
                      _subscriptionInfo(
                        'Account Status',
                        'Deactivated',
                        valueColor: Colors.red,
                      ),
                    _subscriptionInfo('Plan Name', planName),
                    _subscriptionInfo(
                      'Plan Price',
                      price == null ? '—' : '$currency $price',
                    ),
                    _subscriptionInfo(
                      'Subscription Start Date',
                      start == null ? '—' : _formatDate(start),
                    ),
                    _subscriptionInfo(
                      'Subscription Expiry Date',
                      expires == null ? '—' : _formatDate(expires),
                    ),
                    _subscriptionInfo(
                      'Total Subscription Duration',
                      duration == null ? '—' : '$duration days',
                    ),
                    if (expired)
                      _subscriptionInfo(
                        'Remaining Days',
                        'Expired',
                        valueColor: Colors.red,
                      )
                    else
                      _subscriptionInfo(
                        'Remaining Days',
                        remainingDays == 1
                            ? '1 Day Remaining — expiry warning'
                            : '$remainingDays Days Remaining',
                        valueColor: warning ? Colors.red : null,
                      ),
                    _subscriptionInfo(
                      'Subscription Status',
                      expired
                          ? 'Expired'
                          : deactivated
                          ? 'Deactivated'
                          : (subscription['status']?.toString() ?? 'Unknown'),
                      valueColor: expired || deactivated ? Colors.red : null,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Resource Limits',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (shopId == null)
                      const Text('Usage unavailable')
                    else
                      _usageRows(firestore, shopId, limits),
                    const SizedBox(height: 12),
                    const Text(
                      'Included Features',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (features is! List || features.isEmpty)
                      const Text('No features configured')
                    else
                      for (final feature in features)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• ${feature.toString()} — Enabled',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _usageRows(
    FirebaseFirestore firestore,
    String shopId,
    Map<String, dynamic> limits,
  ) {
    final counters = firestore
        .collection('shops')
        .doc(shopId)
        .collection('usage_counters');
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: counters.doc('employees').snapshots(),
      builder: (context, employeeSnapshot) {
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: counters.doc('products').snapshots(),
          builder: (context, productSnapshot) {
            return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: counters.doc('invoices').snapshots(),
              builder: (context, invoiceSnapshot) {
                if (employeeSnapshot.hasError ||
                    productSnapshot.hasError ||
                    invoiceSnapshot.hasError ||
                    !employeeSnapshot.hasData ||
                    !productSnapshot.hasData ||
                    !invoiceSnapshot.hasData ||
                    !employeeSnapshot.data!.exists ||
                    !productSnapshot.data!.exists ||
                    !invoiceSnapshot.data!.exists) {
                  return const Text('Usage unavailable');
                }

                final employeeData = employeeSnapshot.data!.data()!;
                final productData = productSnapshot.data!.data()!;
                final invoiceData = invoiceSnapshot.data!.data()!;
                final now = DateTime.now().toUtc();
                final invoiceUsed =
                    invoiceData['invoiceYear'] == now.year &&
                        invoiceData['invoiceMonth'] == now.month
                    ? invoiceData['monthlyInvoiceCount']
                    : 0;
                final usage = <String, int?>{
                  'employees': employeeData['employeeCount'] is int
                      ? employeeData['employeeCount'] as int
                      : null,
                  'products': productData['productCount'] is int
                      ? productData['productCount'] as int
                      : null,
                  'monthlyInvoices': invoiceUsed is int ? invoiceUsed : null,
                };

                if (usage.values.any((value) => value == null || value < 0)) {
                  return const Text('Usage unavailable');
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: limits.entries.expand((entry) {
                    final label = entry.key;
                    final limit = entry.value;
                    if (limit is Map) {
                      final value = limit['value'];
                      final unit = limit['unit'];
                      return [
                        _subscriptionInfo(
                          _displayLimitName(label),
                          '$value $unit',
                        ),
                      ];
                    }

                    final used = usage[label];
                    if (used == null) return <Widget>[];
                    final allowed = limit == null
                        ? 'Unlimited'
                        : limit is int && limit >= 0
                        ? limit.toString()
                        : 'Unavailable';
                    final remaining = limit == null
                        ? 'Unlimited'
                        : limit is int && limit >= 0
                        ? (limit - used).clamp(0, limit).toString()
                        : 'Unavailable';
                    final name = _displayLimitName(label);
                    return [
                      _subscriptionInfo(
                        '$name Used / Allowed',
                        '$used / $allowed',
                      ),
                      _subscriptionInfo('Remaining $name', remaining),
                    ];
                  }).toList(),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _subscriptionInfo(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              '$label:',
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _displayLimitName(String key) {
    final words = key
        .replaceAllMapped(RegExp(r'([A-Z])'), (match) => ' ${match.group(1)}')
        .trim();
    if (words.isEmpty) return key;
    return '${words[0].toUpperCase()}${words.substring(1)}';
  }

  DateTime? _timestampToDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/'
      '${date.year}';
}

class AdminPinResetDialog extends StatefulWidget {
  const AdminPinResetDialog({
    super.key,
    required this.ownerEmail,
    required this.onReset,
  });

  final String? ownerEmail;
  final Future<void> Function(String password, String newPin) onReset;

  @override
  State<AdminPinResetDialog> createState() => _AdminPinResetDialogState();
}

class _AdminPinResetDialogState extends State<AdminPinResetDialog> {
  final _passwordController = TextEditingController();
  final _newPinController = TextEditingController();
  final _confirmPinController = TextEditingController();

  bool _isSaving = false;
  bool _obscurePassword = true;
  bool _obscurePin = true;
  String? _dialogError;

  @override
  void dispose() {
    _passwordController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final password = _passwordController.text.trim();
    final newPin = _newPinController.text.trim();
    final confirmPin = _confirmPinController.text.trim();

    if (password.isEmpty || newPin.isEmpty || confirmPin.isEmpty) {
      setState(() => _dialogError = 'Please complete all fields.');
      return;
    }
    if (password.length == 4 && RegExp(r'^\d{4}$').hasMatch(password)) {
      setState(
        () => _dialogError =
            'You entered "$password", which is a 4-digit PIN.\n'
            'Please enter your TGSoft account login password (at least 6 characters) used to sign into the app, NOT the Admin PIN.',
      );
      return;
    }
    if (!RegExp(r'^\d{4}$').hasMatch(newPin)) {
      setState(
        () => _dialogError = 'New Admin PIN must be exactly 4 digits (0–9).',
      );
      return;
    }
    if (newPin != confirmPin) {
      setState(() => _dialogError = 'PINs do not match.');
      return;
    }

    setState(() {
      _isSaving = true;
      _dialogError = null;
    });

    try {
      await widget.onReset(password, newPin);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _dialogError = _authErrorForReauth(error.code);
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _dialogError = error.message ?? 'Unable to reset Admin PIN.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _dialogError = 'Unable to reset Admin PIN: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !_isSaving,
      child: AlertDialog(
        title: const Text('Reset Admin PIN'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.ownerEmail != null && widget.ownerEmail!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Account: ${widget.ownerEmail}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.brand700,
                    ),
                  ),
                ),
              const Text(
                'Enter your account login password (used to sign in to TGSoft) to verify ownership, then set your new 4-digit Admin PIN.',
                style: TextStyle(fontSize: 13, color: Colors.black87),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Account Login Password',
                  helperText: 'Your TGSoft app login password (NOT the PIN)',
                  helperMaxLines: 2,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_off
                          : Icons.visibility,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _newPinController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 4,
                obscureText: _obscurePin,
                decoration: InputDecoration(
                  labelText: 'New 4-Digit Admin PIN',
                  hintText: 'e.g. 0000',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePin ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () => setState(() => _obscurePin = !_obscurePin),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _confirmPinController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 4,
                obscureText: _obscurePin,
                decoration: const InputDecoration(
                  labelText: 'Confirm New Admin PIN',
                  hintText: 'e.g. 0000',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_dialogError != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Text(
                    _dialogError!,
                    style: const TextStyle(
                      color: Colors.red,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSaving
                ? null
                : () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: _isSaving ? null : _submit,
            child: _isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: GlobalLoadingAnimation(strokeWidth: 2),
                  )
                : const Text('Reset PIN'),
          ),
        ],
      ),
    );
  }

  static String _authErrorForReauth(String code) {
    switch (code) {
      case 'wrong-password':
      case 'invalid-credential':
        return 'The password you entered is incorrect.\n'
            'Please enter your TGSoft login password (used to log into the app), NOT the 4-digit Admin PIN.';
      case 'user-mismatch':
        return 'The credentials do not match the signed-in account.';
      case 'user-not-found':
        return 'No account found. Please sign in again.';
      case 'invalid-email':
        return 'The account email is invalid. Please sign in again.';
      case 'requires-recent-login':
        return 'Your session has expired. Please sign out and sign in again, '
            'then retry.';
      case 'too-many-requests':
        return 'Too many failed attempts. Please wait a moment and try again.';
      case 'network-request-failed':
        return 'Network error. Please check your connection and try again.';
      case 'operation-not-allowed':
        return 'Password sign-in is not enabled for this account.';
      default:
        return 'Authentication failed ($code). Please try again.';
    }
  }
}
