import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_api.dart';
import '../services/dashboard_api.dart';
import '../state/period.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

enum _TxnStatus { loading, ready, empty, error }

const int _pageSize = 30;

class TransactionsPage extends StatefulWidget {
  const TransactionsPage({super.key});

  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  _TxnStatus _status = _TxnStatus.loading;
  String? _error;

  List<TxnItem> _txns = const [];
  int _total = 0;
  bool _isLoadingMore = false;
  bool _hasMore = true;

  final _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _load(reset: true);
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      if (!mounted) return;
      setState(() {
        _status = _TxnStatus.loading;
        _error = null;
        _txns = const [];
        _total = 0;
        _hasMore = true;
      });
    }
    try {
      final period = periodStore.value;
      final offset = reset ? 0 : _txns.length;
      if (!reset && offset >= _total) {
        setState(() => _hasMore = false);
        return;
      }
      final result = await fetchTransactions(
        period: period,
        limit: _pageSize,
        offset: offset,
      );
      if (!mounted) return;
      setState(() {
        _status = result.total == 0 ? _TxnStatus.empty : _TxnStatus.ready;
        _error = null;
        if (reset) {
          _txns = result.items;
          _total = result.total;
        } else {
          _txns.addAll(result.items);
        }
        _hasMore = _txns.length < result.total;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = _TxnStatus.error;
        _error = '$e';
      });
    }
  }

  void _onScroll() {
    if (_scrollCtrl.position.pixels >= _scrollCtrl.position.maxScrollExtent - 200 &&
        !_isLoadingMore && _hasMore && _status == _TxnStatus.ready) {
      setState(() => _isLoadingMore = true);
      _load().then((_) => setState(() => _isLoadingMore = false));
    }
  }

  Future<void> _refresh() async {
    await _load(reset: true);
  }

  String _periodLabel() {
    return periodStore.value.label;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<UserProfile>(
      future: getCurrentUserProfile(),
      builder: (context, snapshot) {
        final name = snapshot.data?.name ?? 'there';
        final firstName = name.trim().split(RegExp(r'\s+')).firstOrNull ?? 'there';
        return AppShell(
          title: 'Transactions',
          sub: '$_total transactions · ${_periodLabel()} · Welcome back, $firstName 👋',
          selectedId: 'transactions',
          body: _buildBody(),
        );
      },
    );
  }

  Widget _buildBody() {
    if (_status == _TxnStatus.loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 64),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppColors.primary),
              SizedBox(height: 16),
              Text('Loading transactions…'),
            ],
          ),
        ),
      );
    }

    if (_status == _TxnStatus.error) {
      return FinCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: DashboardEmpty(
          icon: Icons.receipt_long_outlined,
          title: "We couldn't load transactions",
          description: _error ?? 'Something went wrong. Please try again.',
          actionLabel: 'Retry',
          onAction: _refresh,
        ),
      );
    }

    if (_status == _TxnStatus.empty) {
      return FinCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: DashboardEmpty(
          icon: Icons.receipt_long_outlined,
          title: 'No transactions yet',
          description:
              'Add income or expenses in the current period to see them here.',
          actionLabel: 'Add transaction',
          onAction: () {},
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        controller: _scrollCtrl,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        itemCount: _txns.length + (_hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _txns.length) {
            return _buildMoreIndicator();
          }
          return _txnRow(_txns[index], index);
        },
      ),
    );
  }

  Widget _buildMoreIndicator() {
    if (!_hasMore) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 18, height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text('Loading more…', style: muted(12)),
          ],
        ),
      ),
    );
  }

  Widget _txnRow(TxnItem txn, int index) {
    final tone = txn.type == 'income'
        ? 'green'
        : txn.type == 'expense' ? 'red' : 'blue';
    final prefix = txn.type == 'income' ? '+' : txn.type == 'expense' ? '-' : '';
    final typeLabel = txn.type == 'income'
        ? 'Income'
        : txn.type == 'expense'
            ? 'Expense'
            : 'Transfer';
    final icon = txn.type == 'transfer'
        ? Icons.swap_horiz
        : txn.type == 'income'
            ? Icons.south_west
            : Icons.north_east;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 15),
      decoration: BoxDecoration(
        border: index == 0
            ? null
            : const Border(top: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: toneSoft(tone),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, size: 20, color: toneColor(tone)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  txn.title,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                      fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(formatDateTime(txn.date), style: muted(11)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$prefix${formatCurrency(txn.amount)}',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  color: toneColor(tone),
                ),
              ),
              const SizedBox(height: 4),
              Text(typeLabel, style: muted(11)),
            ],
          ),
        ],
      ),
    );
  }
}

