import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../utils/haptics.dart';
import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';
import '../widgets/dashboard_widgets.dart';
import 'transaction_view_sheet.dart';

enum AccountSheetAction { none, edit, changed }

const int _pageSize = 20;
const double _loadMoreThreshold = 200;
const String _accountDestinationType = 'ACCOUNT';

/// Account detail sheet: the account header followed by its full activity,
/// newest first, loading the next page as the list is scrolled.
Future<AccountSheetAction> showAccountSheet(
  BuildContext context, {
  required String accountId,
  required Widget header,
}) async {
  final result = await showModalBottomSheet<AccountSheetAction>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.pageBackground,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
    ),
    builder: (_) => _AccountSheet(accountId: accountId, header: header),
  );
  return result ?? AccountSheetAction.none;
}

class _AccountSheet extends StatefulWidget {
  final String accountId;
  final Widget header;

  const _AccountSheet({required this.accountId, required this.header});

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  List<TxnItem> _txns = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  bool _changed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    final generation = reset ? ++_generation : _generation;
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final page = await fetchAccountTransactionPage(
        accountId: widget.accountId,
        limit: _pageSize,
        offset: reset ? 0 : _txns.length,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _txns = reset ? page.items : [..._txns, ...page.items];
        _hasMore = page.hasMore;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        if (reset) _error = '$e';
      });
    }
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.pixels >= metrics.maxScrollExtent - _loadMoreThreshold &&
        _hasMore &&
        !_loading &&
        !_loadingMore &&
        _error == null) {
      setState(() => _loadingMore = true);
      _load().whenComplete(() {
        if (mounted) setState(() => _loadingMore = false);
      });
    }
    return false;
  }

  Future<void> _viewTxn(TxnItem txn) async {
    final action = await showTransactionSheet(context, txn: txn);
    if (action == TxnSheetAction.none || !mounted) return;
    _changed = true;
    if (action == TxnSheetAction.deleted) {
      AppHaptics.destructive();
      _messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: const Text('Transaction deleted'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _undoDelete(txn.id),
          ),
        ),
      );
    }
    await _load(reset: true);
  }

  Future<void> _undoDelete(String id) async {
    try {
      await restoreTransaction(id);
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('Transaction restored')),
      );
    } catch (e) {
      _messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text('Undo failed: $e')),
      );
    }
    if (mounted) await _load(reset: true);
  }

  void _close([AccountSheetAction? action]) {
    Navigator.of(context).pop(
      action ??
          (_changed ? AccountSheetAction.changed : AccountSheetAction.none),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (context, scrollController) => ScaffoldMessenger(
          key: _messengerKey,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: CustomScrollView(
                controller: scrollController,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    sliver: SliverToBoxAdapter(child: _buildHeader()),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        'Recent transactions',
                        style: ink(
                          AppTextSizes.bodyLarge,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  ..._buildList(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return FinCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.header,
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _close(AccountSheetAction.edit),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit account'),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildList() {
    if (_loading && _txns.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
      ];
    }
    if (_error != null) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 18),
            child: Column(
              children: [
                Text(
                  'Could not load transactions',
                  style: ink(AppTextSizes.body, weight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: muted(AppTextSizes.small),
                ),
                TextButton(
                  onPressed: () => _load(reset: true),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    if (_txns.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(
                'No transactions yet',
                style: muted(AppTextSizes.label),
              ),
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        sliver: SliverList.builder(
          itemCount: _txns.length,
          itemBuilder: (_, i) => _txnRow(_txns[i], showDivider: i > 0),
        ),
      ),
      SliverToBoxAdapter(child: _buildMoreIndicator()),
    ];
  }

  Widget _buildMoreIndicator() {
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            'You\'re all caught up',
            style: muted(AppTextSizes.small),
          ),
        ),
      );
    }
    if (!_loadingMore) return const SizedBox(height: 20);
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }

  /// Signs the amount from this account's point of view, so a transfer into
  /// the account reads as money in and a transfer out as money out.
  Widget _txnRow(TxnItem txn, {required bool showDivider}) {
    final incoming =
        txn.type == 'income' ||
        (txn.destinationType.toUpperCase() == _accountDestinationType &&
            txn.destinationId == widget.accountId);
    final outgoing = !incoming && txn.sourceAccountId == widget.accountId;
    final color = incoming
        ? AppColors.successInk
        : outgoing
        ? AppColors.dangerInk
        : AppColors.primary;
    final prefix = incoming
        ? '+'
        : outgoing
        ? '−'
        : '';
    final icon = txn.type == 'transfer'
        ? Icons.swap_horiz
        : incoming
        ? Icons.south_west
        : Icons.north_east;
    final category = txn.categoryName.trim();
    final subtitle = [
      formatDateTime(txn.date),
      if (category.isNotEmpty && category.toUpperCase() != 'N/A') category,
    ].join('  ·  ');
    return InkWell(
      onTap: () => _viewTxn(txn),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: showDivider
              ? const Border(top: BorderSide(color: AppColors.line))
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: AppRadii.card,
              ),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txn.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ink(AppTextSizes.body, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted(AppTextSizes.small),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '$prefix${formatCurrency(txn.amount)}',
              style: GoogleFonts.dmSans(
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
