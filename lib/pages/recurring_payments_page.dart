import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

enum _RecurringPaymentsStatus { loading, ready, empty, error }

class RecurringPaymentsPage extends StatefulWidget {
  const RecurringPaymentsPage({super.key});

  @override
  State<RecurringPaymentsPage> createState() => _RecurringPaymentsPageState();
}

class _RecurringPaymentsPageState extends State<RecurringPaymentsPage> {
  _RecurringPaymentsStatus _status = _RecurringPaymentsStatus.loading;
  List<RecurringPaymentItem> _payments = const [];
  String? _error;
  int _generation = 0;
  String _filter = 'ALL';

  List<RecurringPaymentItem> get _visiblePayments => _filter == 'ALL'
      ? _payments
      : _payments.where((payment) => payment.paymentKind == _filter).toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _status = _RecurringPaymentsStatus.loading;
      _error = null;
    });
    try {
      final payments = await fetchUpcomingPayments(limit: 20);
      if (!mounted || generation != _generation) return;
      setState(() {
        _payments = payments;
        _status = payments.isEmpty
            ? _RecurringPaymentsStatus.empty
            : _RecurringPaymentsStatus.ready;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = '$error';
        _status = _RecurringPaymentsStatus.error;
      });
    }
  }

  Future<void> _addRecurringPayment() async {
    final saved = await Navigator.of(context).pushNamed(
      '/transaction-add',
      arguments: const {'type': 'expense', 'recurring': true},
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _recordPayment(RecurringPaymentItem payment) async {
    final saved = await Navigator.of(context).pushNamed(
      '/transaction-add',
      arguments: {
        'type': 'expense',
        'amount': payment.amount,
        'accountId': payment.sourceAccountId,
        'categoryId': payment.categoryId,
        'paymentMethodId': payment.paymentMethodId,
        'destinationType': payment.paymentKind == 'LOAN_EMI'
            ? 'LIABILITY'
            : payment.destinationType,
        'destinationId': payment.destinationId,
        'description': payment.description,
        'note': payment.note,
        'date': '${payment.dueDate}T09:00:00',
        'recurringTemplateId': int.tryParse(payment.id),
        'recurringDueDate': payment.dueDate,
      },
    );
    if (saved == true && mounted) await _load();
  }

  TextStyle _style(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = AppColors.ink,
  }) => GoogleFonts.dmSans(fontSize: size, fontWeight: weight, color: color);

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Recurring Payments',
      sub: 'Track upcoming payments, automatic entries, and reminders',
      selectedId: 'recurring-payments',
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _load,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 0, 14),
                  sliver: SliverToBoxAdapter(child: _introCard()),
                ),
                ..._content(),
                const SliverToBoxAdapter(child: SizedBox(height: 104)),
              ],
            ),
          ),
          Positioned(
            right: 20,
            bottom: 20,
            child: FloatingActionButton(
              onPressed: _addRecurringPayment,
              tooltip: 'Add recurring payment',
              child: const Icon(Icons.add_rounded),
            ),
          ),
        ],
      ),
    );
  }

  Widget _introCard() => FinCard(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: AppRadii.card,
          ),
          child: const Icon(
            Icons.event_repeat_rounded,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your payment schedule',
                style: _style(15, weight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Payments can be added automatically or shown as reminders when they are due.',
                style: _style(12, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  List<Widget> _content() {
    switch (_status) {
      case _RecurringPaymentsStatus.loading:
        return const [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          ),
        ];
      case _RecurringPaymentsStatus.error:
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: DashboardEmpty(
                icon: Icons.error_outline_rounded,
                title: 'Could not load recurring payments',
                description: _error ?? 'Please try again.',
                actionLabel: 'Try again',
                onAction: _load,
              ),
            ),
          ),
        ];
      case _RecurringPaymentsStatus.empty:
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: DashboardEmpty(
                icon: Icons.event_repeat_outlined,
                title: 'No upcoming recurring payments',
                description: 'Add a recurring payment or schedule a loan EMI to keep its next due date in view.',
                actionLabel: 'Add recurring payment',
                onAction: _addRecurringPayment,
              ),
            ),
          ),
        ];
      case _RecurringPaymentsStatus.ready:
        final visiblePayments = _visiblePayments;
        return [
          SliverToBoxAdapter(child: _filterBar()),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          if (visiblePayments.isEmpty)
            SliverToBoxAdapter(
              child: FinCard(
                child: Text(
                  'No upcoming payments match this filter.',
                  style: _style(13, color: AppColors.muted),
                ),
              ),
            )
          else
            SliverList.separated(
              itemCount: visiblePayments.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) =>
                  _paymentCard(visiblePayments[index]),
            ),
        ];
    }
  }

  Widget _filterBar() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children:
        const [
          ('ALL', 'All'),
          ('LOAN_EMI', 'Loan EMIs'),
          ('RECURRING_PAYMENT', 'Bills & subscriptions'),
        ].map((option) {
          final selected = _filter == option.$1;
          return ChoiceChip(
            label: Text(option.$2),
            selected: selected,
            labelStyle: _style(
              12,
              weight: FontWeight.w700,
              color: selected ? Colors.white : AppColors.ink,
            ),
            onSelected: (_) => setState(() => _filter = option.$1),
          );
        }).toList(),
  );

  Widget _paymentCard(RecurringPaymentItem payment) {
    final urgent = payment.daysUntilDue <= 7;
    final mode = payment.createMode.toUpperCase() == 'REMINDER'
        ? 'Reminder'
        : 'Auto create';
    final kind = payment.paymentKind == 'LOAN_EMI'
        ? 'Loan EMI'
        : 'Bill / subscription';
    final loanDetails = [
      payment.lenderName,
      if (payment.remainingInstallments != null)
        '${payment.remainingInstallments} instalment${payment.remainingInstallments == 1 ? '' : 's'} remaining',
      if (payment.outstandingBalance != null)
        '${formatCurrency(payment.outstandingBalance!)} outstanding',
    ].whereType<String>().where((value) => value.isNotEmpty).join(' · ');
    return FinCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadii.card,
                ),
                child: Icon(
                  payment.paymentKind == 'LOAN_EMI'
                      ? Icons.account_balance_outlined
                      : categoryIcon(payment.categoryIcon),
                  size: 21,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            payment.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: _style(14, weight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          formatCurrency(payment.amount),
                          style: _style(14, weight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '$kind · $mode',
                      style: _style(12, color: AppColors.muted),
                    ),
                    if (loanDetails.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        loanDetails,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _style(11.5, color: AppColors.muted),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _statusChip(
                          formatBillDueLabel(payment.daysUntilDue),
                          urgent: urgent,
                        ),
                        Text(
                          _formatDate(payment.dueDate),
                          style: _style(12, color: AppColors.bodyText),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (payment.createMode.toUpperCase() == 'REMINDER') ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () => _recordPayment(payment),
              icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
              label: const Text('Record payment'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(String label, {required bool urgent}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: urgent ? AppColors.dangerSoft : AppColors.primarySoft,
      borderRadius: AppRadii.pill,
    ),
    child: Text(
      label,
      style: _style(
        10.5,
        weight: FontWeight.w700,
        color: urgent ? AppColors.dangerInk : AppColors.primaryStrong,
      ),
    ),
  );

  String _formatDate(String raw) {
    final date = DateTime.tryParse(raw);
    return date == null ? raw : DateFormat('dd MMM yyyy').format(date);
  }
}
