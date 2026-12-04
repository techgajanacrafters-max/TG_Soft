import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/providers/admin_provider.dart';
import 'package:tgsoft/providers/bank_provider.dart';
import 'package:tgsoft/providers/business_owner_provider.dart';
import 'package:tgsoft/providers/employee_provider.dart';
import 'package:tgsoft/providers/inventory_provider.dart';
import 'package:tgsoft/providers/template_provider.dart';
import 'package:tgsoft/screens/admin_screen.dart';
import 'package:tgsoft/screens/auth/home_with_login_overlay.dart';
import 'package:tgsoft/screens/cart_page.dart';
import 'package:tgsoft/screens/inventory_screen.dart';
import 'package:tgsoft/screens/main_login_screen.dart';
import 'package:tgsoft/screens/main_menu_screen.dart';
import 'package:provider/provider.dart';

import 'package:tgsoft/providers/app_provider.dart';
import 'package:tgsoft/themeData/colors.dart';

import 'package:tgsoft/screens/home_screen.dart';
import 'package:tgsoft/screens/login_screen.dart';
import 'package:tgsoft/screens/inventory_login_screen.dart';

import 'firebase_options.dart';
import 'models/admin.dart';
import 'models/bank.dart';
import 'models/dealer.dart';
import 'models/invoice_item.dart';
import 'models/message_template.dart';
import 'models/payment_mode.dart';
import 'models/payment_record.dart';
import 'models/payment_terms.dart';
import 'models/payment_type.dart';
import 'models/product.dart';
import 'models/purchase_invoice.dart';
import 'models/purchase_item.dart';
import 'models/sales_invoice.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  await Hive.initFlutter();

  // ---------------- REGISTER ADAPTERS ----------------
  Hive.registerAdapter(PaymentTypeAdapter());
  Hive.registerAdapter(PaymentTermsAdapter());
  Hive.registerAdapter(DealerAdapter());
  Hive.registerAdapter(ProductAdapter());
  Hive.registerAdapter(PaymentModeAdapter());
  Hive.registerAdapter(PaymentRecordAdapter());
  Hive.registerAdapter(PurchaseItemAdapter());
  Hive.registerAdapter(PurchaseInvoiceAdapter());
  Hive.registerAdapter(InvoiceItemAdapter());
  Hive.registerAdapter(SalesInvoiceAdapter());
  Hive.registerAdapter(BankAdapter());
  Hive.registerAdapter(AdminAdapter());
  Hive.registerAdapter(BillTypeAdapter());
  Hive.registerAdapter(MessageTemplateAdapter());

  // ---------------- OPEN BOXES ----------------
  await Hive.openBox<Dealer>('dealersBox');
  await Hive.openBox<Product>('productsBox');
  await Hive.openBox<PurchaseInvoice>('purchaseBox');
  await Hive.openBox<SalesInvoice>('salesBox');
  await Hive.openBox<Bank>('banks');
  await Hive.openBox<Admin>('admins');
  await Hive.openBox<MessageTemplate>('templatesBox');

  // ---------------- RUN APP ----------------
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppProvider()),
        ChangeNotifierProvider(create: (_) => BusinessOwnerProvider()),
        ChangeNotifierProxyProvider<BusinessOwnerProvider, InventoryProvider>(
          create: (_) => InventoryProvider(),
          update: (_, ownerProvider, inventoryProvider) {
            final provider = inventoryProvider ?? InventoryProvider();
            provider.setShopId(ownerProvider.shopId);
            return provider;
          },
        ),
        ChangeNotifierProxyProvider<BusinessOwnerProvider, EmployeeProvider>(
          create: (_) => EmployeeProvider(),
          update: (_, ownerProvider, employeeProvider) {
            final provider = employeeProvider ?? EmployeeProvider();
            provider.setScope(
              ownerProvider.shopId,
              FirebaseAuth.instance.currentUser?.uid,
            );
            return provider;
          },
        ),
        ChangeNotifierProvider(create: (_) => BankProvider()),
        ChangeNotifierProvider(create: (_) => AdminProvider()),
        ChangeNotifierProvider(create: (_) => TemplateProvider()),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    Future.microtask(() {
      if (context.mounted) {
        Provider.of<InventoryProvider>(
          context,
          listen: false,
        ).fetchPurchasesFromFirebase();
      }
    });

    return MaterialApp(
      title: 'TGSoft',
      debugShowCheckedModeBanner: false,

      theme: AppTheme.light,
      builder: (context, child) => Consumer<BusinessOwnerProvider>(
        builder: (context, ownerProvider, _) {
          final user = FirebaseAuth.instance.currentUser;
          if (user != null &&
              ownerProvider.currentOwner != null &&
              !ownerProvider.isAccessVerified) {
            return Stack(
              fit: StackFit.expand,
              children: [
                child ?? const SizedBox.shrink(),
                Positioned.fill(
                  child: _OwnerAccessVerificationScreen(
                    message:
                        ownerProvider.accessVerificationError ??
                        'Verifying your account access…',
                    onRetry: ownerProvider.retryAccessCheck,
                  ),
                ),
              ],
            );
          }
          if (user == null && ownerProvider.deactivationMessage != null) {
            return HomeWithLoginOverlay(
              message: ownerProvider.deactivationMessage,
            );
          }
          if (user == null && ownerProvider.accessVerificationError != null) {
            return HomeWithLoginOverlay(
              message: ownerProvider.accessVerificationError,
            );
          }
          return child ?? const SizedBox.shrink();
        },
      ),

      // ✅ ROUTES
      initialRoute: '/',

      routes: {
        '/': (context) => const AuthWrapper(),
        '/login': (context) => const LoginScreen(),
        '/invlogin': (context) => const InventoryLoginScreen(),
        '/inventory': (context) => const InventoryScreen(),
        '/admin': (context) => const AdminScreen(),
        '/dashboard': (context) => const MainScreen(
          invoiceType: BillType.b2c,
          title: '',
          cartTitle: 'Checkout',
        ),
        '/mainlogin': (context) => const MainLoginScreen(),
      },
    );
  }
}

class AuthWrapper extends StatelessWidget {
  const AuthWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: GlobalLoadingAnimation()));
        }
        if (snapshot.hasData) return const _AuthenticatedOwnerGate();
        final ownerProvider = Provider.of<BusinessOwnerProvider>(
          context,
          listen: false,
        );
        return HomeWithLoginOverlay(
          message:
              ownerProvider.deactivationMessage ??
              ownerProvider.accessVerificationError ??
              ownerProvider.errorMessage,
        );
      },
    );
  }
}

class _AuthenticatedOwnerGate extends StatefulWidget {
  const _AuthenticatedOwnerGate();

  @override
  State<_AuthenticatedOwnerGate> createState() =>
      _AuthenticatedOwnerGateState();
}

class _AuthenticatedOwnerGateState extends State<_AuthenticatedOwnerGate> {
  late final Future<void> _profileLoad;

  @override
  void initState() {
    super.initState();
    _profileLoad = context
        .read<BusinessOwnerProvider>()
        .loadProfileForCurrentUser();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _profileLoad,
      builder: (context, profileSnapshot) {
        return Consumer<BusinessOwnerProvider>(
          builder: (context, provider, _) {
            if (profileSnapshot.connectionState == ConnectionState.waiting ||
                provider.currentOwner == null) {
              if (provider.deactivationMessage != null) {
                return HomeWithLoginOverlay(
                  message: provider.deactivationMessage,
                );
              }
              if (provider.errorMessage != null) {
                return _OwnerAccessVerificationScreen(
                  message: provider.errorMessage!,
                  onRetry: provider.retryAccessCheck,
                );
              }
              return const Scaffold(
                body: Center(child: GlobalLoadingAnimation()),
              );
            }
            if (!provider.isAccessVerified) {
              return _OwnerAccessVerificationScreen(
                message:
                    provider.accessVerificationError ??
                    'Verifying your account access…',
                onRetry: provider.retryAccessCheck,
              );
            }
            return const MainMenuScreen();
          },
        );
      },
    );
  }
}

class _OwnerAccessVerificationScreen extends StatelessWidget {
  const _OwnerAccessVerificationScreen({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const GlobalLoadingAnimation(),
                const SizedBox(height: 18),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: () => onRetry(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MainScreen extends StatefulWidget {
  final BillType invoiceType;
  final String title;
  final String cartTitle;

  const MainScreen({
    super.key,
    required this.invoiceType,
    required this.title,
    required this.cartTitle,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final GlobalKey<CartPageState> _cartPageKey = GlobalKey<CartPageState>();

  @override
  void initState() {
    super.initState();

    Future.microtask(() {
      if (mounted) {
        Provider.of<AppProvider>(
          context,
          listen: false,
        ).updateBillType(widget.invoiceType);
      }
    });
  }

  int _selectedIndex = 0;

  late final List<Widget> _pages = [
    HomeScreen(
      invoiceType: widget.invoiceType,
      title: widget.title,
      cartTitle: widget.cartTitle,
    ),
    CartPage(
      key: _cartPageKey,
      invoicetype: widget.invoiceType,
      cartTitle: widget.cartTitle,
      onNavigateHome: () => setState(() => _selectedIndex = 0),
    ),
  ];

  void _onItemTapped(int index) {
    if (index == 2) {
      Navigator.pushNamed(context, '/invlogin');
      return;
    }

    if (index == 3) {
      Navigator.pushNamed(context, '/login');
      return;
    }

    if (index == 0 && _selectedIndex == 1) {
      _cartPageKey.currentState?.prepareToLeaveCart();
    }
    if (index == 1 && _selectedIndex != 1) {
      final shouldOpenCart =
          _cartPageKey.currentState?.prepareToOpenCart() ?? true;
      if (!shouldOpenCart) {
        setState(() => _selectedIndex = 0);
        return;
      }
    }

    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: _selectedIndex != 1,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _selectedIndex == 1) {
          _cartPageKey.currentState?.handleBackNavigation();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: IndexedStack(index: _selectedIndex, children: _pages),

        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppColors.brand700,
                AppColors.brand600,
                AppColors.brand500,
              ],
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
            ),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
            ),
          ),
          child: BottomNavigationBar(
            type: BottomNavigationBarType.fixed,
            currentIndex: _selectedIndex,
            backgroundColor: Colors.transparent,
            selectedItemColor: Colors.white,
            unselectedItemColor: Colors.white,
            onTap: _onItemTapped,
            items: [
              BottomNavigationBarItem(
                icon: const Icon(Icons.home),
                label: 'Home',
              ),
              BottomNavigationBarItem(
                icon: Consumer<InventoryProvider>(
                  builder: (context, provider, _) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.shopping_cart),
                      if (provider.cart.isNotEmpty)
                        Positioned(
                          right: -9,
                          top: -7,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(
                              color: AppColors.brand700,
                              shape: BoxShape.circle,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 16,
                              minHeight: 16,
                            ),
                            child: Text(
                              provider.cart.length.toString(),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                label: 'Cart',
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.inventory_rounded),
                label: 'Inventory',
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.person_pin),
                label: 'Admin',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
