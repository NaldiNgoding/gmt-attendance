import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class TransCutiPage extends StatefulWidget {
  final String employeeId;
  final int initialYear;
  final String baseUrl;

  const TransCutiPage({
    super.key,
    required this.employeeId,
    required this.initialYear,
    required this.baseUrl,
  });

  @override
  State<TransCutiPage> createState() => _TransCutiPageState();
}

class _TransCutiPageState extends State<TransCutiPage> {
  // ====== PALET DELUXE ======
  static const Color kNavy = Color(0xFF0A2A66);
  static const Color kRoyal = Color(0xFF123E91);
  static const Color kBlue = Color(0xFF1E63C8);
  static const Color kSky = Color(0xFF4A90E2);
  static const Color kIce = Color(0xFFF4F8FF);
  static const Color kIceAlt = Color(0xFFEAF1FB);
  static const Color kGold = Color(0xFFD4AF37);
  static const Color kInk = Color(0xFF16233A);
  static const Color kMuted = Color(0xFF6B7A90);

  late int _selectedYear;
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _data = {};
  bool _balanceExpanded = false;
  bool _takenExpanded = false;
  bool _takenCarryExpanded = false;
  bool _takenBalanceExpanded = false;
  bool _adjustmentExpanded = false;
  bool _isLoadingTimeOffDetail = false;

  double _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is! List) return [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  double get _balance => _number(_data['balance']);
  double get _adjustmentBalance => _number(_data['adjustment_balance']);
  double get _carryForwardBalance => _number(
      _data['carryforward_balance'] ?? _netTransactionQty(_carryForward));
  double get _takenBalance =>
      _number(_data['taken_balance'] ?? _netTransactionQty(_taken));
  double get _expiredBalance => _number(_data['expired_balance']);
  double get _nextYearTaken => _number(_data['next_year_taken']);
  double get _detailRemainingBalance =>
      _balance +
      _carryForwardBalance +
      _takenBalance +
      _adjustmentBalance -
      _expiredBalance;

  bool _isCarryTransaction(Map<String, dynamic> item) {
    return (item['sub_taken_from']?.toString().toLowerCase() ?? '') == 'carry';
  }

  List<Map<String, dynamic>> get _takenFromCarryTransactions =>
      _taken.where(_isCarryTransaction).toList();

  List<Map<String, dynamic>> get _takenFromBalanceTransactions =>
      _taken.where((item) => !_isCarryTransaction(item)).toList();

  double _sumTransactionQty(List<Map<String, dynamic>> transactions) {
    return transactions.fold<double>(
      0,
      (total, item) => total + _number(item['qty'] ?? item['quantity']).abs(),
    );
  }

  double get _takenFromCarryTotal =>
      _sumTransactionQty(_takenFromCarryTransactions);

  double get _takenFromBalanceTotal =>
      _sumTransactionQty(_takenFromBalanceTransactions);

  List<Map<String, dynamic>> get _adjustments =>
      _asMapList(_data['adjustments']);

  List<Map<String, dynamic>> get _carryForward =>
      _asMapList(_data['carryforward']);

  double _netTransactionQty(List<Map<String, dynamic>> transactions) {
    return transactions.fold<double>(0, (total, item) {
      final qty = _number(item['qty'] ?? item['quantity']).abs();
      final changeType = item['change_type']?.toString().toLowerCase().trim();
      if (changeType == 'add') return total + qty;
      if (changeType == 'sub') return total - qty;
      return total;
    });
  }

  List<Map<String, dynamic>> get _taken => _asMapList(_data['taken']);

  @override
  void initState() {
    super.initState();
    _selectedYear = widget.initialYear;
    _loadTransactions();
  }

  Future<void> _loadTransactions() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final uri = Uri.parse('${widget.baseUrl}/gettranscutibyyearempid').replace(
        queryParameters: {
          'year': _selectedYear.toString(),
          'empid': widget.employeeId,
        },
      );

      final response = await http.get(
        uri,
        headers: const {'Accept': 'application/json'},
      );

      if (response.statusCode != 200) {
        throw Exception(
            'HTTP ${response.statusCode}: gagal mengambil transaksi cuti.');
      }

      final decoded = jsonDecode(response.body);

      if (decoded is! Map || decoded['success'] != true) {
        throw Exception(
          decoded is Map
              ? decoded['message']?.toString() ??
                  'Gagal mengambil transaksi cuti.'
              : 'Format response API tidak sesuai.',
        );
      }

      final rawData = decoded['data'];
      if (rawData is! Map) {
        throw Exception('Data transaksi cuti tidak ditemukan.');
      }

      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(rawData);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  // ============================================================
  // TOP PANEL
  // ============================================================
  Widget _buildTopPanel() {
    final years = <int>{
      _selectedYear,
      ...List.generate(5, (index) => DateTime.now().year - index),
    }.toList()
      ..sort((a, b) => b.compareTo(a));

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kNavy, kRoyal, kBlue, kSky],
          stops: [0.0, 0.35, 0.75, 1.0],
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(32),
          bottomRight: Radius.circular(32),
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x330A2A66),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.of(context).padding.top + 8,
        20,
        28,
      ),
      child: Column(
        children: [
          // HEADER
          Row(
            children: [
              _circleIconButton(
                icon: Icons.arrow_back_ios_new_rounded,
                onTap: () => Navigator.of(context).maybePop(),
              ),
              const Expanded(
                child: Text(
                  'Cuti Tahunan',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),

          const SizedBox(height: 22),

          // SUMMARY CARDS
          Row(
            children: [
              Expanded(
                child: _buildSummaryCard(
                  title: 'Remaining Balance',
                  value: _formatDays(_detailRemainingBalance),
                  icon: Icons.account_balance_wallet_rounded,
                  accent: kGold,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _buildSummaryCard(
                  title: 'Taken',
                  value: _formatDays(_takenBalance.abs()),
                  icon: Icons.event_busy_rounded,
                  accent: Colors.white,
                ),
              ),
            ],
          ),

          const SizedBox(height: 22),

          // YEAR DROPDOWN
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x22000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: _selectedYear,
                isExpanded: true,
                icon: const Icon(Icons.keyboard_arrow_down_rounded,
                    color: kRoyal),
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(14),
                items: years.map((year) {
                  return DropdownMenuItem<int>(
                    value: year,
                    child: Row(
                      children: [
                        const Icon(Icons.calendar_today_rounded,
                            size: 16, color: kBlue),
                        const SizedBox(width: 10),
                        Text(
                          year.toString(),
                          style: const TextStyle(
                            color: kInk,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (year) async {
                  if (year == null || year == _selectedYear) return;
                  setState(() => _selectedYear = year);
                  await _loadTransactions();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _circleIconButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.15),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withOpacity(0.35)),
      ),
      child: IconButton(
        onPressed: onTap,
        padding: EdgeInsets.zero,
        icon: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }

  Widget _buildSummaryCard({
    required String title,
    required String value,
    required IconData icon,
    required Color accent,
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 118),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white,
            Colors.white.withOpacity(0.92),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.7), width: 1),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: kRoyal.withOpacity(0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: kRoyal),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: kInk,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              color: kMuted,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  String _formatDays(double value) {
    final number = value == value.truncateToDouble()
        ? value.toInt().toString()
        : value.toStringAsFixed(1);
    return '$number ${value.abs() == 1 ? 'day' : 'days'}';
  }

  Widget _buildAnimatedExpansion({
    required bool expanded,
    required Widget child,
  }) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOutCubic,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: double.infinity,
        child: expanded ? child : const SizedBox.shrink(),
      ),
    );
  }

  // ============================================================
  // SECTIONS
  // ============================================================
  Widget _buildBalanceSection() {
    return _buildSectionCard(
      child: Column(
        children: [
          _buildSectionHeader(
            title: 'Balance',
            amount: _formatDays(_balance),
            expanded: _balanceExpanded,
            icon: Icons.account_balance_wallet_rounded,
            onTap: () => setState(() => _balanceExpanded = !_balanceExpanded),
          ),
          _buildAnimatedExpansion(
            expanded: _balanceExpanded,
            child: Column(
              children: [
                _buildDetailRow(
                  title: 'Beginning',
                  amount: _formatDays(_balance),
                  titleColor: const Color(0xFF1B7F4B),
                ),
                _buildDetailRow(
                  title: 'Carry forward',
                  amount: _formatDays(_carryForwardBalance),
                  titleColor: const Color(0xFF1B7F4B),
                ),
                _buildDetailRow(
                  title: 'Expired',
                  amount: _formatDays(_expiredBalance),
                  titleColor: const Color(0xFFC0392B),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTakenSection() {
    return _buildSectionCard(
      child: Column(
        children: [
          _buildSectionHeader(
            title: 'Taken',
            amount: _formatDays(_takenBalance),
            expanded: _takenExpanded,
            icon: Icons.event_busy_rounded,
            onTap: () => setState(() => _takenExpanded = !_takenExpanded),
          ),
          _buildAnimatedExpansion(
            expanded: _takenExpanded,
            child: Column(
              children: [
                _buildSectionHeader(
                  title: 'Taken from Carry',
                  amount: _formatDays(_takenFromCarryTotal),
                  expanded: _takenCarryExpanded,
                  onTap: () => setState(
                      () => _takenCarryExpanded = !_takenCarryExpanded),
                  compact: true,
                ),
                _buildAnimatedExpansion(
                  expanded: _takenCarryExpanded,
                  child: _buildTransactionList(_takenFromCarryTransactions),
                ),
                _buildSectionHeader(
                  title: 'Taken from Balance',
                  amount: _formatDays(_takenFromBalanceTotal),
                  expanded: _takenBalanceExpanded,
                  onTap: () => setState(
                      () => _takenBalanceExpanded = !_takenBalanceExpanded),
                  compact: true,
                ),
                _buildAnimatedExpansion(
                  expanded: _takenBalanceExpanded,
                  child: _buildTransactionList(_takenFromBalanceTransactions),
                ),
                _buildDetailRow(
                  title: 'Taken next year',
                  amount: _formatDays(_nextYearTaken.abs()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdjustmentSection() {
<<<<<<< HEAD
    return _buildSectionCard(
      child: Column(
        children: [
          _buildSectionHeader(
            title: 'Adjustment',
            amount: _formatDays(_adjustmentBalance),
            subtitle: '${_adjustments.length} transactions',
            expanded: _adjustmentExpanded,
            icon: Icons.tune_rounded,
            onTap: () =>
                setState(() => _adjustmentExpanded = !_adjustmentExpanded),
          ),
          _buildAnimatedExpansion(
            expanded: _adjustmentExpanded,
            child: _buildTransactionList(_adjustments),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // SHARED WIDGETS
  // ============================================================
  Widget _buildSectionCard({required Widget child}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kIceAlt, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140A2A66),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
=======
    return Column(
      children: [
        _buildSectionHeader(
          title: 'Adjustment',
          amount: _formatDays(_adjustmentBalance),
          subtitle: '${_adjustments.length} transactions',
          expanded: _adjustmentExpanded,
          onTap: () {
            setState(() {
              _adjustmentExpanded = !_adjustmentExpanded;
            });
          },
        ),
        _buildAnimatedExpansion(
          expanded: _adjustmentExpanded,
          child: _buildTransactionList(
            _adjustments,
            isAdjustment: true,
          ),
        ),
      ],
>>>>>>> 9fdd8fdc1570cdc6e18afd17c9c985551ba3b384
    );
  }

  Widget _buildSectionHeader({
    required String title,
    required String amount,
    required bool expanded,
    required VoidCallback onTap,
    IconData? icon,
    String? subtitle,
    bool compact = false,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: compact ? 14 : 18,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: compact
                ? [kIce, Colors.white]
                : [kIceAlt.withOpacity(0.9), Colors.white],
          ),
          border: Border(
            bottom: BorderSide(color: kIceAlt, width: 1),
          ),
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: compact ? 32 : 40,
                height: compact ? 32 : 40,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [kRoyal, kSky],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x331E63C8),
                      blurRadius: 8,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(
                  icon,
                  color: Colors.white,
                  size: compact ? 16 : 20,
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: compact ? 14 : 16,
                      fontWeight: FontWeight.w800,
                      color: kInk,
                      letterSpacing: 0.1,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: kMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                amount,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: compact ? 14 : 16,
                  fontWeight: FontWeight.w800,
                  color: kRoyal,
                ),
              ),
            ),
            const SizedBox(width: 10),
            AnimatedRotation(
              turns: expanded ? 0.5 : 0.0,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeInOut,
              child: Container(
                width: compact ? 26 : 30,
                height: compact ? 26 : 30,
                decoration: BoxDecoration(
                  color: kRoyal.withOpacity(0.08),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: compact ? 20 : 24,
                  color: kRoyal,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow({
    required String title,
    required String amount,
    Color? titleColor,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: kIce.withOpacity(0.6),
        border: Border(
          bottom: BorderSide(color: kIceAlt, width: 1),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: titleColor ?? kBlue,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: titleColor ?? kInk,
              ),
            ),
          ),
          Text(
            amount,
            style: const TextStyle(
              fontSize: 13.5,
              color: kInk,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

<<<<<<< HEAD
  Widget _buildTransactionList(List<Map<String, dynamic>> transactions) {
=======
  Widget _buildTransactionList(
    List<Map<String, dynamic>> transactions, {
    bool isAdjustment = false,
  }) {
>>>>>>> 9fdd8fdc1570cdc6e18afd17c9c985551ba3b384
    if (transactions.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        color: kIce.withOpacity(0.5),
        child: Row(
          children: [
            Icon(Icons.inbox_rounded, size: 18, color: kMuted.withOpacity(0.7)),
            const SizedBox(width: 8),
            Text(
              'Tidak ada transaksi.',
              style: TextStyle(
                fontSize: 13,
                color: kMuted.withOpacity(0.9),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      );
    }

<<<<<<< HEAD
    return Container(
      color: kIce.withOpacity(0.35),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      child: Column(
        children: transactions.map(_buildTransactionTile).toList(),
      ),
    );
  }
=======
    return Column(
      children: transactions.map((item) {
        final date = item['date'];
        final offDataRefId = (item['offdata_ref_id'] ?? '').toString().trim();
        final hasTimeOffDetail = offDataRefId.isNotEmpty &&
            offDataRefId != '0' &&
            offDataRefId.toLowerCase() != 'null';
        final qty = _number(item['qty']);
        final changeType = item['change_type']?.toString().toLowerCase() ?? '';
>>>>>>> 9fdd8fdc1570cdc6e18afd17c9c985551ba3b384

  Widget _buildTransactionTile(Map<String, dynamic> item) {
    final date = item['date'];
    final qty = _number(item['qty']);
    final changeType = item['change_type']?.toString().toLowerCase() ?? '';

    final isSub = changeType == 'sub';
    final isAdd = changeType == 'add';

<<<<<<< HEAD
    final amount = isSub
        ? '-${_formatDays(qty.abs())}'
        : isAdd
            ? '+${_formatDays(qty.abs())}'
            : _formatDays(qty);

    final amountColor = isSub
        ? const Color(0xFFC0392B)
        : isAdd
            ? const Color(0xFF1B7F4B)
            : kInk;

    final generatedBy = item['createdbyname']?.toString().trim() ?? '';
    final expiry = item['expireddate']?.toString().trim() ?? '';
    final description = item['description']?.toString().trim() ?? '';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kIceAlt, width: 1),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F0A2A66),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Accent bar
            Container(
              width: 5,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: isSub
                      ? [const Color(0xFFE74C3C), const Color(0xFFC0392B)]
                      : isAdd
                          ? [const Color(0xFF2ECC71), const Color(0xFF1B7F4B)]
                          : [kSky, kRoyal],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            _formatTransactionDate(date),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: kInk,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: amountColor.withOpacity(0.10),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            amount,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: amountColor,
=======
        return GestureDetector(
          onTap: isAdjustment
              ? () => _showAdjustmentDetail(item)
              : hasTimeOffDetail
                  ? () => _showTimeOffDetail(offDataRefId)
                  : null,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF2F6F9),
              border: Border(
                bottom: BorderSide(color: Colors.grey.shade300),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        _formatTransactionDate(date),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      amount,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                if (generatedBy.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    'Generated By: $generatedBy',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade600,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
                if (expiry.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Expired: ${_formatTransactionDate(expiry)}',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade600,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
                if (!isAdjustment && description.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    'Description: $description',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade600,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  void _showAdjustmentDetail(Map<String, dynamic> item) {
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return _buildAdjustmentDetailPopup(
          dialogContext,
          item,
        );
      },
    );
  }

  Widget _buildAdjustmentDetailPopup(
    BuildContext dialogContext,
    Map<String, dynamic> item,
  ) {
    final code = (item['off_type'] ?? '-').toString();

    final dateAdded = _formatTransactionDate(
      item['date']?.toString() ?? '',
    );

    final description = (item['description'] ?? '-').toString().trim();

    const navy = Color(0xFF0D47A1);
    const yellow = Color(0xFFFFD54F);

    return Dialog(
      backgroundColor: Colors.white,
      elevation: 16,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 24,
        vertical: 24,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(
                20,
                20,
                20,
                22,
              ),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF0B3D82),
                    Color(0xFF1565B8),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.calendar_today_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'TIMEOFF ADJUSTMENT',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: yellow,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          code,
                          style: const TextStyle(
                            color: Color(0xFF17345C),
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Icon(
                        Icons.calendar_today_rounded,
                        color: yellow,
                        size: 19,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          dateAdded,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DESCRIPTION',
                    style: TextStyle(
                      color: Colors.grey.shade600,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2F6FC),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: const Color(0xFFE5EBF3),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.description_outlined,
                          color: navy,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            description.isEmpty ? '-' : description,
                            style: const TextStyle(
                              color: Color(0xFF26364A),
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(dialogContext);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: navy,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Tutup',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showTimeOffDetail(String timeOffDataId) async {
    if (_isLoadingTimeOffDetail) return;

    setState(() {
      _isLoadingTimeOffDetail = true;
    });

    try {
      final uri = Uri.parse(
        '${widget.baseUrl}/gettimeoffbyid',
      ).replace(
        queryParameters: {
          'id': timeOffDataId,
        },
      );

      final response = await http.get(
        uri,
        headers: const {
          'Accept': 'application/json',
        },
      );

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final decoded = jsonDecode(response.body);

      if (decoded is! Map || decoded['success'] != true) {
        throw Exception(
          decoded is Map
              ? decoded['message'] ?? 'Gagal mengambil detail Time-Off.'
              : 'Format response tidak sesuai.',
        );
      }

      final rawDetail = decoded['data'];

      if (rawDetail is! Map) {
        throw Exception('Detail Time-Off tidak ditemukan.');
      }

      final detail = Map<String, dynamic>.from(rawDetail);

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) {
          return _buildTimeOffDetailPopup(
            dialogContext,
            detail,
          );
        },
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal mengambil detail Time-Off: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingTimeOffDetail = false;
        });
      }
    }
  }

  Widget _buildTimeOffDetailPopup(
    BuildContext dialogContext,
    Map<String, dynamic> detail,
  ) {
    final timeOffCode = (detail['timeoffcode'] ?? '-').toString();

    final dateStart = _formatTransactionDate(
      detail['datestart']?.toString() ?? '',
    );

    final dateEnd = _formatTransactionDate(
      detail['dateend']?.toString() ?? '',
    );

    final reason = (detail['reason'] ?? '-').toString().trim();

    const navy = Color(0xFF0D47A1);
    const yellow = Color(0xFFFFD54F);

    return Dialog(
      backgroundColor: Colors.white,
      elevation: 16,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 24,
        vertical: 24,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // HEADER
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF0B3D82),
                    Color(0xFF1565B8),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.calendar_month_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'TIME-OFF DETAILS',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: yellow,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          timeOffCode,
                          style: const TextStyle(
                            color: Color(0xFF17345C),
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Icon(
                        Icons.date_range_rounded,
                        color: yellow,
                        size: 19,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '$dateStart – $dateEnd',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // CONTENT
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'REASON',
                    style: TextStyle(
                      color: Colors.grey.shade600,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2F6FC),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: const Color(0xFFE5EBF3),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.description_outlined,
                          color: navy,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            reason.isEmpty ? '-' : reason,
                            style: const TextStyle(
                              color: Color(0xFF26364A),
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              height: 1.4,
>>>>>>> 9fdd8fdc1570cdc6e18afd17c9c985551ba3b384
                            ),
                          ),
                        ),
                      ],
                    ),
<<<<<<< HEAD
                    if (generatedBy.isNotEmpty || expiry.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        [
                          if (generatedBy.isNotEmpty)
                            'Generated by: $generatedBy',
                          if (expiry.isNotEmpty)
                            'Expired: ${_formatTransactionDate(expiry)}',
                        ].join('  •  '),
                        style: const TextStyle(
                          fontSize: 11,
                          color: kMuted,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        description,
                        style: const TextStyle(
                          fontSize: 11,
                          color: kMuted,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
=======
                  ),
                  const SizedBox(height: 20),

                  // CLOSE BUTTON
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(dialogContext);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: navy,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Tutup',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
>>>>>>> 9fdd8fdc1570cdc6e18afd17c9c985551ba3b384
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatTransactionDate(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value.isEmpty ? '-' : value;

    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final day = date.day.toString().padLeft(2, '0');
    return '$day ${months[date.month - 1]} ${date.year}';
  }

  // ============================================================
  // BUILD
  // ============================================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kIce,
      body: Stack(
        children: [
          if (_isLoading && _data.isEmpty)
            const Center(child: CircularProgressIndicator(color: kRoyal))
          else if (_error != null && _data.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEBEE),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.error_outline,
                          color: Color(0xFFC0392B), size: 40),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: kInk),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _loadTransactions,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Coba Lagi'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kRoyal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ListView(
              padding: EdgeInsets.zero,
              physics: const BouncingScrollPhysics(),
              children: [
                _buildTopPanel(),
                const SizedBox(height: 16),
                if (_error != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF4E5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFFD8A8)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline,
                            color: Color(0xFFB7791F), size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Gagal memperbarui data. Data sebelumnya masih '
                            'ditampilkan. $_error',
                            style: const TextStyle(
                              color: Color(0xFF7B4E0A),
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                _buildBalanceSection(),
                _buildTakenSection(),
                _buildAdjustmentSection(),
                const SizedBox(height: 24),
              ],
            ),
          if (_isLoading && _data.isNotEmpty)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(
                minHeight: 3,
                color: kGold,
                backgroundColor: Color(0x33FFFFFF),
              ),
            ),
        ],
      ),
    );
  }
}