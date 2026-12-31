import 'package:flutter/material.dart';

import '../services/auth_api.dart';
import '../services/message_sync_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/category_picker.dart';
import '../widgets/dashboard_widgets.dart';
import '../widgets/search_filter_bar.dart';
import '../constants/branding.dart';

const _liabilityPaymentCategoryId = 10;

class ImportedTransactionsPage extends StatefulWidget {
  const ImportedTransactionsPage({super.key});

  @override
  State<ImportedTransactionsPage> createState() =>
      _ImportedTransactionsPageState();
}

class _ImportedTransactionsPageState extends State<ImportedTransactionsPage> {
  /// Fixed height for the pinned status chip row.
  static const double _filterHeaderHeight = 60;

  MessageImportsData? _data;
  bool _loading = true;
  bool _bulkWorking = false;
  int? _workingId;
  String? _error;
  String _filter = 'review';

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
      final data = await getMessageImports();
      if (mounted) setState(() => _data = data);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'Could not load imported transactions.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _data?.items ?? const <ImportedTransaction>[];
    final serverCounts = _data?.counts;
    final reviewCount =
        serverCounts?.review ??
        items
            .where(
              (item) =>
                  item.status == 'drafted' || item.status == 'needs_review',
            )
            .length;
    final confirmedCount =
        serverCounts?.confirmed ??
        items.where((item) => item.status == 'confirmed').length;
    final ignoredCount =
        serverCounts?.ignored ??
        items
            .where(
              (item) => item.status == 'ignored' || item.status == 'discarded',
            )
            .length;
    final visible = items
        .where(
          (item) => switch (_filter) {
            'confirmed' => item.status == 'confirmed',
            'ignored' => item.status == 'ignored' || item.status == 'discarded',
            _ => item.status == 'drafted' || item.status == 'needs_review',
          },
        )
        .toList();
    final safeBulkItems = visible
        .where((item) => item.safeForBulkConfirmation)
        .toList();
    return AppShell(
      title: 'Imported Transactions',
      sub: 'Review message activity before it enters your records',
      selectedId: 'settings',
      backRoute: '/sms-import-settings',
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: FinCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Message imports',
                      style: ink(
                        AppTextSizes.bodyLarge,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Every detected transaction stays here until you confirm it. Editing an import updates only its draft.',
                      style: muted(AppTextSizes.small),
                    ),
                    if (_filter == 'review' && safeBulkItems.length > 1) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _bulkWorking
                            ? null
                            : () => _confirmSafeImports(safeBulkItems),
                        icon: const Icon(Icons.done_all_rounded),
                        label: Text(
                          _bulkWorking
                              ? 'Confirming…'
                              : 'Confirm ${safeBulkItems.length} safe imports',
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Possible duplicates and low-confidence drafts are always excluded.',
                        style: muted(AppTextSizes.caption),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: PinnedFilterHeaderDelegate(
                height: _filterHeaderHeight,
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _filterChip('review', 'Needs review', reviewCount),
                    _filterChip('confirmed', 'Confirmed', confirmedCount),
                    _filterChip('ignored', 'Ignored', ignoredCount),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.only(top: 8, bottom: 28),
              sliver: SliverList.list(
                children: [
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null)
                    _empty(_error!, action: 'Try again', onAction: _load)
                  else if (visible.isEmpty)
                    _empty(
                      _filter == 'review'
                          ? 'No imported transactions need review.'
                          : 'No transactions in this section.',
                    )
                  else
                    ...visible.map(_importCard),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String value, String label, int count) {
    final selected = _filter == value;
    final chip = ChoiceChip(
      selected: selected,
      selectedColor: AppColors.primary,
      checkmarkColor: Colors.white,
      labelStyle: textStyle(
        AppTextSizes.small,
        weight: FontWeight.w600,
        color: selected ? Colors.white : AppColors.ink,
      ),
      onSelected: (_) => setState(() => _filter = value),
      label: Text('$label · $count'),
    );
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Center(child: chip),
    );
  }

  Widget _metaPill(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: AppRadii.pill,
    ),
    child: Text(
      label,
      style: textStyle(
        AppTextSizes.caption,
        weight: FontWeight.w700,
        color: color,
      ),
    ),
  );

  Widget _importCard(ImportedTransaction item) {
    final extracted = item.extracted;
    final amount = (extracted?['amount'] as num?)?.toDouble();
    final type = extracted?['type']?.toString();
    final isTransfer = type == 'transfer';
    final isRefund = item.eventType == 'refund';
    final pending = item.status == 'drafted';
    final working = _workingId == item.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FinCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: .09),
                    borderRadius: AppRadii.control,
                  ),
                  child: Icon(
                    isTransfer
                        ? Icons.swap_horiz_rounded
                        : type == 'income'
                        ? Icons.south_west_rounded
                        : Icons.north_east_rounded,
                    color: isTransfer
                        ? AppColors.primary
                        : type == 'income'
                        ? AppColors.success
                        : AppColors.danger,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        extracted?['note']?.toString() ?? item.sender,
                        style: ink(AppTextSizes.body, weight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _details(item),
                        style: muted(AppTextSizes.small),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (amount != null)
                  Text(
                    '${isTransfer
                        ? ''
                        : type == 'income'
                        ? '+'
                        : '-'}₹${amount.toStringAsFixed(2)}',
                    style: textStyle(
                      AppTextSizes.body,
                      weight: FontWeight.w700,
                      color: isTransfer
                          ? AppColors.primary
                          : type == 'income'
                          ? AppColors.successInk
                          : AppColors.dangerInk,
                    ),
                  ),
              ],
            ),
            if (isRefund || isTransfer) ...[
              const SizedBox(height: 9),
              Text(
                isRefund
                    ? 'Refund · currently recorded as income'
                    : 'Money movement · not counted as spending or income',
                style: textStyle(
                  AppTextSizes.small,
                  weight: FontWeight.w600,
                  color: isRefund ? AppColors.successInk : AppColors.primary,
                ),
              ),
            ],
            const SizedBox(height: 9),
            Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                _metaPill(
                  '${(item.confidence * 100).round()}% confidence',
                  item.confidence >= .8 ? AppColors.success : AppColors.warning,
                ),
                if (item.paymentChannel != null)
                  _metaPill(item.paymentChannel!, AppColors.primary),
                if (item.categorySource == 'learned')
                  _metaPill('Learned category', AppColors.success),
              ],
            ),
            if (item.possibleDuplicate != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: .10),
                  borderRadius: AppRadii.compact,
                ),
                child: Text(
                  _duplicateMessage(item.possibleDuplicate!),
                  style: textStyle(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
            if (item.reviewReasons.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.warningSoft,
                  borderRadius: AppRadii.compact,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Please verify',
                      style: textStyle(
                        AppTextSizes.small,
                        weight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    for (final reason in item.reviewReasons)
                      Text('• $reason', style: muted(AppTextSizes.small)),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: AppRadii.control,
                border: Border.all(color: AppColors.line),
              ),
              child: Text(
                item.excerpt,
                style: muted(AppTextSizes.small),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (item.status == 'needs_review') ...[
              const SizedBox(height: 10),
              Text(
                '${Branding.productName} could not safely resolve every field. Edit the details to create a reviewable draft, or ignore this message.',
                style: textStyle(
                  AppTextSizes.small,
                  color: AppColors.dangerInk,
                ),
              ),
            ],
            if (pending || item.status == 'needs_review') ...[
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 6,
                runSpacing: 6,
                children: [
                  TextButton(
                    onPressed: working ? null : () => _ignore(item),
                    child: const Text('Ignore'),
                  ),
                  TextButton(
                    onPressed: working ? null : () => _reportIssue(item),
                    child: const Text('Report issue'),
                  ),
                  OutlinedButton(
                    onPressed: working ? null : () => _edit(item),
                    child: const Text('Edit'),
                  ),
                  if (pending && !item.hasCertainDuplicate)
                    FilledButton(
                      onPressed: working ? null : () => _confirm(item),
                      child: Text(working ? 'Saving…' : 'Confirm'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _details(ImportedTransaction item) {
    final value = item.extracted;
    if (value == null) return '${item.sender} · Needs review';
    return [
      value['source_account_name'],
      value['type'] == 'transfer'
          ? value['destination_account_name']
          : value['category_name'],
      value['payment_method_name'],
      value['date'],
    ].where((part) => part != null && '$part'.isNotEmpty).join(' · ');
  }

  Future<void> _confirm(ImportedTransaction item) async {
    if (item.hasCertainDuplicate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This bank reference is already recorded and cannot be imported again.',
          ),
        ),
      );
      return;
    }
    var allowDuplicate = false;
    if (item.possibleDuplicate != null) {
      allowDuplicate = await _confirmPossibleDuplicate(item) ?? false;
      if (!allowDuplicate) return;
    }
    await _run(
      item.id,
      () => confirmMessageImport(item.id, allowDuplicate: allowDuplicate),
    );
  }

  Future<bool?> _confirmPossibleDuplicate(
    ImportedTransaction item,
  ) => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Possible duplicate'),
      content: Text(
        '${_duplicateMessage(item.possibleDuplicate!)}\n\nImport it anyway?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Go back'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Import anyway'),
        ),
      ],
    ),
  );

  String _duplicateMessage(Map<String, dynamic> match) {
    final account = match['account_name']?.toString() ?? 'this account';
    final date = match['date']?.toString() ?? 'a nearby date';
    final note = match['note']?.toString().trim();
    final certain = match['match_kind'] == 'reference';
    final reasons = match['reasons'] is List
        ? (match['reasons'] as List).map((value) => value.toString()).join(', ')
        : '';
    return '${certain ? 'Already recorded' : 'Possible duplicate'} in $account on $date${note == null || note.isEmpty ? '.' : ' · $note.'}${reasons.isEmpty ? '' : ' Match: $reasons.'}';
  }

  Future<void> _confirmSafeImports(List<ImportedTransaction> items) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Confirm ${items.length} imports?'),
        content: const Text(
          'Only complete, high-confidence drafts without duplicate matches are included. The server checks every item again before saving.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirm safe imports'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _bulkWorking = true;
      _error = null;
    });
    try {
      final result = await confirmMessageImportsBatch(
        items.map((item) => item.id).toList(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.skipped.isEmpty
                ? '${result.confirmed.length} imports confirmed.'
                : '${result.confirmed.length} confirmed · ${result.skipped.length} left for review.',
          ),
        ),
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ApiException
                  ? error.message
                  : 'Could not confirm the selected imports.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _bulkWorking = false);
    }
  }

  Future<void> _reportIssue(ImportedTransaction item) async {
    var issueType = 'category';
    final note = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Report parsing issue'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${Branding.productName} sends only this issue type, your optional note, and the existing import ID. The full SMS is not included.',
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: issueType,
                  decoration: const InputDecoration(labelText: 'Problem'),
                  items: const [
                    DropdownMenuItem(
                      value: 'amount',
                      child: Text('Wrong amount'),
                    ),
                    DropdownMenuItem(
                      value: 'type',
                      child: Text('Wrong transaction type'),
                    ),
                    DropdownMenuItem(
                      value: 'account',
                      child: Text('Wrong account'),
                    ),
                    DropdownMenuItem(
                      value: 'category',
                      child: Text('Wrong category'),
                    ),
                    DropdownMenuItem(
                      value: 'merchant',
                      child: Text('Wrong merchant'),
                    ),
                    DropdownMenuItem(
                      value: 'duplicate',
                      child: Text('Duplicate detection'),
                    ),
                    DropdownMenuItem(value: 'other', child: Text('Other')),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => issueType = value ?? issueType),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'What should ${Branding.productName} have understood? (Optional)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Send report'),
            ),
          ],
        ),
      ),
    );
    final reportNote = note.text;
    note.dispose();
    if (submitted != true || !mounted) return;
    await _run(
      item.id,
      () => reportMessageImportFeedback(
        item.id,
        issueType: issueType,
        note: reportNote,
      ),
    );
  }

  Future<void> _ignore(ImportedTransaction item) async {
    await _run(item.id, () => ignoreMessageImport(item.id));
  }

  Future<void> _run(int id, Future<void> Function() operation) async {
    setState(() {
      _workingId = id;
      _error = null;
    });
    try {
      await operation();
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ApiException
                  ? error.message
                  : 'Could not update the import.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _workingId = null);
    }
  }

  Future<void> _edit(ImportedTransaction item) async {
    final extracted = item.extracted ?? <String, dynamic>{};
    final data = _data;
    if (data == null || _workingId != null) return;
    if (data.accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add an account before editing imports.')),
      );
      return;
    }
    final amount = TextEditingController(text: '${extracted['amount'] ?? ''}');
    final note = TextEditingController(
      text: extracted['note']?.toString() ?? '',
    );
    var type = switch (extracted['type']?.toString()) {
      'income' => 'income',
      'transfer' => 'transfer',
      _ => 'expense',
    };
    final extractedAccountId = int.tryParse(
      '${extracted['source_account_id']}',
    );
    var accountId =
        data.accounts.any((account) => account.id == extractedAccountId)
        ? extractedAccountId!
        : data.accounts.first.id;
    final liabilityCategoryId = _liabilityCategoryId(data.categories);
    var categoryId = _initialCategoryId(extracted, type, data.categories);
    var liabilityId =
        type == 'expense' &&
            liabilityCategoryId != 0 &&
            categoryId == liabilityCategoryId
        ? _initialLiabilityId(extracted, item.excerpt, data.liabilities)
        : 0;
    var destinationAccountId = type == 'transfer'
        ? _initialDestinationAccountId(extracted, accountId, data.accounts)
        : 0;
    var date = _initialImportDate(extracted['date'], item.receivedAt);
    var excludeFromBudget = extracted['exclude_from_budget'] == true;
    var saving = false;
    String? formError;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final categories = data.categories
              .where((category) => category.type == type)
              .toList();
          if (categoryId != 0 &&
              !categories.any((category) => category.id == categoryId)) {
            categoryId = 0;
          }
          return PopScope(
            canPop: !saving,
            child: AlertDialog(
              title: const Text('Edit imported transaction'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      decoration: const InputDecoration(labelText: 'Type'),
                      items: const [
                        DropdownMenuItem(
                          value: 'expense',
                          child: Text('Expense'),
                        ),
                        DropdownMenuItem(
                          value: 'income',
                          child: Text('Income'),
                        ),
                        DropdownMenuItem(
                          value: 'transfer',
                          child: Text('Transfer'),
                        ),
                      ],
                      onChanged: saving
                          ? null
                          : (value) => setDialogState(() {
                              type = value ?? type;
                              liabilityId = 0;
                              destinationAccountId = type == 'transfer'
                                  ? _initialDestinationAccountId(
                                      extracted,
                                      accountId,
                                      data.accounts,
                                    )
                                  : 0;
                              categoryId = _initialCategoryId(
                                extracted,
                                type,
                                data.categories,
                              );
                              liabilityId =
                                  type == 'expense' &&
                                      liabilityCategoryId != 0 &&
                                      categoryId == liabilityCategoryId
                                  ? _initialLiabilityId(
                                      extracted,
                                      item.excerpt,
                                      data.liabilities,
                                    )
                                  : 0;
                              formError = null;
                            }),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amount,
                      enabled: !saving,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Amount',
                        prefixText: '₹ ',
                        helperText: _fieldReviewHelp(item, 'amount'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: accountId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Account',
                        helperText: _fieldReviewHelp(item, 'account'),
                      ),
                      items: data.accounts
                          .map(
                            (account) => DropdownMenuItem(
                              value: account.id,
                              child: Text(
                                account.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: saving
                          ? null
                          : (value) => setDialogState(() {
                              accountId = value ?? accountId;
                              if (destinationAccountId == accountId) {
                                destinationAccountId = 0;
                              }
                              formError = null;
                            }),
                    ),
                    const SizedBox(height: 12),
                    if (type == 'transfer') ...[
                      DropdownButtonFormField<int>(
                        key: ValueKey(
                          'destination:$destinationAccountId:$accountId',
                        ),
                        initialValue: destinationAccountId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Destination account',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 0,
                            child: Text('Select an account'),
                          ),
                          ...data.accounts
                              .where((account) => account.id != accountId)
                              .map(
                                (account) => DropdownMenuItem(
                                  value: account.id,
                                  child: Text(
                                    account.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                        ],
                        onChanged: saving
                            ? null
                            : (value) => setDialogState(() {
                                destinationAccountId = value ?? 0;
                                formError = null;
                              }),
                      ),
                      const SizedBox(height: 12),
                    ] else ...[
                      AppCategoryPickerField(
                        key: ValueKey('$type:$categoryId'),
                        value: categoryId == 0 ? '' : '$categoryId',
                        enabled: !saving,
                        includeAll: true,
                        allLabel: 'Uncategorized',
                        allSubtitle: 'Save without assigning a category',
                        categories: [
                          for (final category in categories)
                            AppCategoryOption(
                              id: '${category.id}',
                              name: category.name,
                              type: category.type,
                              icon: Icons.category_outlined,
                            ),
                        ],
                        onChanged: (value) => setDialogState(() {
                          categoryId = int.tryParse(value ?? '') ?? 0;
                          liabilityId =
                              type == 'expense' &&
                                  liabilityCategoryId != 0 &&
                                  categoryId == liabilityCategoryId
                              ? _initialLiabilityId(
                                  extracted,
                                  item.excerpt,
                                  data.liabilities,
                                )
                              : 0;
                          formError = null;
                        }),
                      ),
                      if (_fieldReviewHelp(item, 'category') case final help?)
                        Padding(
                          padding: const EdgeInsets.only(top: 6, left: 12),
                          child: Text(
                            help,
                            style: textStyle(
                              AppTextSizes.small,
                              color: AppColors.warningInk,
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                    ],
                    if (type == 'expense' &&
                        liabilityCategoryId != 0 &&
                        categoryId == liabilityCategoryId) ...[
                      DropdownButtonFormField<int>(
                        key: ValueKey('liability:$liabilityId'),
                        initialValue: liabilityId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Liability',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 0,
                            child: Text('Select a liability'),
                          ),
                          ...data.liabilities.map(
                            (liability) => DropdownMenuItem(
                              value: liability.id,
                              child: Text(
                                liability.accountNumberLastFour == null
                                    ? liability.name
                                    : '${liability.name} · •••• ${liability.accountNumberLastFour}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: saving
                            ? null
                            : (value) => setDialogState(() {
                                liabilityId = value ?? 0;
                                formError = null;
                              }),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: note,
                      enabled: !saving,
                      maxLength: 255,
                      decoration: const InputDecoration(
                        labelText: 'Merchant or note',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: ValueKey(date),
                      initialValue: date,
                      readOnly: true,
                      enabled: !saving,
                      decoration: InputDecoration(
                        labelText: 'Date',
                        helperText: _fieldReviewHelp(item, 'date'),
                        suffixIcon: const Icon(Icons.calendar_today_outlined),
                      ),
                      onTap: () async {
                        final now = DateTime.now();
                        final firstDate = DateTime(2000);
                        final lastDate = now.add(const Duration(days: 1));
                        final parsedDate = DateTime.tryParse(date) ?? now;
                        final initialDate = parsedDate.isBefore(firstDate)
                            ? firstDate
                            : parsedDate.isAfter(lastDate)
                            ? lastDate
                            : parsedDate;
                        final selected = await showDatePicker(
                          context: context,
                          firstDate: firstDate,
                          lastDate: lastDate,
                          initialDate: initialDate,
                        );
                        if (selected != null) {
                          setDialogState(() {
                            date = _dateOnly(selected);
                            formError = null;
                          });
                        }
                      },
                    ),
                    if (type == 'expense' &&
                        !(liabilityCategoryId != 0 &&
                            categoryId == liabilityCategoryId)) ...[
                      const SizedBox(height: 8),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: excludeFromBudget,
                        onChanged: saving
                            ? null
                            : (value) => setDialogState(
                                () => excludeFromBudget = value,
                              ),
                        title: const Text('Exclude from budget spending'),
                        subtitle: const Text(
                          'The account balance and reports still include it.',
                        ),
                      ),
                    ],
                    if (formError != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.danger.withValues(alpha: .08),
                          borderRadius: AppRadii.compact,
                        ),
                        child: Text(
                          formError!,
                          style: textStyle(
                            AppTextSizes.small,
                            color: AppColors.dangerInk,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final parsedAmount = double.tryParse(
                            amount.text.trim().replaceAll(',', ''),
                          );
                          if (parsedAmount == null || parsedAmount <= 0) {
                            setDialogState(
                              () => formError = 'Enter a valid amount.',
                            );
                            return;
                          }
                          if (!data.accounts.any(
                            (account) => account.id == accountId,
                          )) {
                            setDialogState(
                              () => formError = 'Choose a valid account.',
                            );
                            return;
                          }
                          if (type == 'expense' &&
                              liabilityCategoryId != 0 &&
                              categoryId == liabilityCategoryId &&
                              liabilityId == 0) {
                            setDialogState(
                              () => formError = 'Choose the liability this payment belongs to.',
                            );
                            return;
                          }
                          if (type == 'transfer' && destinationAccountId == 0) {
                            setDialogState(
                              () => formError = 'Choose a destination account.',
                            );
                            return;
                          }
                          setDialogState(() {
                            saving = true;
                            formError = null;
                          });
                          if (mounted) {
                            setState(() => _workingId = item.id);
                          }
                          try {
                            await updateMessageImport(item.id, {
                              'amount': parsedAmount,
                              'type': type,
                              'source_account_id': accountId,
                              'category_id': categoryId == 0
                                  ? null
                                  : categoryId,
                              'destination_id': type == 'transfer'
                                  ? destinationAccountId
                                  : liabilityId == 0
                                  ? null
                                  : liabilityId,
                              'payment_method_id':
                                  accountId == extractedAccountId
                                  ? extracted['payment_method_id']
                                  : null,
                              'note': note.text.trim(),
                              'date': date,
                              'exclude_from_budget':
                                  type == 'expense' && excludeFromBudget,
                            });
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext, true);
                            }
                          } catch (error) {
                            if (dialogContext.mounted) {
                              setDialogState(() {
                                saving = false;
                                formError = error is ApiException
                                    ? error.message
                                    : 'Could not save this transaction.';
                              });
                            }
                          } finally {
                            if (mounted) {
                              setState(() => _workingId = null);
                            }
                          }
                        },
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save'),
                ),
              ],
            ),
          );
        },
      ),
    );
    amount.dispose();
    note.dispose();
    if (saved == true && mounted) await _load();
  }

  String _initialImportDate(Object? value, int receivedAt) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed != null) return _dateOnly(parsed);
    return _dateOnly(DateTime.fromMillisecondsSinceEpoch(receivedAt));
  }

  int _initialCategoryId(
    Map<String, dynamic> extracted,
    String type,
    List<MessageImportOption> categories,
  ) {
    final extractedId = int.tryParse('${extracted['category_id']}');
    final matchingType = categories.where((category) => category.type == type);
    if (matchingType.any((category) => category.id == extractedId)) {
      return extractedId!;
    }
    final extractedName = extracted['category_name']?.toString().trim();
    if (extractedName != null && extractedName.isNotEmpty) {
      final normalized = extractedName.toLowerCase();
      for (final category in matchingType) {
        if (category.name.toLowerCase() == normalized) return category.id;
      }
    }
    return 0;
  }

  int _initialDestinationAccountId(
    Map<String, dynamic> extracted,
    int sourceAccountId,
    List<MessageImportOption> accounts,
  ) {
    final extractedId = extracted['destination_type'] == 'ACCOUNT'
        ? int.tryParse('${extracted['destination_id']}')
        : null;
    return accounts.any(
          (account) =>
              account.id == extractedId && account.id != sourceAccountId,
        )
        ? extractedId!
        : 0;
  }

  int _initialLiabilityId(
    Map<String, dynamic> extracted,
    String excerpt,
    List<MessageImportOption> liabilities,
  ) {
    final extractedId = extracted['destination_type'] == 'LIABILITY'
        ? int.tryParse('${extracted['destination_id']}')
        : null;
    if (liabilities.any((liability) => liability.id == extractedId)) {
      return extractedId!;
    }
    final digits = RegExp(r'(?<!\d)(\d{4})(?!\d)')
        .allMatches(excerpt)
        .map((match) => match.group(1))
        .whereType<String>()
        .toSet();
    final matches = liabilities
        .where(
          (liability) =>
              liability.accountNumberLastFour != null &&
              digits.contains(liability.accountNumberLastFour),
        )
        .toList();
    return matches.length == 1 ? matches.single.id : 0;
  }

  int _liabilityCategoryId(List<MessageImportOption> categories) {
    final byId = categories.where(
      (category) =>
          category.id == _liabilityPaymentCategoryId &&
          category.type == 'expense',
    );
    if (byId.isNotEmpty) return byId.first.id;
    final byName = categories.where(
      (category) =>
          category.type == 'expense' &&
          RegExp(
            r'\b(?:debt|loan).*\bpayment\b|\bpayment.*\b(?:debt|loan)\b',
            caseSensitive: false,
          ).hasMatch(category.name),
    );
    return byName.isNotEmpty ? byName.first.id : 0;
  }

  String? _fieldReviewHelp(ImportedTransaction item, String field) {
    final confidence = item.fieldConfidence[field];
    return confidence != null && confidence < .75
        ? 'Low confidence · please verify'
        : null;
  }

  String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  Widget _empty(String message, {String? action, VoidCallback? onAction}) =>
      FinCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 26),
          child: Column(
            children: [
              const Icon(
                Icons.inbox_outlined,
                size: 34,
                color: AppColors.muted,
              ),
              const SizedBox(height: 9),
              Text(
                message,
                textAlign: TextAlign.center,
                style: muted(AppTextSizes.small),
              ),
              if (action != null)
                TextButton(onPressed: onAction, child: Text(action)),
            ],
          ),
        ),
      );
}
