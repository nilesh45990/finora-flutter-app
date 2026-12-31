import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../utils/haptics.dart';
import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';
import '../widgets/search_filter_bar.dart';

enum _RecurringPaymentsStatus { loading, ready, empty, error }

const int _recurringPaymentsPageSize = 20;

class RecurringPaymentsPage extends StatefulWidget {
  const RecurringPaymentsPage({super.key});

  @override
  State<RecurringPaymentsPage> createState() => _RecurringPaymentsPageState();
}

class _RecurringPaymentsPageState extends State<RecurringPaymentsPage> {
  /// Fixed height for the pinned filter chip row (chip plus bottom gap).
  static const double _filterHeaderHeight = 60;

  _RecurringPaymentsStatus _status = _RecurringPaymentsStatus.loading;
  List<RecurringScheduleItem> _payments = const [];
  String? _error;
  int _generation = 0;
  String _filter = 'ALL';
  bool _hasMore = false;
  bool _loadingMore = false;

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
      final page = await fetchRecurringSchedules(
        limit: _recurringPaymentsPageSize,
        kind: _filter == 'ALL' ? null : _filter.toLowerCase(),
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _payments = page.items;
        _hasMore = page.items.length < page.total;
        _status = page.items.isEmpty
            ? _RecurringPaymentsStatus.empty
            : _RecurringPaymentsStatus.ready;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = '$error';
        _hasMore = false;
        _status = _RecurringPaymentsStatus.error;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final page = await fetchRecurringSchedules(
        limit: _recurringPaymentsPageSize,
        offset: _payments.length,
        kind: _filter == 'ALL' ? null : _filter.toLowerCase(),
      );
      if (!mounted) return;
      setState(() {
        _payments = [..._payments, ...page.items];
        _hasMore = _payments.length < page.total;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load more payments: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _addRecurringPayment() async {
    final saved = await Navigator.of(context).pushNamed(
      '/transaction-add',
      arguments: const {'type': 'expense', 'recurring': true},
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _addRecurringIncome() async {
    final saved = await Navigator.of(context).pushNamed(
      '/transaction-add',
      arguments: const {'type': 'income', 'recurring': true},
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _recordPayment(RecurringScheduleItem payment) async {
    final saved = await Navigator.of(context).pushNamed(
      '/transaction-add',
      arguments: {
        'type': payment.type == 'income' ? 'income' : 'expense',
        'amount': payment.amount,
        'accountId': payment.sourceAccountId,
        'categoryId': payment.categoryId,
        'paymentMethodId': payment.paymentMethodId,
        'destinationType': payment.isDebtCommitment
            ? 'LIABILITY'
            : payment.destinationType,
        'destinationId': payment.destinationId,
        'description': payment.description,
        'note': payment.note,
        'date': '${payment.nextRunDate}T09:00:00',
        'recurringTemplateId': int.tryParse(payment.id),
        'recurringDueDate': payment.nextRunDate,
      },
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _runScheduleAction(
    RecurringScheduleItem schedule,
    String action,
  ) async {
    if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete recurring schedule?'),
          content: const Text(
            'Future occurrences will stop. Existing transactions will be kept.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    try {
      if (action == 'delete') {
        await deleteRecurringSchedule(schedule.id);
        AppHaptics.destructive();
      } else {
        await runRecurringScheduleAction(schedule.id, action);
      }
      if (mounted) await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not $action schedule: $error')),
      );
    }
  }

  Future<void> _editSchedule(RecurringScheduleItem schedule) async {
    final amount = TextEditingController(text: '${schedule.amount}');
    final interval = TextEditingController(text: '${schedule.intervalCount}');
    var frequencyId = schedule.recurringFrequencyId;
    var createMode = schedule.createMode;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Edit recurring schedule',
                style: ink(AppTextSizes.title, weight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Amount'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: interval,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Every'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: frequencyId,
                      decoration: const InputDecoration(labelText: 'Frequency'),
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('Day')),
                        DropdownMenuItem(value: 2, child: Text('Week')),
                        DropdownMenuItem(value: 3, child: Text('Month')),
                        DropdownMenuItem(value: 4, child: Text('Year')),
                      ],
                      onChanged: (value) => setSheetState(
                        () => frequencyId = value ?? frequencyId,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: createMode,
                decoration: const InputDecoration(labelText: 'Entry mode'),
                items: const [
                  DropdownMenuItem(
                    value: 'AUTO_CREATE',
                    child: Text('Auto create'),
                  ),
                  DropdownMenuItem(value: 'REMINDER', child: Text('Reminder')),
                ],
                onChanged: (value) =>
                    setSheetState(() => createMode = value ?? createMode),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () async {
                  try {
                    await updateRecurringSchedule(schedule.id, {
                      'amount': double.parse(amount.text),
                      'intervalCount': int.parse(interval.text),
                      'recurringFrequencyId': frequencyId,
                      'createMode': createMode,
                      'reminderEnabled': createMode == 'REMINDER',
                    });
                    if (context.mounted) Navigator.pop(context, true);
                  } catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Could not save schedule: $error'),
                      ),
                    );
                  }
                },
                child: const Text('Save schedule'),
              ),
            ],
          ),
        ),
      ),
    );
    amount.dispose();
    interval.dispose();
    if (saved == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Recurring Schedules',
      sub: 'Manage recurring income, payments, and reminders',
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
                'Your recurring schedule',
                style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Income and payments can be added automatically or shown as reminders when they are due.',
                style: ink(AppTextSizes.small, color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _addRecurringIncome,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Recurring income'),
                  ),
                  FilledButton.icon(
                    onPressed: _addRecurringPayment,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Recurring payment'),
                  ),
                ],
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
                title: 'Could not load recurring schedules',
                description: _error ?? 'Please try again.',
                actionLabel: 'Try again',
                onAction: _load,
              ),
            ),
          ),
        ];
      case _RecurringPaymentsStatus.empty:
        return [
          _pinnedFilterBar(),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: DashboardEmpty(
                icon: Icons.event_repeat_outlined,
                title: 'No recurring schedules',
                description: 'Add recurring income or a recurring payment to make upcoming cash flow dependable.',
                actionLabel: 'Add recurring payment',
                onAction: _addRecurringPayment,
              ),
            ),
          ),
        ];
      case _RecurringPaymentsStatus.ready:
        final visiblePayments = _payments;
        return [
          _pinnedFilterBar(),
          if (visiblePayments.isEmpty)
            SliverToBoxAdapter(
              child: FinCard(
                child: Text(
                  'No upcoming payments match this filter.',
                  style: ink(AppTextSizes.label, color: AppColors.muted),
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
          if (_hasMore)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: OutlinedButton(
                  onPressed: _loadingMore ? null : _loadMore,
                  child: Text(_loadingMore ? 'Loading…' : 'Load more payments'),
                ),
              ),
            ),
        ];
    }
  }

  Widget _pinnedFilterBar() => SliverPersistentHeader(
    pinned: true,
    delegate: PinnedFilterHeaderDelegate(
      height: _filterHeaderHeight,
      padding: const EdgeInsets.only(bottom: 12),
      child: _filterBar(),
    ),
  );

  Widget _filterBar() => ListView(
    scrollDirection: Axis.horizontal,
    children:
        const [
          ('ALL', 'All'),
          ('INCOME', 'Income'),
          ('EXPENSE', 'Bills & subscriptions'),
          ('DEBT', 'Debt commitments'),
        ].map((option) {
          final selected = _filter == option.$1;
          final chip = ChoiceChip(
            label: Text(option.$2),
            selected: selected,
            labelStyle: ink(
              AppTextSizes.small,
              weight: FontWeight.w600,
              color: selected ? Colors.white : AppColors.ink,
            ),
            onSelected: (_) {
              setState(() => _filter = option.$1);
              _load();
            },
          );
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(child: chip),
          );
        }).toList(),
  );

  Widget _paymentCard(RecurringScheduleItem payment) {
    final dueDate = DateTime.tryParse(payment.nextRunDate);
    final daysUntilDue = dueDate == null
        ? 0
        : DateUtils.dateOnly(dueDate)
              .difference(DateUtils.dateOnly(DateTime.now()))
              .inDays;
    final urgent = daysUntilDue <= 7;
    final mode = payment.createMode.toUpperCase() == 'REMINDER'
        ? 'Reminder'
        : 'Auto create';
    final kind = payment.isDebtCommitment
        ? 'Debt commitment'
        : payment.type == 'income'
        ? 'Recurring income'
        : 'Bill / subscription';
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
                  payment.isDebtCommitment
                      ? Icons.account_balance_outlined
                      : payment.type == 'income'
                      ? Icons.trending_up_rounded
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
                            payment.note ??
                                payment.description ??
                                payment.categoryName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: ink(
                              AppTextSizes.body,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          formatCurrency(payment.amount),
                          style: ink(
                            AppTextSizes.body,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '$kind · $mode',
                      style: ink(AppTextSizes.small, color: AppColors.muted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      payment.sourceAccountName,
                      style: ink(AppTextSizes.caption, color: AppColors.muted),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _statusChip(
                          payment.status == 'PAUSED'
                              ? 'Paused'
                              : formatBillDueLabel(daysUntilDue),
                          urgent: urgent,
                        ),
                        Text(
                          _formatDate(payment.nextRunDate),
                          style: ink(
                            AppTextSizes.small,
                            color: AppColors.bodyText,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (payment.createMode.toUpperCase() == 'REMINDER' &&
              payment.status == 'ACTIVE') ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () => _recordPayment(payment),
              icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
              label: Text(
                payment.type == 'income' ? 'Record income' : 'Record payment',
              ),
            ),
          ],
          if (payment.status == 'ACTIVE' || payment.status == 'PAUSED') ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!payment.isDebtCommitment)
                  TextButton(
                    onPressed: () => _editSchedule(payment),
                    child: const Text('Edit'),
                  ),
                TextButton(
                  onPressed: () => _runScheduleAction(
                    payment,
                    payment.status == 'PAUSED' ? 'resume' : 'pause',
                  ),
                  child: Text(payment.status == 'PAUSED' ? 'Resume' : 'Pause'),
                ),
                TextButton(
                  onPressed: () => _runScheduleAction(payment, 'skip'),
                  child: const Text('Skip next'),
                ),
                if (!payment.isDebtCommitment)
                  TextButton(
                    onPressed: () => _runScheduleAction(payment, 'delete'),
                    child: Text(
                      'Delete',
                      style: ink(
                        AppTextSizes.label,
                        color: AppColors.dangerInk,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(String label, {required bool urgent}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: urgent ? AppColors.dangerSoft : AppColors.shellBackground,
      borderRadius: AppRadii.pill,
    ),
    child: Text(
      label,
      style: ink(
        AppTextSizes.caption,
        weight: FontWeight.w600,
        color: urgent ? AppColors.dangerInk : AppColors.muted,
      ),
    ),
  );

  String _formatDate(String raw) {
    final date = DateTime.tryParse(raw);
    return date == null ? raw : DateFormat('dd MMM yyyy').format(date);
  }
}
