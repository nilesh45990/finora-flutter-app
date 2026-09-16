import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';
import '../widgets/dashboard_widgets.dart';

enum TxnSheetAction { none, edited, deleted }

Future<TxnSheetAction> showTransactionSheet(
  BuildContext context, {
  required TxnItem txn,
}) async {
  final result = await showModalBottomSheet<TxnSheetAction>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => _TransactionSheet(txn: txn),
  );
  return result ?? TxnSheetAction.none;
}

class _TransactionSheet extends StatefulWidget {
  final TxnItem txn;
  const _TransactionSheet({required this.txn});

  @override
  State<_TransactionSheet> createState() => _TransactionSheetState();
}

class _TransactionSheetState extends State<_TransactionSheet> {
  TransactionDetail? _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final detail = await fetchTransaction(widget.txn.id);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _edit() async {
    final d = _detail;
    if (d == null) return;
    final saved = await Navigator.of(context).pushNamed('/transaction-edit', arguments: d);
    if (saved == true && mounted) {
      Navigator.of(context).pop(TxnSheetAction.edited);
    }
  }

  Future<void> _delete() async {
    final d = _detail;
    if (d == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          'Delete transaction?',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700),
        ),
        content: Text(
          'This will permanently remove this transaction. This action cannot be undone.',
          style: GoogleFonts.inter(fontSize: 13, color: AppColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: AppColors.muted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Delete',
              style: GoogleFonts.inter(
                color: AppColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await deleteTransaction(d.id);
      if (!mounted) return;
      Navigator.of(context).pop(TxnSheetAction.deleted);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Transaction deleted')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.txn.type == 'income'
        ? 'green'
        : widget.txn.type == 'expense'
        ? 'red'
        : 'blue';
    final prefix = widget.txn.type == 'income'
        ? '+'
        : widget.txn.type == 'expense'
        ? '-'
        : '';
    final typeLabel = widget.txn.type == 'income'
        ? 'Income'
        : widget.txn.type == 'expense'
        ? 'Expense'
        : 'Transfer';
    final icon = widget.txn.type == 'transfer'
        ? Icons.swap_horiz
        : widget.txn.type == 'income'
        ? Icons.south_west
        : Icons.north_east;

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scrollCtrl) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          ),
          child: ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: toneSoft(tone),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, size: 22, color: toneColor(tone)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.txn.title,
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(typeLabel, style: muted(12)),
                      ],
                    ),
                  ),
                  Text(
                    '$prefix${formatCurrency(widget.txn.amount)}',
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: toneColor(tone),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (_loading) ...[
                const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),
                ),
              ] else if (_error != null) ...[
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 32,
                          color: AppColors.danger,
                        ),
                        const SizedBox(height: 8),
                        Text(_error!, style: muted(13)),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: _load,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                _detailRow(
                  'Date',
                  formatDateTime(
                    DateTime.fromMillisecondsSinceEpoch(_detail!.date)
                        .toIso8601String(),
                  ),
                ),
                _detailRow('Account', _detail!.account),
                _detailRow('Category', _detail!.category),
                if (_detail!.note.isNotEmpty) _detailRow('Note', _detail!.note),
                if (_detail!.description != null &&
                    _detail!.description!.isNotEmpty)
                  _detailRow('Description', _detail!.description!),
                if (_detail!.toAccount != null &&
                    _detail!.toAccount!.isNotEmpty)
                  _detailRow('To', _detail!.toAccount!),
                _detailRow('Created', _detail!.createdAt),
                _detailRow('Updated', _detail!.updatedAt),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _edit,
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: Text(
                          'Edit',
                          style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          side: const BorderSide(color: AppColors.primary),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _delete,
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: Text(
                          'Delete',
                          style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.danger,
                          side: const BorderSide(color: AppColors.danger),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 90, child: Text(label, style: muted(12))),
          Expanded(
            child: Text(
              value,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
