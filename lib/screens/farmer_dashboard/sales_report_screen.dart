import 'dart:async';
import 'package:farmm/theme/app_theme.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/farmer_order_model.dart';
import '../../models/sales_report.dart';
import '../../services/opex_service.dart';
import '../../utils/crop_icons.dart';
import 'farmer_orders_tab.dart';
import 'opex_screen.dart';
import '../../localization/app_phrases.dart';

// Monthly sales report: delivered or paid sales, pending orders, top crops and the
// month's expenses (OPEX) for the net. It reads the dashboard's shared orders
// and the shared expenses cache, so opening it doesn't repeat their requests.

const Color _primaryGreen = Color(0xFF4CAF50);
const Color _darkGreen = Color(0xFF2E7D32);
const Color _lightGreenBg = Color(0xFFE8F5E9);

final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);
final NumberFormat _pesoWhole = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 0);
final NumberFormat _number = NumberFormat.decimalPattern('en_PH');
final NumberFormat _percent = NumberFormat('#,##0.#', 'en_PH');

String _kg(double value) => '${_number.format(value)} kg';

/// "1 order" / "3 orders"
String _count(int n, String word) => n == 1 ? '1 $word' : '$n ${word}s';

const TextStyle _sectionLabel = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.bold,
  color: _darkGreen,
  letterSpacing: 0.8,
);

class SalesReportScreen extends StatefulWidget {
  /// The dashboard's shared orders (the same list as the Orders tab).
  final FarmerOrdersController controller;

  /// Today's date. Only tests pass it; the app uses the phone's clock.
  final DateTime? now;

  const SalesReportScreen({super.key, required this.controller, this.now});

  @override
  State<SalesReportScreen> createState() => _SalesReportScreenState();
}

class _SalesReportScreenState extends State<SalesReportScreen> {
  /// Safety cap if the server ever pages orders (it sends all at once today).
  static const int _maxExtraPages = 20;

  final OpexService _opex = OpexService.instance;
  late final SalesMonth _thisMonth = SalesMonth.of(widget.now ?? DateTime.now());
  late SalesMonth _month = _thisMonth;
  bool _fetchingPages = false;

  FarmerOrdersController get _orders => widget.controller;

  @override
  void initState() {
    super.initState();
    // After the first frame: loading notifies listeners, which can't happen
    // while the screen is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadOrders(force: !_orders.loadedOnce));
      unawaited(_opex.ensureLoaded());
    });
  }

  /// Loads the orders when needed, then any pages not loaded yet.
  Future<void> _loadOrders({required bool force}) async {
    // reload() joins a load that is already running instead of sending another.
    if (force || _orders.isLoading) await _orders.reload();
    await _loadRemainingPages();
  }

  /// The report needs every order, not just the first page.
  Future<void> _loadRemainingPages() async {
    if (_fetchingPages) return;
    _fetchingPages = true;
    try {
      for (var i = 0; i < _maxExtraPages && mounted && _orders.hasMore; i++) {
        if (_orders.isLoading || _orders.isLoadingMore) break;
        if (await _orders.loadMore() != null) break;
      }
    } finally {
      _fetchingPages = false;
    }
  }

  /// Pull-to-refresh: fresh orders and expenses.
  Future<void> _refresh() => Future.wait([_loadOrders(force: true), _opex.refresh()]);

  void _select(SalesMonth month) => setState(() => _month = month);

  /// The oldest month that can be opened: January of last year, or earlier
  /// when orders or expenses go back further.
  SalesMonth _firstMonth(List<FarmerOrderModel> orders) {
    var first = SalesMonth(_thisMonth.year - 1, 1);
    for (final m in [MonthlySalesReport.earliestMonth(orders), MonthlyOpex.earliestMonth(_opex.entries)]) {
      if (m != null && m.isBefore(first)) first = m;
    }
    return first;
  }

  Future<void> _pickMonth(SalesMonth first, List<SalesMonth> withSales) async {
    final picked = await showDialog<SalesMonth>(
      context: context,
      builder: (_) => _MonthPickerDialog(
        selected: _month,
        first: first,
        last: _thisMonth,
        withSales: withSales.toSet(),
      ),
    );
    if (picked != null && mounted) _select(picked);
  }

  void _openExpenses() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const OpexScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        title: const TrText('Monthly sales report', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        elevation: 0.5,
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([_orders, _opex]),
        builder: (context, _) => RefreshIndicator(
          color: _primaryGreen,
          onRefresh: _refresh,
          child: _buildBody(),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (!_orders.loadedOnce) {
      final error = _orders.error;
      if (error != null && !_orders.isLoading) return _buildError(error);
      return _buildLoading();
    }

    final orders = _orders.orders;
    final first = _firstMonth(orders);
    final withSales = [
      for (final m in MonthlySalesReport.monthsWithSales(orders))
        if (!m.isAfter(_thisMonth)) m,
    ];
    final report = MonthlySalesReport.of(orders, _month);
    final previous = MonthlySalesReport.of(orders, _month.previous);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _buildMonthSwitcher(first, withSales),
        if (withSales.isNotEmpty) _buildMonthsWithSales(withSales),
        if (_orders.error != null) _buildStaleBanner(_orders.error!),
        const SizedBox(height: 14),
        if (report.hasSales) _buildSalesCard(report, previous) else _buildEmptyMonth(report, previous),
        // Right under the main figure, so it's clear what it counts.
        const SizedBox(height: 10),
        const _RuleNote(),
        if (report.hasSales) ...[
          const SizedBox(height: 14),
          _buildTopCrops(report),
          const SizedBox(height: 14),
          _buildWeeks(report),
        ],
        if (report.pendingOrders > 0) ...[
          const SizedBox(height: 14),
          _buildPending(report),
        ],
        const SizedBox(height: 14),
        _buildExpensesAndNet(report),
        ..._buildNotes(orders, report),
      ],
    );
  }

  // --- Loading and error ------------------------------------------------------

  Widget _buildLoading() {
    Widget box(double height) => Container(
          height: height,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: BorderRadius.circular(18)),
        );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: _primaryGreen),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TrText('Loading your sales…', style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700))),
            ),
          ],
        ),
        const SizedBox(height: 16),
        box(64),
        box(170),
        box(120),
        box(140),
      ],
    );
  }

  Widget _buildError(String message) {
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cloud_off_rounded, color: Colors.red.shade400, size: 48),
                    const SizedBox(height: 12),
                    TrText(
                      'Couldn\'t load your sales',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
                    ),
                    const SizedBox(height: 6),
                    TrText(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700)),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _primaryGreen,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: _orders.isLoading ? null : _refresh,
                      icon: const Icon(Icons.refresh),
                      label: TrText(
                        _orders.isLoading ? 'Loading…' : 'Try again',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStaleBanner(String message) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(color: AppColors.pale(Colors.amber.shade50), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: AppColors.ink(Colors.amber.shade900)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.trf('Couldn\'t refresh your orders. Showing the last loaded ones. {message}', {'message': message}),
              style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.amber.shade900)),
            ),
          ),
          TextButton(
            onPressed: _orders.isLoading ? null : () => _loadOrders(force: true),
            style: TextButton.styleFrom(foregroundColor: _darkGreen),
            child: const TrText('Retry'),
          ),
        ],
      ),
    );
  }

  // --- Month switcher -----------------------------------------------------------

  Widget _buildMonthSwitcher(SalesMonth first, List<SalesMonth> withSales) {
    final canGoBack = _month.isAfter(first);
    final canGoForward = _month.isBefore(_thisMonth);
    return _Panel(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: context.tr('Previous month'),
            color: _darkGreen,
            onPressed: canGoBack ? () => _select(_month.previous) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Semantics(
              button: true,
              label: context.tr('Choose a month'),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _pickMonth(first, withSales),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Shrinks instead of cutting the month at a large Font Size.
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: TrText(
                                _month.label,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.text,
                                ),
                              ),
                            ),
                          ),
                          const Icon(Icons.arrow_drop_down, color: _darkGreen),
                        ],
                      ),
                      TrText(
                        _month == _thisMonth ? 'This month • all farms' : 'All farms',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: context.tr('Next month'),
            color: _darkGreen,
            onPressed: canGoForward ? () => _select(_month.next) : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthsWithSales(List<SalesMonth> months) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TrText('MONTHS WITH SALES', style: _sectionLabel),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final m in months)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: TrText(m.shortLabel),
                      selected: m == _month,
                      onSelected: (_) => _select(m),
                      selectedColor: _lightGreenBg,
                      backgroundColor: AppColors.surface,
                      showCheckmark: false,
                      side: BorderSide(color: m == _month ? _primaryGreen : Colors.grey.shade300),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: m == _month ? _darkGreen : AppColors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- Sales --------------------------------------------------------------------

  Widget _buildSalesCard(MonthlySalesReport r, MonthlySalesReport previous) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_darkGreen, _primaryGreen],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: _primaryGreen.withValues(alpha: 0.25), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.trf('SALES IN {month}', {'month': r.month.label}).toUpperCase(),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 0.8),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: TrText(
              _peso.format(r.revenue),
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: Colors.white),
            ),
          ),
          const SizedBox(height: 8),
          _buildChange(r, previous),
          const SizedBox(height: 14),
          Row(
            children: [
              _heroStat('Orders', '${r.soldOrders}'),
              _heroStat('Kg sold', _number.format(r.kgSold)),
              _heroStat(
                'Avg price',
                r.averagePricePerKg == null ? '—' : '${_peso.format(r.averagePricePerKg)}/kg',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroStat(String label, String value) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: TrText(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Colors.white)),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: TrText(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white70)),
            ),
          ],
        ),
      ),
    );
  }

  /// "▲ 25% vs Nov 2026 (₱8,000)" on a white pill.
  Widget _buildChange(MonthlySalesReport r, MonthlySalesReport previous) {
    final change = percentChange(previous.revenue, r.revenue);
    final prevLabel = previous.month.shortLabel;
    final IconData icon;
    final Color color;
    final String text;
    if (change == null) {
      icon = Icons.remove;
      color = Colors.grey.shade700;
      text = 'No sales in $prevLabel to compare with';
    } else if (change.abs() < 0.05) {
      icon = Icons.drag_handle;
      color = Colors.grey.shade700;
      text = 'Same as $prevLabel';
    } else {
      final up = change > 0;
      icon = up ? Icons.arrow_upward : Icons.arrow_downward;
      color = up ? _darkGreen : Colors.red.shade700;
      text = '${up ? 'Up' : 'Down'} ${_percent.format(change.abs())}% vs $prevLabel '
          '(${_pesoWhole.format(previous.revenue)})';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: TrText(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyMonth(MonthlySalesReport r, MonthlySalesReport previous) {
    final String hint;
    if (r.pendingOrders > 0) {
      hint = '${_count(r.pendingOrders, 'order')} for this month ${r.pendingOrders == 1 ? 'is' : 'are'} '
          'not delivered or paid yet. They count as sales once delivered or paid.';
    } else if (previous.hasSales) {
      hint = 'In ${previous.month.label} you sold ${_peso.format(previous.revenue)}.';
    } else {
      hint = 'Sales show up here once a buyer\'s order is delivered or paid.';
    }
    return _Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(Icons.bar_chart_rounded, size: 44, color: Colors.grey.shade400),
          const SizedBox(height: 10),
          Text(
            context.trf('No completed sales in {month}', {'month': r.month.label}),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
          ),
          const SizedBox(height: 6),
          TrText(
            hint,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700), height: 1.3),
          ),
        ],
      ),
    );
  }

  Widget _buildPending(MonthlySalesReport r) {
    final color = Colors.amber.shade900;
    return _Panel(
      border: Colors.amber.shade200,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.schedule, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: TrText(
                  'Pending (not delivered or paid yet)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: TrText(
              _peso.format(r.pendingValue),
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: color),
            ),
          ),
          TrText(
            '${_count(r.pendingOrders, 'order')} • ${_kg(r.pendingKg)}',
            style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700)),
          ),
          const SizedBox(height: 4),
          TrText(
            'Not counted in sales until delivered or paid.',
            style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
          ),
        ],
      ),
    );
  }

  Widget _buildTopCrops(MonthlySalesReport r) {
    const maxShown = 5;
    final shown = r.crops.take(maxShown).toList();
    final hidden = r.crops.length - shown.length;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TrText('TOP CROPS', style: _sectionLabel),
          const SizedBox(height: 12),
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(height: 14),
            _cropRow(shown[i]),
          ],
          if (hidden > 0) ...[
            const SizedBox(height: 10),
            TrText('+ ${_count(hidden, 'more crop')}', style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600))),
          ],
        ],
      ),
    );
  }

  Widget _cropRow(CropSales c) {
    final share = c.share.clamp(0.0, 1.0);
    final details = [
      _peso.format(c.revenue),
      if (c.kg > 0) _kg(c.kg),
      '${(share * 100).round()}% of sales',
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CropIconBox(icon: CropIcons.cropIconFor(c.name), size: 36),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TrText(
                c.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.text),
              ),
              const SizedBox(height: 2),
              TrText(details.join(' • '), style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700))),
              const SizedBox(height: 6),
              _Bar(value: share),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWeeks(MonthlySalesReport r) {
    final best = r.weeks.fold<double>(0, (m, w) => math.max(m, w.revenue));
    final monthShort = DateFormat('MMM').format(DateTime(r.month.year, r.month.month));
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TrText('SALES BY WEEK', style: _sectionLabel),
          const SizedBox(height: 12),
          for (final w in r.weeks)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ValueRow(
                    label: TrText(
                      w.orders == 0
                          ? '$monthShort ${w.firstDay}–${w.lastDay}'
                          : '$monthShort ${w.firstDay}–${w.lastDay} • ${_count(w.orders, 'order')}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.text),
                    ),
                    value: TrText(
                      w.orders == 0 ? '—' : _peso.format(w.revenue),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: w.orders == 0 ? Colors.grey : _darkGreen,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  _Bar(value: best > 0 ? w.revenue / best : 0),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // --- Expenses and net ---------------------------------------------------------

  Widget _buildExpensesAndNet(MonthlySalesReport r) {
    final children = <Widget>[
      const TrText('EXPENSES & NET', style: _sectionLabel),
      const SizedBox(height: 12),
      _moneyRow('Sales (delivered or paid)', _peso.format(r.revenue), color: _darkGreen),
      const SizedBox(height: 10),
    ];

    final listingsError = _opex.listingsError;
    if (!_opex.hasLoaded) {
      if (listingsError != null && !_opex.isLoadingListings) {
        children.addAll([
          _inlineMessage(
            Icons.cloud_off_rounded,
            'Couldn\'t load your expenses, so the net can\'t be worked out. $listingsError',
            Colors.red.shade700,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _opex.refresh,
              icon: const Icon(Icons.refresh, size: 18),
              label: const TrText('Try again'),
              style: TextButton.styleFrom(foregroundColor: _darkGreen),
            ),
          ),
        ]);
      } else {
        children.add(_loadingLine('Loading your expenses…'));
      }
      return _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children));
    }

    final opex = MonthlyOpex.of(_opex.entries, r.month);
    final net = r.revenue - opex.total;

    if (opex.isLoading) {
      final done = opex.cropCount - opex.loadingCount;
      children.addAll([
        _moneyRow('Expenses (OPEX)', '…'),
        const Divider(height: 20),
        _moneyRow('Net', '…'),
        const SizedBox(height: 8),
        _loadingLine('Loading expenses: $done of ${_count(opex.cropCount, 'crop')} done'),
      ]);
    } else {
      final netColor = net > 0 ? _darkGreen : (net < 0 ? Colors.red.shade700 : Colors.grey.shade700);
      children.addAll([
        _moneyRow(
          'Expenses (OPEX)',
          opex.total > 0 ? '− ${_peso.format(opex.total)}' : _peso.format(0),
          color: opex.total > 0 ? Colors.red.shade600 : Colors.grey.shade700,
          sub: opex.cropCount == 0
              ? 'You have no crop listings yet, so there are no expenses.'
              : opex.count == 0
                  ? 'No expenses dated in ${r.month.label}.'
                  : '${_count(opex.count, 'expense')} dated in ${r.month.label}',
        ),
        for (final c in opex.byCategory.take(4))
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 12),
            child: _ValueRow(
              label: TrText(c.label, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700))),
              value: TrText(_peso.format(c.amount), style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade800))),
            ),
          ),
        const Divider(height: 24),
        _moneyRow(
          'Net',
          net < 0 ? '−${_peso.format(-net)}' : _peso.format(net),
          color: netColor,
          big: true,
          sub: 'Sales minus expenses',
        ),
      ]);
      if (opex.failedCount > 0) {
        children.addAll([
          const SizedBox(height: 10),
          _inlineMessage(
            Icons.warning_amber_rounded,
            'Expenses of ${_count(opex.failedCount, 'crop')} couldn\'t be loaded and are not counted, '
            'so the net may be too high.',
            Colors.orange.shade900,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _opex.retryFailedExpenses,
              icon: const Icon(Icons.refresh, size: 18),
              label: const TrText('Retry'),
              style: TextButton.styleFrom(foregroundColor: _darkGreen),
            ),
          ),
        ]);
      }
    }

    if (opex.undatedCount > 0) {
      children.addAll([
        const SizedBox(height: 10),
        _inlineMessage(
          Icons.event_busy_outlined,
          '${_count(opex.undatedCount, 'expense')} (${_peso.format(opex.undatedTotal)}) '
          '${opex.undatedCount == 1 ? 'has' : 'have'} no date (undated), so '
          '${opex.undatedCount == 1 ? 'it is' : 'they are'} not counted in any month. '
          'Add a date in Expenses & Profit.',
          Colors.grey.shade700,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _openExpenses,
            icon: const Icon(Icons.receipt_long_outlined, size: 18),
            label: const TrText('Open Expenses'),
            style: TextButton.styleFrom(foregroundColor: _darkGreen),
          ),
        ),
      ]);
    }
    if (listingsError != null) {
      children.addAll([
        const SizedBox(height: 6),
        TrText(
          'Couldn\'t refresh your expenses. Showing the last loaded ones.',
          style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.amber.shade900)),
        ),
      ]);
    }
    if (_opex.mayHaveMoreListings) {
      children.addAll([
        const SizedBox(height: 6),
        Text(
          context.trf('Expenses cover your first {limit} crop listings.', {'limit': OpexService.listingsLimit}),
          style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
        ),
      ]);
    }

    return _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children));
  }

  Widget _moneyRow(String label, String value, {Color? color, String? sub, bool big = false}) {
    return _ValueRow(
      label: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(
            label,
            style: TextStyle(fontSize: big ? 14 : 13, fontWeight: FontWeight.bold, color: AppColors.text),
          ),
          if (sub != null) TrText(sub, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600))),
        ],
      ),
      value: TrText(
        value,
        style: TextStyle(fontSize: big ? 20 : 15, fontWeight: FontWeight.w900, color: color ?? AppColors.text),
      ),
    );
  }

  Widget _inlineMessage(IconData icon, String text, Color color) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(child: TrText(text, style: TextStyle(fontSize: 12, color: color, height: 1.3))),
      ],
    );
  }

  Widget _loadingLine(String text) {
    return Row(
      children: [
        const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2, color: _primaryGreen),
        ),
        const SizedBox(width: 8),
        Expanded(child: TrText(text, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700)))),
      ],
    );
  }

  // --- Notes ----------------------------------------------------------------------

  List<Widget> _buildNotes(List<FarmerOrderModel> orders, MonthlySalesReport r) {
    final notes = <String>[
      if (r.soldWithoutTotal > 0)
        '${r.soldWithoutTotal} sold order(s) this month have no total and are not in the sales amount.',
      if (MonthlySalesReport.undatedSales(orders) > 0)
        '${MonthlySalesReport.undatedSales(orders)} sold order(s) have no date and are not in any month.',
      if (_orders.skippedRows > 0)
        '${_orders.skippedRows} order(s) from the server couldn\'t be read and are not counted.',
      if (_month == _thisMonth && MonthlySalesReport.pendingAfter(orders, _thisMonth) > 0)
        '${MonthlySalesReport.pendingAfter(orders, _thisMonth)} more order(s) are set for delivery '
            'after ${_thisMonth.label}.',
    ];
    return [
      for (final note in notes) ...[
        const SizedBox(height: 8),
        TrText(note, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600))),
      ],
      if (_orders.hasMore) ...[
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                context.trf('Based on the {count} orders loaded so far.', {'count': orders.length}),
                style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
              ),
            ),
            if (_orders.isLoadingMore)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: _primaryGreen),
              )
            else
              TextButton(
                onPressed: _loadRemainingPages,
                style: TextButton.styleFrom(foregroundColor: _darkGreen),
                child: const TrText('Load more'),
              ),
          ],
        ),
      ],
    ];
  }
}

/// How the report counts, always shown under the month's sales.
class _RuleNote extends StatelessWidget {
  const _RuleNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.pale(Colors.grey.shade100), borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 16, color: AppColors.ink(Colors.grey.shade600)),
          const SizedBox(width: 8),
          Expanded(
            child: TrText(
              'Delivered or paid orders count as sales. Cancelled orders are left out, and other '
              'orders are under Pending. An order counts in the month of its delivery date, or '
              'the day it was placed if it has no delivery date.',
              style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700), height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}

/// White rounded card used by every section.
class _Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? border;

  const _Panel({required this.child, this.padding = const EdgeInsets.all(16), this.border});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border ?? Colors.grey.shade200),
      ),
      child: child,
    );
  }
}

/// A label with its value at the right edge. The value gets at most 55% of
/// the row and shrinks to fit, so a large Font Size can't overflow it.
class _ValueRow extends StatelessWidget {
  final Widget label;
  final Widget value;

  const _ValueRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: label),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.55),
            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: value),
          ),
        ],
      ),
    );
  }
}

/// Thin progress-style bar, [value] from 0 to 1.
class _Bar extends StatelessWidget {
  final double value;
  const _Bar({required this.value});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: 6,
        color: _primaryGreen,
        backgroundColor: AppColors.pale(_lightGreenBg),
      ),
    );
  }
}

/// Year arrows and a 3 x 4 grid of months. Months after [last] or before
/// [first] can't be picked; months with sales get a green dot.
class _MonthPickerDialog extends StatefulWidget {
  final SalesMonth selected;
  final SalesMonth first;
  final SalesMonth last;
  final Set<SalesMonth> withSales;

  const _MonthPickerDialog({
    required this.selected,
    required this.first,
    required this.last,
    required this.withSales,
  });

  @override
  State<_MonthPickerDialog> createState() => _MonthPickerDialogState();
}

class _MonthPickerDialogState extends State<_MonthPickerDialog> {
  late int _year = widget.selected.year;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const TrText('Choose a month', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: context.tr('Previous year'),
                color: _darkGreen,
                onPressed: _year > widget.first.year ? () => setState(() => _year--) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: TrText(
                  '$_year',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                tooltip: context.tr('Next year'),
                color: _darkGreen,
                onPressed: _year < widget.last.year ? () => setState(() => _year++) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          for (var row = 0; row < 4; row++)
            Row(
              children: [
                for (var col = 0; col < 3; col++) Expanded(child: _monthCell(SalesMonth(_year, row * 3 + col + 1))),
              ],
            ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const _Dot(color: _primaryGreen),
              const SizedBox(width: 6),
              Flexible(
                child: TrText('Has sales', style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700))),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(foregroundColor: _darkGreen),
          child: const TrText('Cancel'),
        ),
      ],
    );
  }

  Widget _monthCell(SalesMonth m) {
    final enabled = !m.isBefore(widget.first) && !m.isAfter(widget.last);
    final selected = m == widget.selected;
    final hasSales = widget.withSales.contains(m);
    final textColor = selected ? Colors.white : (enabled ? AppColors.text : Colors.grey.shade400);
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Semantics(
        button: true,
        enabled: enabled,
        selected: selected,
        label: hasSales ? '${m.label}, has sales' : m.label,
        excludeSemantics: true,
        child: Material(
          color: selected ? _primaryGreen : (enabled ? _lightGreenBg : Colors.transparent),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: enabled ? () => Navigator.pop(context, m) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: TrText(
                      DateFormat('MMM').format(DateTime(m.year, m.month)),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textColor),
                    ),
                  ),
                  const SizedBox(height: 4),
                  _Dot(color: hasSales ? (selected ? Colors.white : _primaryGreen) : Colors.transparent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  const _Dot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
  }
}
