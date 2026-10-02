import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_api.dart';
import '../services/message_sync_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

const _liabilityPaymentCategoryId = 10;

class ImportedTransactionsPage extends StatefulWidget {
  const ImportedTransactionsPage({super.key});

  @override
  State<ImportedTransactionsPage> createState() =>
      _ImportedTransactionsPageState();
}

class _ImportedTransactionsPageState extends State<ImportedTransactionsPage> {
  MessageImportsData? _data;
  bool _loading = true;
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
    final reviewCount = items
        .where(
          (item) => item.status == 'drafted' || item.status == 'needs_review',
        )
        .length;
    final confirmedCount = items
        .where((item) => item.status == 'confirmed')
        .length;
    final ignoredCount = items
        .where((item) => item.status == 'ignored' || item.status == 'discarded')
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
    return AppShell(
      title: 'Imported Transactions',
      sub: 'Review message activity before it enters your records',
      selectedId: 'settings',
      backRoute: '/sms-import-settings',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            FinCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Message imports',
                    style: ink(15, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Every detected transaction stays here until you confirm it. Editing an import updates only its draft.',
                    style: muted(12),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _filterChip('review', 'Needs review', reviewCount),
                      _filterChip('confirmed', 'Confirmed', confirmedCount),
                      _filterChip('ignored', 'Ignored', ignoredCount),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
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
    );
  }

  Widget _filterChip(String value, String label, int count) {
    final selected = _filter == value;
    return ChoiceChip(
      selected: selected,
      selectedColor: AppColors.primary,
      checkmarkColor: Colors.white,
      labelStyle: GoogleFonts.dmSans(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: selected ? Colors.white : AppColors.ink,
      ),
      onSelected: (_) => setState(() => _filter = value),
      label: Text('$label · $count'),
    );
  }

  Widget _importCard(ImportedTransaction item) {
    final extracted = item.extracted;
    final amount = (extracted?['amount'] as num?)?.toDouble();
    final type = extracted?['type']?.toString();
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
                    type == 'income'
                        ? Icons.south_west_rounded
                        : Icons.north_east_rounded,
                    color: type == 'income'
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
                        style: ink(14, weight: FontWeight.w700),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _details(item),
                        style: muted(12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (amount != null)
                  Text(
                    '${type == 'income' ? '+' : '-'}₹${amount.toStringAsFixed(2)}',
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: type == 'income'
                          ? AppColors.success
                          : AppColors.danger,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFFFAFAFC),
                borderRadius: AppRadii.control,
                border: Border.all(color: AppColors.line),
              ),
              child: Text(
                item.excerpt,
                style: muted(12),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (item.status == 'needs_review') ...[
              const SizedBox(height: 10),
              Text(
                'Finora could not safely resolve every field. Edit the details to create a reviewable draft, or ignore this message.',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  color: AppColors.danger,
                ),
              ),
            ],
            if (pending || item.status == 'needs_review') ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: working ? null : () => _ignore(item),
                    child: const Text('Ignore'),
                  ),
                  ...[
                    const SizedBox(width: 4),
                    OutlinedButton(
                      onPressed: working ? null : () => _edit(item),
                      child: const Text('Edit'),
                    ),
                  ],
                  if (pending) ...[
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: working ? null : () => _confirm(item),
                      child: Text(working ? 'Saving…' : 'Confirm'),
                    ),
                  ],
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
      value['category_name'],
      value['payment_method_name'],
      value['date'],
    ].where((part) => part != null && '$part'.isNotEmpty).join(' · ');
  }

  Future<void> _confirm(ImportedTransaction item) async {
    await _run(item.id, () => confirmMessageImport(item.id));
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
    var type = extracted['type']?.toString() == 'income' ? 'income' : 'expense';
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
    var date = _initialImportDate(extracted['date'], item.receivedAt);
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
                      ],
                      onChanged: saving
                          ? null
                          : (value) => setDialogState(() {
                              type = value ?? type;
                              liabilityId = 0;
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
                      decoration: const InputDecoration(
                        labelText: 'Amount',
                        prefixText: '₹ ',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: accountId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Account'),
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
                              formError = null;
                            }),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      key: ValueKey('$type:$categoryId'),
                      initialValue: categoryId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: [
                        const DropdownMenuItem(
                          value: 0,
                          child: Text('Uncategorized'),
                        ),
                        ...categories.map(
                          (category) => DropdownMenuItem(
                            value: category.id,
                            child: Text(
                              category.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: saving
                          ? null
                          : (value) => setDialogState(() {
                              categoryId = value ?? 0;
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
                      decoration: const InputDecoration(
                        labelText: 'Date',
                        suffixIcon: Icon(Icons.calendar_today_outlined),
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
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            color: AppColors.danger,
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
                          if (liabilityCategoryId != 0 &&
                              categoryId == liabilityCategoryId &&
                              liabilityId == 0) {
                            setDialogState(
                              () => formError = 'Choose the liability this payment belongs to.',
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
                              'destination_id': liabilityId == 0
                                  ? null
                                  : liabilityId,
                              'payment_method_id':
                                  accountId == extractedAccountId
                                  ? extracted['payment_method_id']
                                  : null,
                              'note': note.text.trim(),
                              'date': date,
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
              Text(message, textAlign: TextAlign.center, style: muted(12)),
              if (action != null)
                TextButton(onPressed: onAction, child: Text(action)),
            ],
          ),
        ),
      );
}
