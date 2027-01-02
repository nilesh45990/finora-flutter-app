import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';
import '../widgets/dashboard_widgets.dart';

enum TxnSheetAction { none, edited, deleted }

const kDeleteTransactionMessage =
    'This removes the transaction from your balances and reports. You can undo right after deleting.';

Future<TxnSheetAction> showTransactionSheet(
  BuildContext context, {
  required TxnItem txn,
}) async {
  final result = await showModalBottomSheet<TxnSheetAction>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.pageBackground,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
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
    setState(() {
      _loading = true;
      _error = null;
    });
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
    final saved = await Navigator.of(context)
        .pushNamed('/transaction-edit', arguments: d);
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
        shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
        title: Text(
          'Delete transaction?',
          style: GoogleFonts.dmSans(fontWeight: FontWeight.w600),
        ),
        content: Text(
          kDeleteTransactionMessage,
          style: textStyle(AppTextSizes.label, color: AppColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.dmSans(color: AppColors.muted),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await deleteTransaction(d.id);
      if (!mounted) return;
      // The caller shows the Undo snackbar so it can refresh after a restore.
      Navigator.of(context).pop(TxnSheetAction.deleted);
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
    final destinationType = _resolvedDestinationType(
      detail: _detail,
      fallback: widget.txn.destinationType,
    );
    final isGoalProgress = destinationType == 'GOAL';
    final typeLabel = isGoalProgress
        ? 'Goal progress'
        : widget.txn.type == 'income'
        ? 'Income'
        : widget.txn.type == 'expense'
        ? 'Expense'
        : 'Transfer';
    final icon = isGoalProgress
        ? Icons.flag_outlined
        : widget.txn.type == 'transfer'
        ? Icons.swap_horiz
        : widget.txn.type == 'income'
        ? Icons.south_west
        : Icons.north_east;

    final detailCategory = _detail?.category.trim() ?? '';
    final listCategory = widget.txn.categoryName.trim();
    final transferSubject = switch (destinationType) {
      'GOAL' => 'Goal',
      'LIABILITY' => 'Loan or debt',
      _ => 'Account',
    };
    final categoryLabel = widget.txn.type == 'transfer'
        ? transferSubject
        : detailCategory.isNotEmpty && detailCategory.toUpperCase() != 'N/A'
        ? detailCategory
        : listCategory.isNotEmpty
        ? listCategory
        : 'Uncategorized';

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .86,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: toneSoft(tone),
                    borderRadius: AppRadii.card,
                  ),
                  child: Icon(icon, size: 23, color: toneColor(tone)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.txn.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: textStyle(
                                AppTextSizes.title,
                                weight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          if ((_detail?.isRecurring ?? false) ||
                              widget.txn.isRecurring) ...[
                            const SizedBox(width: 6),
                            Tooltip(
                              message: 'Recurring transaction',
                              child: Semantics(
                                label: 'Recurring transaction',
                                child: const Icon(
                                  Icons.repeat_rounded,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$categoryLabel · $typeLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textStyle(
                          AppTextSizes.small,
                          color: AppColors.muted,
                        ),
                      ),
                      if (_detail?.excludeFromBudget == true) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: AppRadii.pill,
                          ),
                          child: Text(
                            'Excluded from budget',
                            style: textStyle(
                              AppTextSizes.small,
                              weight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  flex: 0,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$prefix${formatCurrency(widget.txn.amount)}',
                      maxLines: 1,
                      style: GoogleFonts.dmSans(
                        fontSize: AppTextSizes.titleLarge,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.3,
                        color: toneColor(tone),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loading)
              const _TransactionLoadingCard()
            else if (_error != null)
              _TransactionErrorCard(error: _error!, onRetry: _load)
            else ...[
              if (_detail!.isHeld) ...[
                Text(
                  'Saved on this device only. Add an account to include it in your balance and cloud sync.',
                  style: textStyle(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
                    color: AppColors.warningInk,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _TransactionDetailsCard(
                detail: _detail!,
                destinationName: widget.txn.destinationName,
                destinationType: destinationType,
              ),
              if (_detail!.description?.trim().isNotEmpty ?? false) ...[
                const SizedBox(height: 12),
                _TransactionDescriptionCard(
                  description: _detail!.description!.trim(),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _edit,
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit transaction'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadii.card,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _TransactionMoreButton(onDelete: _delete),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TransactionMoreButton extends StatelessWidget {
  final VoidCallback onDelete;

  const _TransactionMoreButton({required this.onDelete});

  @override
  Widget build(BuildContext context) => Container(
    width: 48,
    height: 48,
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.fieldBorder),
    ),
    child: PopupMenuButton<String>(
      tooltip: 'More actions',
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.more_horiz_rounded, color: AppColors.fieldLabel),
      onSelected: (value) {
        if (value == 'delete') onDelete();
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              const Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: AppColors.danger,
              ),
              const SizedBox(width: 10),
              Text(
                'Delete transaction',
                style: textStyle(
                  AppTextSizes.label,
                  weight: FontWeight.w600,
                  color: AppColors.dangerInk,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _TransactionDetailsCard extends StatelessWidget {
  final TransactionDetail detail;
  final String destinationName;
  final String destinationType;

  const _TransactionDetailsCard({
    required this.detail,
    required this.destinationName,
    required this.destinationType,
  });

  @override
  Widget build(BuildContext context) {
    final listDestination = destinationName.trim();
    final detailDestination = detail.toAccount?.trim() ?? '';
    final destination = listDestination.isNotEmpty
        ? listDestination
        : detailDestination;
    final account = detail.account.trim();
    final sourceAccount = account.isEmpty ? 'Not set' : account;
    final destinationLabel = switch (destinationType) {
      'GOAL' => 'Goal',
      'LIABILITY' => 'Loan or debt',
      _ => 'Destination account',
    };
    final destinationIcon = switch (destinationType) {
      'GOAL' => Icons.flag_outlined,
      'LIABILITY' => Icons.credit_card_outlined,
      _ => Icons.account_balance_wallet_outlined,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        children: [
          _TransactionMetaRow(
            icon: Icons.calendar_month_outlined,
            label: 'Date',
            value: _formatTransactionDate(detail.date),
          ),
          const Divider(height: 1, color: AppColors.line),
          _TransactionMetaRow(
            icon: Icons.account_balance_outlined,
            label: destination.isEmpty ? 'Account' : 'From account',
            value: sourceAccount,
          ),
          if (destination.isNotEmpty) ...[
            const Divider(height: 1, color: AppColors.line),
            _TransactionMetaRow(
              icon: destinationIcon,
              label: destinationLabel,
              value: destination,
            ),
          ],
        ],
      ),
    );
  }
}

class _TransactionMetaRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _TransactionMetaRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: AppRadii.compact,
          ),
          child: Icon(icon, size: 16, color: AppColors.primary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: textStyle(AppTextSizes.small, color: AppColors.muted),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: textStyle(
                  AppTextSizes.small,
                  weight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _TransactionDescriptionCard extends StatelessWidget {
  final String description;

  const _TransactionDescriptionCard({required this.description});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: AppRadii.compact,
          ),
          child: const Icon(
            Icons.notes_rounded,
            size: 16,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Description',
                style: textStyle(
                  AppTextSizes.small,
                  weight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                description,
                style: GoogleFonts.dmSans(
                  fontSize: AppTextSizes.small,
                  height: 1.45,
                  color: AppColors.bodyText,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _TransactionLoadingCard extends StatelessWidget {
  const _TransactionLoadingCard();

  @override
  Widget build(BuildContext context) => Container(
    height: 112,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: const CircularProgressIndicator(color: AppColors.primary),
  );
}

class _TransactionErrorCard extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;

  const _TransactionErrorCard({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: Column(
      children: [
        const Icon(Icons.error_outline, size: 32, color: AppColors.danger),
        const SizedBox(height: 8),
        Text(
          'Could not load transaction details',
          style: textStyle(
            AppTextSizes.label,
            weight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          error,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: muted(AppTextSizes.small),
        ),
        const SizedBox(height: 10),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}

String _formatTransactionDate(int epoch) {
  if (epoch <= 0) return 'Not set';
  final milliseconds = epoch < 100000000000 ? epoch * 1000 : epoch;
  final date = DateTime.fromMillisecondsSinceEpoch(milliseconds).toLocal();
  return DateFormat('d MMM yyyy, h:mm a').format(date);
}

String _resolvedDestinationType({
  required TransactionDetail? detail,
  required String fallback,
}) {
  for (final value in [
    detail?.destinationType,
    detail?.toAccountType,
    fallback,
  ]) {
    final normalized = value?.trim().toUpperCase() ?? '';
    if (normalized.isNotEmpty) return normalized;
  }
  return 'ACCOUNT';
}
