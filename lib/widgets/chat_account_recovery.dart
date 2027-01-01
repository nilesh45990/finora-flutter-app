import 'package:flutter/material.dart';

import '../services/accounts_api.dart';
import '../services/chat_transactions_api.dart';
import '../theme/app_colors.dart';

List<String> _accountTypesForMethod(int methodId) => switch (methodId) {
  5 => const ['cash'],
  2 => const ['credit_card'],
  8 => const ['wallet'],
  4 => const ['bank', 'investment'],
  1 || 3 || 6 || 9 || 10 || 11 || 12 || 13 => const ['bank'],
  _ => const [],
};

String _typeLabel(String type) => switch (type) {
  'credit_card' => 'Credit card',
  'cash' => 'Cash',
  'wallet' => 'Wallet',
  'investment' => 'Investment',
  _ => 'Bank',
};

class ChatAccountRecoveryCard extends StatelessWidget {
  final ChatAccountRecovery recovery;
  final ValueChanged<ChatDraft> onRecovered;
  final VoidCallback onCancel;

  const ChatAccountRecoveryCard({
    super.key,
    required this.recovery,
    required this.onRecovered,
    required this.onCancel,
  });

  Future<void> _open(BuildContext context) async {
    final draft = await showDialog<ChatDraft>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RecoveryDialog(recovery: recovery),
    );
    if (context.mounted && draft != null) onRecovered(draft);
  }

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.primary.withValues(alpha: .24)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Account required',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          'Select or create an account to review this transaction. No additional AI credits are needed.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: () => _open(context),
              child: const Text('Resolve accounts'),
            ),
            TextButton(onPressed: onCancel, child: const Text('Cancel')),
          ],
        ),
      ],
    ),
  );
}

class _RecoveryDialog extends StatefulWidget {
  final ChatAccountRecovery recovery;
  const _RecoveryDialog({required this.recovery});

  @override
  State<_RecoveryDialog> createState() => _RecoveryDialogState();
}

class _RecoveryDialogState extends State<_RecoveryDialog> {
  List<AccountDetail> _accounts = const [];
  final Map<int, int> _selections = {};
  bool _loading = true;
  bool _busy = false;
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
      final accounts = await fetchAccountsForRecovery();
      if (mounted) setState(() => _accounts = accounts);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _create(ChatRecoveryIssue issue) async {
    final account = await showDialog<AccountDetail>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CreateRecoveryAccountDialog(issue: issue),
    );
    if (!mounted || account == null) return;
    final id = int.tryParse(account.id);
    if (id == null || id <= 0) {
      setState(
        () => _error =
            'Could not identify the new account. Reload accounts to continue.',
      );
      return;
    }
    setState(() {
      _accounts = [..._accounts, account];
      _selections[issue.transactionIndex] = id;
      _error = null;
    });
  }

  Future<void> _recover() async {
    if (_busy ||
        widget.recovery.issues.any(
          (issue) => !_selections.containsKey(issue.transactionIndex),
        )) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final draft = await recoverChatTransactions(
        widget.recovery.id,
        _selections,
      );
      if (mounted) Navigator.of(context).pop(draft);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('Resolve accounts'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_loading) const Center(child: CircularProgressIndicator()),
              if (!_loading)
                for (final issue in widget.recovery.issues) ...[
                  Text(
                    '${issue.note} · ₹${issue.amount.toStringAsFixed(2)} · ${issue.paymentMethodName}',
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    key: ValueKey(
                      '${issue.transactionIndex}-${_selections[issue.transactionIndex] ?? 0}',
                    ),
                    initialValue: _selections[issue.transactionIndex],
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Source account',
                    ),
                    items: [
                      for (final account in _accounts)
                        if (_accountTypesForMethod(issue.paymentMethodId)
                            .contains(account.type))
                          DropdownMenuItem(
                            value: int.parse(account.id),
                            child: Text(
                              account.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                            if (value == null) {
                              _selections.remove(issue.transactionIndex);
                            } else {
                              _selections[issue.transactionIndex] = value;
                            }
                          }),
                  ),
                  TextButton.icon(
                    onPressed: _busy ? null : () => _create(issue),
                    icon: const Icon(Icons.add),
                    label: const Text('Create account'),
                  ),
                  const SizedBox(height: 12),
                ],
              if (_error != null) ...[
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                if (!_busy)
                  TextButton(
                    onPressed: _load,
                    child: const Text('Reload accounts'),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              _busy ||
                  _loading ||
                  widget.recovery.issues.any(
                    (issue) => !_selections.containsKey(issue.transactionIndex),
                  )
              ? null
              : _recover,
          child: Text(_busy ? 'Preparing…' : 'Review transaction'),
        ),
      ],
    ),
  );
}

class _CreateRecoveryAccountDialog extends StatefulWidget {
  final ChatRecoveryIssue issue;
  const _CreateRecoveryAccountDialog({required this.issue});

  @override
  State<_CreateRecoveryAccountDialog> createState() =>
      _CreateRecoveryAccountDialogState();
}

class _CreateRecoveryAccountDialogState
    extends State<_CreateRecoveryAccountDialog> {
  late final TextEditingController _name;
  final _balance = TextEditingController();
  final _limit = TextEditingController();
  late String _type;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final types = _accountTypesForMethod(widget.issue.paymentMethodId);
    _type = types.contains(widget.issue.suggestedAccountType)
        ? widget.issue.suggestedAccountType!
        : types.isNotEmpty
        ? types.first
        : 'bank';
    _name = TextEditingController(
      text: widget.issue.suggestedAccountName ?? '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _balance.dispose();
    _limit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final balance = double.tryParse(_balance.text.trim());
    final limit = _limit.text.trim().isEmpty
        ? null
        : double.tryParse(_limit.text.trim());
    if (_name.text.trim().isEmpty ||
        balance == null ||
        !balance.isFinite ||
        (_type == 'credit_card' &&
            (balance < 0 ||
                (_limit.text.trim().isNotEmpty &&
                    (limit == null ||
                        !limit.isFinite ||
                        limit <= 0 ||
                        balance > limit))))) {
      setState(
        () =>
            _error = 'Enter a name and valid opening balance and credit limit.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final account = await createAccount({
        'name': _name.text.trim(),
        'type': _type,
        'balance': _type == 'credit_card' ? -balance.abs() : balance,
        if (_type == 'credit_card') 'manualPayment': true,
        if (_type == 'credit_card' && limit != null) 'credit_limit': limit,
      });
      if (mounted) Navigator.of(context).pop(account);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const Text('Create account'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Account name'),
              maxLength: 100,
            ),
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Account type'),
              items: [
                for (final type in _accountTypesForMethod(
                  widget.issue.paymentMethodId,
                ))
                  DropdownMenuItem(value: type, child: Text(_typeLabel(type))),
              ],
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value != null) setState(() => _type = value);
                    },
            ),
            TextField(
              controller: _balance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: _type == 'credit_card'
                    ? 'Opening outstanding balance'
                    : 'Opening balance',
                helperText: 'Balance before this transaction',
              ),
            ),
            if (_type == 'credit_card')
              TextField(
                controller: _limit,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Credit limit (optional)',
                ),
              ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Creating…' : 'Create account'),
        ),
      ],
    ),
  );
}
