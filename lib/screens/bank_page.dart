import 'package:flutter/material.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';

import '../providers/bank_provider.dart';
import 'add_edit_bank_screen.dart';

class BankPage extends StatelessWidget {
  const BankPage({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<BankProvider>(context);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        flexibleSpace: AppbarWidget(),
        centerTitle: true,
        title: const Text("Bank Accounts"),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: AppColors.brand500,
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AddEditBankPage()),
          );
        },
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: provider.banks.isEmpty
          ? const Center(child: Text("No Banks Added"))
          : ListView.builder(
              itemCount: provider.banks.length,
              itemBuilder: (context, index) {
                final bank = provider.banks[index];

                return Card(
                  margin: const EdgeInsets.all(12),
                  elevation: 4,
                  shape: BeveledRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: Colors.grey, width: 1),
                  ),
                  child: ListTile(
                    title: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment.start, // Align text to the left
                      children: [
                        Text(
                          bank.bankName,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                          ),
                        ),
                        const Divider(
                          thickness: 1, // Line thickness
                          color: Colors.grey, // Line color
                          height: 15, // Space the divider takes up
                        ),
                      ],
                    ),
                    subtitle: Text(
                      "A/C: ${bank.accountNumber}\nIFSC: ${bank.ifscCode}",
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.edit, color: AppColors.brand500),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AddEditBankPage(bank: bank),
                          ),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
    );
  }
}
