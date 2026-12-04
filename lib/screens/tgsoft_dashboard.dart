import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/employee.dart';
import '../providers/employee_provider.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

const _dashboardPurple = Color(0xFF5726C7);
const _dashboardPurpleDark = Color(0xFF461BAE);
const _dashboardBlue = Color(0xFF2788E8);
const _dashboardBackground = Color(0xFFF9F8FD);
const _dashboardBorder = Color(0xFFE7E2F3);

class TgSoftDashboardPage extends StatefulWidget {
  final String? shopId;
  final String? businessName;

  const TgSoftDashboardPage({super.key, this.shopId, this.businessName});

  @override
  State<TgSoftDashboardPage> createState() => _TgSoftDashboardPageState();
}

class _TgSoftDashboardPageState extends State<TgSoftDashboardPage> {
  static const _allEmployees = '__all_employees__';

  String _selectedEmployeeId = _allEmployees;
  DateTimeRange? _selectedDateRange;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _billsSubscription;
  List<_DashboardBill>? _bills;
  Object? _billsError;
  bool _isLoadingBills = true;
  bool _isRefreshing = false;
  bool _isDatePickerOpen = false;
  int _shopGeneration = 0;

  @override
  void initState() {
    super.initState();
    _listenToBills(widget.shopId);
  }

  @override
  void didUpdateWidget(TgSoftDashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shopId != widget.shopId) {
      _selectedEmployeeId = _allEmployees;
      _selectedDateRange = null;
      _isRefreshing = false;
      _listenToBills(widget.shopId);
    }
  }

  Query<Map<String, dynamic>>? _billsQuery(String? shopId) {
    if (shopId == null || shopId.trim().isEmpty) return null;
    return FirebaseFirestore.instance
        .collection('invoices')
        .where('shopId', isEqualTo: shopId);
  }

  void _listenToBills(String? shopId) {
    final generation = ++_shopGeneration;
    final previousSubscription = _billsSubscription;
    _billsSubscription = null;
    if (previousSubscription != null) {
      unawaited(previousSubscription.cancel());
    }

    final query = _billsQuery(shopId);
    _bills = null;
    _billsError = null;
    _isLoadingBills = query != null;
    if (query == null) return;

    _billsSubscription = query.snapshots().listen(
      (snapshot) {
        if (!mounted || generation != _shopGeneration) return;
        setState(() {
          _bills = _parseBills(snapshot);
          _billsError = null;
          _isLoadingBills = false;
        });
      },
      onError: (Object error) {
        if (!mounted || generation != _shopGeneration) return;
        setState(() {
          _billsError = error;
          _isLoadingBills = false;
        });
      },
    );
  }

  List<_DashboardBill> _parseBills(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    return snapshot.docs
        .map((doc) => _DashboardBill.fromMap(doc.id, doc.data()))
        .where((bill) => bill.shopId == widget.shopId)
        .toList()
      ..sort(_compareBillsDescending);
  }

  Future<void> _refreshBills() async {
    if (_isRefreshing) return;
    final query = _billsQuery(widget.shopId);
    if (query == null) return;

    final generation = _shopGeneration;
    setState(() => _isRefreshing = true);
    try {
      final snapshot = await query.get(const GetOptions(source: Source.server));
      if (!mounted || generation != _shopGeneration) return;
      setState(() {
        _bills = _parseBills(snapshot);
        _billsError = null;
        _isLoadingBills = false;
      });
    } catch (error) {
      if (!mounted || generation != _shopGeneration) return;
      setState(() => _billsError = error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to refresh dashboard: $error')),
      );
    } finally {
      if (mounted && generation == _shopGeneration) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  Future<void> _selectDateRange() async {
    if (_isDatePickerOpen) return;
    _isDatePickerOpen = true;
    final shopGeneration = _shopGeneration;
    final today = DateUtils.dateOnly(DateTime.now());
    final defaultRange = DateTimeRange(
      start: today.subtract(const Duration(days: 6)),
      end: today,
    );
    try {
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: today,
        initialDateRange: _selectedDateRange ?? defaultRange,
        helpText: 'Select Date Range',
      );
      if (range == null || !mounted || shopGeneration != _shopGeneration) {
        return;
      }
      setState(() {
        _selectedDateRange = DateTimeRange(
          start: DateUtils.dateOnly(range.start),
          end: DateUtils.dateOnly(range.end),
        );
      });
    } finally {
      _isDatePickerOpen = false;
    }
  }

  @override
  void dispose() {
    final subscription = _billsSubscription;
    if (subscription != null) unawaited(subscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _dashboardBackground,
      appBar: AppBar(
        title: const Text(
          'TGSoft',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [_dashboardPurpleDark, _dashboardPurple],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isRefreshing ? null : _refreshBills,
            icon: _isRefreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: GlobalLoadingAnimation(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: widget.shopId == null || widget.shopId!.trim().isEmpty
          ? const _DashboardMessage(
              message: 'No active shop is assigned to this account.',
            )
          : _isLoadingBills && _bills == null
          ? const Center(child: GlobalLoadingAnimation(color: _dashboardPurple))
          : _billsError != null && _bills == null
          ? _DashboardMessage(
              message: 'Unable to load bills: $_billsError',
              onRetry: _refreshBills,
            )
          : Consumer<EmployeeProvider>(
              builder: (context, employeeProvider, _) {
                final bills = _bills ?? const <_DashboardBill>[];
                final employees = employeeProvider.employees
                    .where((employee) => employee.shopId == widget.shopId)
                    .toList();
                final selectedEmployee = employees
                    .where((employee) => employee.id == _selectedEmployeeId)
                    .firstOrNull;
                final employeeBills = bills
                    .where((bill) => _matchesEmployee(bill, selectedEmployee))
                    .toList();
                final visibleBills = employeeBills
                    .where(_matchesDateRange)
                    .toList();
                final today = DateUtils.dateOnly(DateTime.now());
                final todayBills = employeeBills
                    .where((bill) => _isSameDate(bill.date, today))
                    .toList();
                final monthBills = employeeBills.where((bill) {
                  final date = bill.date;
                  return date != null &&
                      date.year == today.year &&
                      date.month == today.month;
                }).toList();
                final selectedPeriodBills = _selectedDateRange == null
                    ? todayBills
                    : visibleBills;
                final summaryLabel = _summaryLabel();

                return ListView(
                  padding: const EdgeInsets.fromLTRB(13, 12, 13, 20),
                  children: [
                    _buildEmployeeFilter(employees),
                    if (employeeProvider.errorMessage != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        employeeProvider.errorMessage!,
                        style: const TextStyle(color: Colors.red, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 10),
                    _buildDateFilter(),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _buildSummaryCard(
                            title: summaryLabel,
                            total: _totalFor(selectedPeriodBills),
                            billCount: selectedPeriodBills.length,
                            icon: Icons.insights,
                            iconColor: const Color(0xFF20A447),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: _buildSummaryCard(
                            title: 'This Month Sales',
                            total: _totalFor(monthBills),
                            billCount: monthBills.length,
                            icon: Icons.calendar_month,
                            iconColor: _dashboardPurple,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _IncomeOverviewCard(
                      bills: employeeBills,
                      dateRange: _selectedDateRange,
                    ),
                    const SizedBox(height: 12),
                    _buildBillsHeader(visibleBills.length),
                    const SizedBox(height: 7),
                    if (visibleBills.isEmpty)
                      _EmptyBillsCard(
                        message: _selectedDateRange == null
                            ? 'No bills have been generated yet.'
                            : 'No bills found for this date range.',
                      )
                    else
                      ...visibleBills.map(
                        (bill) => Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: _BillSummaryCard(
                            bill: bill,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => _BillDetailsPage(
                                    bill: bill,
                                    chartBills: employeeBills,
                                    dateRange: _selectedDateRange,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }

  Widget _buildEmployeeFilter(List<Employee> employees) {
    final hasSelectedEmployee = employees.any(
      (employee) => employee.id == _selectedEmployeeId,
    );
    final selectedValue = hasSelectedEmployee
        ? _selectedEmployeeId
        : _allEmployees;

    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: _filterDecoration(),
      child: Row(
        children: [
          const Icon(Icons.person, color: _dashboardPurple, size: 23),
          const SizedBox(width: 13),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: selectedValue,
                isExpanded: true,
                icon: const Icon(
                  Icons.keyboard_arrow_down,
                  color: _dashboardPurpleDark,
                ),
                style: const TextStyle(
                  color: Color(0xFF161329),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
                items: [
                  const DropdownMenuItem<String>(
                    value: _allEmployees,
                    child: Text('All Employees'),
                  ),
                  ...employees.map(
                    (employee) => DropdownMenuItem<String>(
                      value: employee.id,
                      child: Text(
                        employee.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _selectedEmployeeId = value;
                  });
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDateFilter() {
    final range = _selectedDateRange;
    final label = range == null
        ? 'Select Date Range'
        : range.start == range.end
        ? DateFormat('d MMM yyyy').format(range.start)
        : '${DateFormat('d MMM yyyy').format(range.start)} - '
              '${DateFormat('d MMM yyyy').format(range.end)}';

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: _selectDateRange,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: _filterDecoration(),
          child: Row(
            children: [
              const Icon(
                Icons.calendar_month_outlined,
                color: _dashboardPurple,
                size: 21,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF161329),
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const Icon(
                Icons.calendar_month,
                color: _dashboardPurple,
                size: 21,
              ),
            ],
          ),
        ),
      ),
    );
  }

  BoxDecoration _filterDecoration() => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(13),
    border: Border.all(color: _dashboardBorder),
    boxShadow: const [
      BoxShadow(color: Color(0x0C32146B), blurRadius: 7, offset: Offset(0, 2)),
    ],
  );

  Widget _buildSummaryCard({
    required String title,
    required double total,
    required int billCount,
    required IconData icon,
    required Color iconColor,
  }) {
    return Container(
      height: 94,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _dashboardBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0C32146B),
            blurRadius: 7,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 43,
            height: 48,
            decoration: BoxDecoration(
              color: iconColor,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: Colors.white, size: 25),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _formatRupees(total),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF17132B),
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '($billCount ${billCount == 1 ? 'Bill' : 'Bills'})',
                  maxLines: 1,
                  style: const TextStyle(
                    color: Color(0xFF37334A),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBillsHeader(int count) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 7),
      decoration: BoxDecoration(
        color: const Color(0xFFF1EDFB),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: _dashboardBorder),
      ),
      child: Row(
        children: [
          const Icon(Icons.receipt_long, color: _dashboardBlue, size: 21),
          const SizedBox(width: 8),
          const Text(
            'Sales Bills',
            style: TextStyle(
              color: Color(0xFF17132B),
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          Text(
            '$count',
            style: const TextStyle(
              color: Color(0xFF5F596F),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  bool _matchesDateRange(_DashboardBill bill) {
    final range = _selectedDateRange;
    final date = bill.date;
    if (range == null) return true;
    if (date == null) return false;
    final start = DateUtils.dateOnly(range.start);
    final endExclusive = DateUtils.dateOnly(
      range.end,
    ).add(const Duration(days: 1));
    return !date.isBefore(start) && date.isBefore(endExclusive);
  }

  bool _matchesEmployee(_DashboardBill bill, Employee? employee) {
    if (employee == null) return true;
    if (bill.employeeId.isNotEmpty) {
      return bill.employeeId == employee.id;
    }
    return bill.employeeName.trim().toLowerCase() ==
        employee.name.trim().toLowerCase();
  }

  String _summaryLabel() {
    final range = _selectedDateRange;
    if (range == null) return 'Today Sales';
    if (DateUtils.dateOnly(range.start) == DateUtils.dateOnly(range.end)) {
      return 'Selected Date Sales';
    }
    return 'Selected Range Sales';
  }
}

class _DashboardBill {
  final String id;
  final String shopId;
  final String receiptNumber;
  final String employeeId;
  final String employeeName;
  final String customerName;
  final String customerPhone;
  final DateTime? date;
  final double total;
  final List<_DashboardBillItem> items;

  const _DashboardBill({
    required this.id,
    required this.shopId,
    required this.receiptNumber,
    required this.employeeId,
    required this.employeeName,
    required this.customerName,
    required this.customerPhone,
    required this.date,
    required this.total,
    required this.items,
  });

  factory _DashboardBill.fromMap(String id, Map<String, dynamic> data) {
    final rawItems = data['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map>()
              .map(
                (raw) =>
                    _DashboardBillItem.fromMap(Map<String, dynamic>.from(raw)),
              )
              .toList()
        : <_DashboardBillItem>[];

    return _DashboardBill(
      id: id,
      shopId: data['shopId'] as String? ?? '',
      receiptNumber: (data['receiptNumber'] ?? data['invoiceNumber'] ?? id)
          .toString(),
      employeeId: data['employeeId'] as String? ?? '',
      employeeName: data['employeeName'] as String? ?? '',
      customerName: data['customerName'] as String? ?? '',
      customerPhone: data['customerPhone'] as String? ?? '',
      date: _parseDate(data['date']) ?? _parseDate(data['createdAt']),
      total: _asDouble(
        data['finalTotal'] ?? data['grandTotal'] ?? data['totalAmount'],
      ),
      items: items,
    );
  }
}

class _DashboardBillItem {
  final String productName;
  final int quantity;
  final double price;
  final double total;

  const _DashboardBillItem({
    required this.productName,
    required this.quantity,
    required this.price,
    required this.total,
  });

  factory _DashboardBillItem.fromMap(Map<String, dynamic> data) {
    final quantity = _asDouble(data['quantity']).round();
    final price = _asDouble(data['sellingPrice'] ?? data['price']);
    final discount = _asDouble(data['discount']);
    return _DashboardBillItem(
      productName: data['productName'] as String? ?? '',
      quantity: quantity,
      price: price,
      total: _asDouble(
        data['lineTotal'],
        fallback: price * quantity - discount,
      ),
    );
  }
}

class _IncomeOverviewCard extends StatelessWidget {
  final List<_DashboardBill> bills;
  final DateTimeRange? dateRange;
  final bool compact;

  const _IncomeOverviewCard({
    required this.bills,
    required this.dateRange,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final defaultRange = DateTimeRange(
      start: today.subtract(const Duration(days: 4)),
      end: today,
    );
    final range = dateRange ?? defaultRange;
    final dates = _chartDates(range);
    final dailySales = dates
        .map((day) => _salesOnDay(bills, day))
        .toList(growable: false);
    final monthToDate = dates
        .map((day) => _salesMonthToDate(bills, day))
        .toList(growable: false);
    final hasSales =
        dailySales.any((amount) => amount > 0) ||
        monthToDate.any((amount) => amount > 0);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _dashboardBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0C32146B),
            blurRadius: 7,
            offset: Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            color: _dashboardPurple,
            child: Row(
              children: [
                const Icon(Icons.bar_chart, color: Colors.white, size: 22),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Income Overview',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const _ChartLegend(color: _dashboardBlue, label: 'Daily'),
                const SizedBox(width: 9),
                const _ChartLegend(
                  color: Color(0xFFE4DBFF),
                  label: 'This Month',
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(8, 8, 8, compact ? 7 : 9),
            child: hasSales
                ? SizedBox(
                    height: compact ? 153 : 164,
                    child: _buildChart(dates, dailySales, monthToDate),
                  )
                : SizedBox(
                    height: compact ? 102 : 112,
                    child: const Center(
                      child: Text(
                        'No sales data for this period.',
                        style: TextStyle(
                          color: Color(0xFF777184),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildChart(
    List<DateTime> dates,
    List<double> dailySales,
    List<double> monthToDate,
  ) {
    final values = [...dailySales, ...monthToDate];
    final maxValue = values.reduce(math.max);
    final maxY = maxValue <= 0 ? 1.0 : maxValue * 1.15;
    final yInterval = maxY / 3;
    final maxX = dates.length <= 1 ? 1.0 : (dates.length - 1).toDouble();
    final xInterval = math.max(1.0, dates.length / 4).toDouble();

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: 0,
        maxY: maxY,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: true,
          horizontalInterval: yInterval,
          verticalInterval: xInterval,
          getDrawingHorizontalLine: (_) =>
              const FlLine(color: Color(0xFFEDEAF3), strokeWidth: 1),
          getDrawingVerticalLine: (_) =>
              const FlLine(color: Color(0xFFEDEAF3), strokeWidth: 1),
        ),
        borderData: FlBorderData(
          show: true,
          border: const Border(
            left: BorderSide(color: Color(0xFFD8D3E4)),
            bottom: BorderSide(color: Color(0xFFD8D3E4)),
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 39,
              interval: yInterval,
              getTitlesWidget: (value, _) => Text(
                _formatAxisAmount(value),
                style: const TextStyle(color: Color(0xFF343047), fontSize: 9),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 25,
              interval: xInterval,
              getTitlesWidget: (value, _) {
                final index = value.round();
                if (index < 0 ||
                    index >= dates.length ||
                    (value - index).abs() > 0.25) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    DateFormat('MMM d').format(dates[index]),
                    style: const TextStyle(
                      color: Color(0xFF343047),
                      fontSize: 9,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          _lineSeries(dailySales, _dashboardBlue),
          _lineSeries(monthToDate, _dashboardPurple),
        ],
      ),
    );
  }
}

LineChartBarData _lineSeries(List<double> values, Color color) {
  return LineChartBarData(
    spots: [
      for (var index = 0; index < values.length; index++)
        FlSpot(index.toDouble(), values[index]),
    ],
    isCurved: true,
    color: color,
    barWidth: 2.5,
    dotData: const FlDotData(show: true),
    belowBarData: BarAreaData(show: true, color: color.withValues(alpha: 0.08)),
  );
}

class _ChartLegend extends StatelessWidget {
  final Color color;
  final String label;

  const _ChartLegend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 9)),
      ],
    );
  }
}

class _BillSummaryCard extends StatelessWidget {
  final _DashboardBill bill;
  final VoidCallback onTap;

  const _BillSummaryCard({required this.bill, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final employeeInitial = bill.employeeName.trim().isEmpty
        ? '•'
        : bill.employeeName.trim().characters.first.toUpperCase();
    final productNames = bill.items
        .map((item) => item.productName)
        .where((name) => name.trim().isNotEmpty)
        .join(', ');

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _dashboardBorder),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A32146B),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: _dashboardBlue,
                child: Text(
                  employeeInitial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bill.employeeName.isEmpty
                          ? 'Employee unavailable'
                          : bill.employeeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF17132B),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _formatRupees(bill.total),
                      style: const TextStyle(
                        color: Color(0xFF17132B),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (productNames.isNotEmpty)
                      Text(
                        productNames,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF342A63),
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (bill.date != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0EAFE),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        DateFormat('d MMM, h:mm a').format(bill.date!),
                        style: const TextStyle(
                          color: _dashboardPurpleDark,
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const Icon(
                    Icons.chevron_right,
                    color: Color(0xFF222033),
                    size: 23,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BillDetailsPage extends StatelessWidget {
  final _DashboardBill bill;
  final List<_DashboardBill> chartBills;
  final DateTimeRange? dateRange;

  const _BillDetailsPage({
    required this.bill,
    required this.chartBills,
    required this.dateRange,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _dashboardBackground,
      appBar: AppBar(
        title: const Text(
          'Bill Details',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [_dashboardPurpleDark, _dashboardPurple],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 13, 12, 20),
        children: [
          _BillInformationCard(bill: bill),
          const SizedBox(height: 12),
          _IncomeOverviewCard(
            bills: chartBills,
            dateRange: dateRange,
            compact: true,
          ),
          const SizedBox(height: 12),
          _ProductsTableCard(bill: bill),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF0EAFE),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                const Text(
                  'Total Amount',
                  style: TextStyle(
                    color: Color(0xFF211A45),
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 12),
                const Text(
                  ':',
                  style: TextStyle(
                    color: Color(0xFF211A45),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  _formatRupees(bill.total),
                  style: const TextStyle(
                    color: _dashboardPurple,
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BillInformationCard extends StatelessWidget {
  final _DashboardBill bill;

  const _BillInformationCard({required this.bill});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
      decoration: _detailCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Bill Information',
            style: TextStyle(
              color: Color(0xFF17132B),
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          _detailRow('Bill Number', bill.receiptNumber),
          _detailRow(
            'Date & Time',
            bill.date == null
                ? '—'
                : DateFormat('d MMM yyyy, h:mm a').format(bill.date!),
          ),
          _detailRow(
            'Employee',
            bill.employeeName.isEmpty ? '—' : bill.employeeName,
          ),
          _detailRow(
            'Customer',
            bill.customerName.isEmpty ? '—' : bill.customerName,
          ),
          _detailRow(
            'Phone',
            bill.customerPhone.isEmpty
                ? '—'
                : _displayPhone(bill.customerPhone),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 105,
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF211A45), fontSize: 14),
            ),
          ),
          const Text(
            ':',
            style: TextStyle(color: Color(0xFF211A45), fontSize: 14),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: Color(0xFF211A45),
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductsTableCard extends StatelessWidget {
  final _DashboardBill bill;

  const _ProductsTableCard({required this.bill});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _detailCardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            color: const Color(0xFFF4F0FC),
            child: const Row(
              children: [
                Icon(Icons.shopping_cart, color: _dashboardPurple, size: 20),
                SizedBox(width: 8),
                Text(
                  'Products',
                  style: TextStyle(
                    color: Color(0xFF17132B),
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (bill.items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text('No product details are available for this bill.'),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: const WidgetStatePropertyAll(
                  Color(0xFFF0EAFE),
                ),
                dataRowMinHeight: 36,
                dataRowMaxHeight: 44,
                headingRowHeight: 36,
                horizontalMargin: 12,
                columnSpacing: 17,
                columns: const [
                  DataColumn(label: Text('#')),
                  DataColumn(label: Text('Product')),
                  DataColumn(label: Text('Qty')),
                  DataColumn(label: Text('Price')),
                  DataColumn(label: Text('Total')),
                ],
                rows: [
                  for (var index = 0; index < bill.items.length; index++)
                    DataRow(
                      cells: [
                        DataCell(Text('${index + 1}')),
                        DataCell(
                          SizedBox(
                            width: 92,
                            child: Text(
                              bill.items[index].productName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        DataCell(Text('${bill.items[index].quantity}')),
                        DataCell(Text(_formatRupees(bill.items[index].price))),
                        DataCell(Text(_formatRupees(bill.items[index].total))),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyBillsCard extends StatelessWidget {
  final String message;

  const _EmptyBillsCard({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 25, horizontal: 16),
      decoration: _detailCardDecoration(),
      child: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF777184), fontSize: 13),
        ),
      ),
    );
  }
}

class _DashboardMessage extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;

  const _DashboardMessage({required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

BoxDecoration _detailCardDecoration() => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(13),
  border: Border.all(color: _dashboardBorder),
  boxShadow: const [
    BoxShadow(color: Color(0x0A32146B), blurRadius: 6, offset: Offset(0, 2)),
  ],
);

int _compareBillsDescending(_DashboardBill left, _DashboardBill right) {
  final leftDate = left.date;
  final rightDate = right.date;
  if (leftDate == null) return rightDate == null ? 0 : 1;
  if (rightDate == null) return -1;
  return rightDate.compareTo(leftDate);
}

DateTime? _parseDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

double _asDouble(dynamic value, {double fallback = 0}) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? fallback;
}

double _totalFor(List<_DashboardBill> bills) =>
    bills.fold(0, (total, bill) => total + bill.total);

bool _isSameDate(DateTime? date, DateTime target) =>
    date != null &&
    date.year == target.year &&
    date.month == target.month &&
    date.day == target.day;

double _salesOnDay(List<_DashboardBill> bills, DateTime day) => bills
    .where((bill) => _isSameDate(bill.date, day))
    .fold(0, (total, bill) => total + bill.total);

double _salesMonthToDate(List<_DashboardBill> bills, DateTime day) {
  final monthStart = DateTime(day.year, day.month);
  final dayEndExclusive = DateUtils.dateOnly(day).add(const Duration(days: 1));
  return bills
      .where((bill) {
        final date = bill.date;
        return date != null &&
            !date.isBefore(monthStart) &&
            date.isBefore(dayEndExclusive);
      })
      .fold(0, (total, bill) => total + bill.total);
}

List<DateTime> _chartDates(DateTimeRange range) {
  final start = DateUtils.dateOnly(range.start);
  final end = DateUtils.dateOnly(range.end);
  final dayCount = end.difference(start).inDays + 1;
  final step = (dayCount / 30).ceil();
  final dates = <DateTime>[];
  for (var offset = 0; offset < dayCount; offset += step) {
    dates.add(start.add(Duration(days: offset)));
  }
  if (dates.isEmpty || dates.last != end) dates.add(end);
  return dates;
}

String _formatRupees(double value) {
  final decimals = value % 1 == 0 ? 0 : 2;
  return NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: decimals,
  ).format(value);
}

String _formatAxisAmount(double value) {
  if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(0)}M';
  if (value >= 1000) return '${(value / 1000).toStringAsFixed(0)}k';
  return value.toStringAsFixed(0);
}

String _displayPhone(String value) {
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('91')) return '+$digits';
  return value;
}
