import 'package:flutter/material.dart';
import 'package:tgsoft/models/business_owner.dart';
import 'package:tgsoft/providers/business_owner_provider.dart';
import 'package:tgsoft/screens/profile_page.dart';
import 'package:tgsoft/screens/employees_page.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';

import 'tgsoft_dashboard.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<BusinessOwnerProvider>().loadProfileForCurrentUser();
    });
  }

  Widget _buildEmptyState(String message) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text("Admin Dashboard"),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, color: Colors.black54),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<BusinessOwnerProvider>(
      builder: (context, ownerProvider, _) {
        final BusinessOwner? owner = ownerProvider.currentOwner;
        final pages = <Widget>[];
        final items = <BottomNavigationBarItem>[];

        if (owner == null) {
          final message = ownerProvider.isLoading
              ? "Loading assigned business..."
              : ownerProvider.errorMessage ??
                    "No business owner is assigned to this admin.";
          pages.add(_buildEmptyState(message));
          items.add(
            const BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_outlined),
              label: "Dashboard",
            ),
          );
        } else {
          pages.add(
            TgSoftDashboardPage(
              key: ValueKey(owner.shopId),
              shopId: owner.shopId,
              businessName: owner.businessName,
            ),
          );
          items.add(
            BottomNavigationBarItem(
              icon: const Icon(Icons.dashboard),
              label: owner.businessName,
            ),
          );
        }

        // Keep the existing Profile tab and functionality
        pages.add(const ProfilePage());
        items.add(
          const BottomNavigationBarItem(
            icon: Icon(Icons.person),
            label: "Profile",
          ),
        );
        pages.add(const EmployeesPage());
        items.add(
          const BottomNavigationBarItem(
            icon: Icon(Icons.groups_outlined),
            label: "Employees",
          ),
        );

        // Clamp index if list changes dynamically
        if (_currentIndex >= pages.length) {
          _currentIndex = 0;
        }

        return Scaffold(
          backgroundColor: Colors.white,
          body: pages[_currentIndex],
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppColors.brand700,
                  AppColors.brand600,
                  AppColors.brand500,
                  AppColors.brand400,
                ],
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
              ),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(20),
                topRight: Radius.circular(20),
              ),
            ),
            child: items.length <= 4
                ? BottomNavigationBar(
                    type: BottomNavigationBarType.fixed,
                    backgroundColor: Colors.transparent,
                    selectedItemColor: Colors.white,
                    unselectedItemColor: Colors.grey[400],
                    selectedFontSize: 12,
                    unselectedFontSize: 11,
                    currentIndex: _currentIndex,
                    onTap: (index) {
                      setState(() => _currentIndex = index);
                    },
                    items: items,
                  )
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(items.length, (index) {
                        final isSelected = _currentIndex == index;
                        final item = items[index];
                        return InkWell(
                          onTap: () {
                            setState(() => _currentIndex = index);
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? Colors.white.withOpacity(0.2)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconTheme(
                                  data: IconThemeData(
                                    color: isSelected
                                        ? Colors.white
                                        : Colors.grey[400],
                                    size: 24,
                                  ),
                                  child: item.icon,
                                ),
                                const SizedBox(height: 4),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 90,
                                  ),
                                  child: Text(
                                    item.label ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isSelected
                                          ? Colors.white
                                          : Colors.grey[400],
                                      fontSize: 11,
                                      fontWeight: isSelected
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
          ),
        );
      },
    );
  }
}
