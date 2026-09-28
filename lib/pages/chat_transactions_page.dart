import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../services/auth_api.dart';
import '../services/chat_transactions_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';

const int _historyPageSize = 10;
const int _liabilityPaymentCategoryId = 10;

enum _MessageKind { user, assistant, transaction }

class _QuickFlow {
  final ChatQuickOptions options;
  int? categoryId;
  int? liabilityId;
  String? destinationType;
  int? sourceAccountId;
  int? paymentMethodId;
  bool paymentMethodChosen = false;
  int? destinationId;
  DateTime? date;
  String? error;

  _QuickFlow({required this.options});

  String get intent => options.intent;
  bool get isTransfer => intent == 'transfer';
  bool get isLiabilityPayment =>
      intent == 'expense' && categoryId == _liabilityPaymentCategoryId;
}

class _ChatMessage {
  final String id;
  final _MessageKind kind;
  final String text;
  final ChatDraft? draft;
  final String? status;

  const _ChatMessage({
    required this.id,
    required this.kind,
    this.text = '',
    this.draft,
    this.status,
  });

  _ChatMessage copyWith({String? status}) => _ChatMessage(
    id: id,
    kind: kind,
    text: text,
    draft: draft,
    status: status ?? this.status,
  );
}

class ChatTransactionsPage extends StatefulWidget {
  const ChatTransactionsPage({super.key});

  @override
  State<ChatTransactionsPage> createState() => _ChatTransactionsPageState();
}

class _ChatTransactionsPageState extends State<ChatTransactionsPage> {
  final _messageController = TextEditingController();
  final _quickAmountController = TextEditingController();
  final _quickNoteController = TextEditingController();
  final _scrollController = ScrollController();
  final List<_ChatMessage> _messages = [];
  ChatUsage? _usage;
  bool _loading = true;
  bool _sending = false;
  bool _loadingOlder = false;
  bool _hasOlder = false;
  int _historyOffset = 0;
  String? _workingDraftId;
  _QuickFlow? _quickFlow;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _messageController.dispose();
    _quickAmountController.dispose();
    _quickNoteController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    try {
      final items = await getChatHistory(limit: _historyPageSize);
      if (!mounted) return;
      setState(() {
        _messages.addAll(_historyMessages(items.reversed));
        _historyOffset = items.length;
        _hasOlder = items.length == _historyPageSize;
        _loading = false;
      });
      _scrollToBottom(jump: true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _messages.add(
          _ChatMessage(
            id: 'welcome',
            kind: _MessageKind.assistant,
            text: 'Welcome! Describe a transaction and I’ll prepare it for your review. Nothing is saved until you confirm.',
          ),
        );
      });
    }
  }

  Iterable<_ChatMessage> _historyMessages(
    Iterable<ChatHistoryItem> items,
  ) sync* {
    for (final item in items) {
      if (item.status == 'expired') continue;
      if (item.inputText.trim().isNotEmpty) {
        yield _ChatMessage(
          id: '${item.id}-user',
          kind: _MessageKind.user,
          text: item.inputText,
        );
      }
      yield _ChatMessage(
        id: item.id,
        kind: _MessageKind.transaction,
        draft: ChatDraft(
          id: item.id,
          transactions: item.transactions,
          expiresAt: item.expiresAt,
          usage: const ChatUsage(
            enabled: true,
            used: 0,
            limit: 0,
            remaining: 0,
          ),
        ),
        status: item.status,
      );
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasOlder) return;
    setState(() => _loadingOlder = true);
    try {
      final items = await getChatHistory(
        offset: _historyOffset,
        limit: _historyPageSize,
      );
      if (!mounted) return;
      final before = _scrollController.hasClients
          ? _scrollController.position.maxScrollExtent
          : 0.0;
      setState(() {
        _messages.insertAll(0, _historyMessages(items.reversed));
        _historyOffset += items.length;
        _hasOlder = items.length == _historyPageSize;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        final added = _scrollController.position.maxScrollExtent - before;
        _scrollController.jumpTo(added.clamp(0, double.infinity));
      });
    } catch (_) {
      // Keep the conversation usable; scrolling up lets the user retry.
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  void _scrollToBottom({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final bottom = _scrollController.position.maxScrollExtent;
      if (jump) {
        _scrollController.jumpTo(bottom);
      } else {
        _scrollController.animateTo(
          bottom,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _addAssistantError(Object error) {
    final message = error is ApiException
        ? error.message
        : 'Something went wrong. Please try again.';
    setState(() {
      _messages.add(
        _ChatMessage(
          id: 'error-${DateTime.now().microsecondsSinceEpoch}',
          kind: _MessageKind.assistant,
          text: message,
        ),
      );
    });
    _scrollToBottom();
  }

  Future<void> _send() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sending) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _messageController.clear();
    _quickAmountController.clear();
    _quickNoteController.clear();
    setState(() {
      _sending = true;
      _quickFlow = null;
      _messages.add(
        _ChatMessage(
          id: 'user-${DateTime.now().microsecondsSinceEpoch}',
          kind: _MessageKind.user,
          text: text,
        ),
      );
    });
    _scrollToBottom();
    try {
      final draft = await parseChatTransactions(text);
      if (!mounted) return;
      setState(() {
        _usage = draft.usage;
        _messages.add(
          _ChatMessage(
            id: draft.id,
            kind: _MessageKind.transaction,
            draft: draft,
            status: 'pending',
          ),
        );
      });
    } catch (error) {
      if (mounted) _addAssistantError(error);
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToBottom();
      }
    }
  }

  Future<void> _confirm(ChatDraft draft) async {
    if (_workingDraftId != null) return;
    setState(() => _workingDraftId = draft.id);
    try {
      await confirmChatDraft(draft.id);
      if (!mounted) return;
      _setDraftStatus(draft.id, 'confirmed');
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Transaction saved')));
    } catch (error) {
      if (mounted) _addAssistantError(error);
    } finally {
      if (mounted) setState(() => _workingDraftId = null);
    }
  }

  Future<void> _discard(ChatDraft draft) async {
    if (_workingDraftId != null) return;
    setState(() => _workingDraftId = draft.id);
    try {
      await discardChatDraft(draft.id);
      if (!mounted) return;
      _setDraftStatus(draft.id, 'discarded');
    } catch (error) {
      if (mounted) _addAssistantError(error);
    } finally {
      if (mounted) setState(() => _workingDraftId = null);
    }
  }

  void _setDraftStatus(String draftId, String status) {
    setState(() {
      final index = _messages.indexWhere((message) => message.id == draftId);
      if (index >= 0) {
        _messages[index] = _messages[index].copyWith(status: status);
      }
    });
  }

  Future<void> _openQuickAction(
    String intent, {
    bool debtPayment = false,
  }) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _quickFlow = null;
    });
    try {
      final options = await getChatQuickOptions(intent);
      if (!mounted) return;
      setState(() {
        _quickAmountController.clear();
        _quickNoteController.clear();
        _quickFlow = _QuickFlow(options: options)
          ..categoryId = debtPayment ? _liabilityPaymentCategoryId : null;
      });
      _scrollToBottom();
    } catch (error) {
      if (mounted) _addAssistantError(error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _submitQuickFlow() async {
    final flow = _quickFlow;
    if (flow == null || _sending) return;
    final amount = double.tryParse(_quickAmountController.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => flow.error = 'Enter an amount greater than zero.');
      return;
    }
    if (flow.sourceAccountId == null ||
        (!flow.isTransfer && flow.categoryId == null) ||
        (flow.isTransfer && flow.destinationId == null) ||
        (flow.isLiabilityPayment && flow.liabilityId == null) ||
        flow.date == null) {
      setState(() => flow.error = 'Choose each option before continuing.');
      return;
    }

    setState(() {
      flow.error = null;
      _sending = true;
    });
    try {
      final draft = await createChatQuickDraft({
        'intent': flow.intent,
        'amount': amount,
        'source_account_id': flow.sourceAccountId,
        if (flow.isTransfer) 'destination_id': flow.destinationId,
        if (flow.isTransfer) 'destination_type': flow.destinationType,
        if (!flow.isTransfer) 'category_id': flow.categoryId,
        if (flow.isLiabilityPayment) 'destination_id': flow.liabilityId,
        if (flow.isLiabilityPayment) 'destination_type': 'LIABILITY',
        if (!flow.isTransfer && flow.paymentMethodId != null)
          'payment_method_id': flow.paymentMethodId,
        if (_quickNoteController.text.trim().isNotEmpty)
          'note': _quickNoteController.text.trim(),
        'date': DateFormat('yyyy-MM-dd').format(flow.date!),
      });
      if (!mounted) return;
      setState(() {
        _usage = draft.usage;
        _quickFlow = null;
        _quickAmountController.clear();
        _quickNoteController.clear();
        _messages.addAll([
          _ChatMessage(
            id: '${draft.id}-user',
            kind: _MessageKind.user,
            text: _quickActionSummary(draft),
          ),
          _ChatMessage(
            id: draft.id,
            kind: _MessageKind.transaction,
            draft: draft,
            status: 'pending',
          ),
        ]);
      });
    } catch (error) {
      if (mounted) _addAssistantError(error);
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToBottom();
      }
    }
  }

  String _quickActionSummary(ChatDraft draft) {
    if (draft.transactions.isEmpty) return 'New transaction';
    final item = draft.transactions.first;
    final verb = item.type == 'income'
        ? 'Received'
        : item.type == 'transfer'
        ? 'Transferred'
        : 'Spent';
    return '$verb ${_money.format(item.amount)} · ${item.note}';
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Chat Agent',
      sub: 'Record transactions in your own words',
      selectedId: 'chat-transactions',
      backgroundColor: const Color(0xFFF8F7FC),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Container(
            margin: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _quickActions(),
                Expanded(child: _conversation()),
                _composer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickActions() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      decoration: const BoxDecoration(
        color: Color(0xFFFBFAFF),
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Quick actions',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.fieldLabel,
            ),
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _quickChip('expense', Icons.north_east_rounded, 'Expense'),
              _quickChip('income', Icons.south_west_rounded, 'Income'),
              _quickChip('transfer', Icons.swap_horiz_rounded, 'Transfer'),
              ActionChip(
                onPressed: _sending
                    ? null
                    : () => _openQuickAction('expense', debtPayment: true),
                avatar: const Icon(
                  Icons.receipt_long_rounded,
                  size: 17,
                  color: AppColors.primary,
                ),
                label: const Text('Debt payment'),
                labelStyle: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
                backgroundColor: Colors.white,
                side: const BorderSide(color: AppColors.cardBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickChip(String intent, IconData icon, String label) {
    return ActionChip(
      onPressed: _sending ? null : () => _openQuickAction(intent),
      avatar: Icon(icon, size: 17, color: AppColors.primary),
      label: Text(label),
      labelStyle: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.ink,
      ),
      backgroundColor: Colors.white,
      side: const BorderSide(color: AppColors.cardBorder),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  Widget _conversation() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.pixels <= 24) _loadOlder();
        return false;
      },
      child: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 22),
        children: [
          if (_loadingOlder)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(8),
                child: SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          if (_messages.isEmpty && _quickFlow == null && !_sending) _welcome(),
          ..._messages.map(_message),
          if (_quickFlow != null) _quickConversation(_quickFlow!),
          if (_sending) _thinking(),
        ],
      ),
    );
  }

  Widget _welcome() => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 580),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        'Welcome! Try “Paid ₹450 for groceries from HDFC via UPI today.” You can add multiple entries in one message. Nothing saves until you confirm.',
        style: GoogleFonts.inter(height: 1.45, color: AppColors.bodyText),
      ),
    ),
  );

  List<ChatLiabilityOption> _liabilityPaymentOptions(_QuickFlow flow) =>
      flow.options.liabilities.where((liability) {
        if (liability.isLinkedCardEmi) return false;
        if (liability.liabilityType != 'CREDIT_CARD') return true;
        return liability.currentBalance > 0 ||
            flow.options.liabilities.any(
              (candidate) =>
                  candidate.isLinkedCardEmi &&
                  candidate.linkedAccountId == liability.linkedAccountId,
            );
      }).toList();

  List<ChatLiabilityOption> _linkedCardEmis(
    _QuickFlow flow,
    ChatLiabilityOption card,
  ) => flow.options.liabilities
      .where(
        (liability) =>
            liability.isLinkedCardEmi &&
            liability.linkedAccountId == card.linkedAccountId,
      )
      .toList();

  double _liabilityDue(_QuickFlow flow, ChatLiabilityOption liability) {
    if (liability.liabilityType != 'CREDIT_CARD') {
      return liability.regularPaymentAmount > 0
          ? liability.regularPaymentAmount
          : liability.currentBalance;
    }
    final emiDue = _linkedCardEmis(flow, liability).fold<double>(
      0,
      (sum, emi) =>
          sum +
          emi.currentInstallmentDue.clamp(0, emi.currentBalance).toDouble(),
    );
    return liability.currentBalance + emiDue;
  }

  Widget _quickConversation(_QuickFlow flow) {
    void update(VoidCallback change) {
      setState(change);
      _scrollToBottom();
    }

    final children = <Widget>[
      Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextButton.icon(
            onPressed: () => setState(() => _quickFlow = null),
            icon: const Icon(Icons.close_rounded, size: 16),
            label: const Text('Cancel quick action'),
            style: TextButton.styleFrom(foregroundColor: AppColors.muted),
          ),
        ),
      ),
    ];

    if (flow.isTransfer) {
      children.add(
        _quickPrompt(
          'Where should the money go?',
          'Choose the kind of destination.',
          [
            _quickChoice(
              'Another account',
              Icons.account_balance_outlined,
              () => update(() {
                flow.destinationType = 'ACCOUNT';
                flow.sourceAccountId = null;
                flow.destinationId = null;
                flow.date = null;
              }),
              selected: flow.destinationType == 'ACCOUNT',
            ),
            _quickChoice(
              'A savings goal',
              Icons.flag_outlined,
              () => update(() {
                flow.destinationType = 'GOAL';
                flow.sourceAccountId = null;
                flow.destinationId = null;
                flow.date = null;
              }),
              selected: flow.destinationType == 'GOAL',
            ),
          ],
        ),
      );
      if (flow.destinationType == null) return Column(children: children);
      children.add(
        _quickAnswer(
          flow.destinationType == 'GOAL' ? 'A savings goal' : 'Another account',
        ),
      );
    } else {
      if (!flow.isLiabilityPayment) {
        children.add(
          _quickPrompt(
            flow.intent == 'income'
                ? 'What kind of income was it?'
                : 'What was the expense for?',
            'Pick the closest category.',
            flow.options.categories
                .map(
                  (category) => _quickChoice(
                    category.name,
                    Icons.local_offer_outlined,
                    () => update(() {
                      flow.categoryId = category.id;
                      flow.liabilityId = null;
                      flow.sourceAccountId = null;
                      flow.paymentMethodId = null;
                      flow.paymentMethodChosen = false;
                      flow.date = null;
                    }),
                    selected: flow.categoryId == category.id,
                  ),
                )
                .toList(),
          ),
        );
      }
      if (flow.categoryId == null) return Column(children: children);
      children.add(
        _quickAnswer(
          flow.isLiabilityPayment
              ? 'Debt payment'
              : _optionName(flow.options.categories, flow.categoryId),
        ),
      );

      if (flow.isLiabilityPayment) {
        final liabilityOptions = _liabilityPaymentOptions(flow);
        children.add(
          _quickPrompt(
            'Which liability are you paying?',
            'Choose one debt. Full and partial payments are supported.',
            liabilityOptions
                .map(
                  (liability) => _quickChoice(
                    '${liability.name} · ${_money.format(_liabilityDue(flow, liability))} due',
                    Icons.credit_card_outlined,
                    () => update(() {
                      flow.liabilityId = liability.id;
                      _quickAmountController.text = _amountInputValue(
                        _liabilityDue(flow, liability),
                      );
                      flow.sourceAccountId = null;
                      flow.paymentMethodId = null;
                      flow.paymentMethodChosen = false;
                      flow.date = null;
                    }),
                    selected: flow.liabilityId == liability.id,
                  ),
                )
                .toList(),
          ),
        );
        if (flow.liabilityId == null) return Column(children: children);
        final liability = liabilityOptions.firstWhere(
          (item) => item.id == flow.liabilityId,
        );
        children.add(
          _quickAnswer(
            '${liability.name} · ${_money.format(_liabilityDue(flow, liability))} due',
          ),
        );
      }
    }

    children.add(
      _quickPrompt(
        flow.isLiabilityPayment
            ? 'Which account did you pay from?'
            : flow.intent == 'income'
            ? 'Which account received it?'
            : 'Which account was it from?',
        'Choose one of your accounts.',
        flow.options.accounts
            .where((account) {
              if (!flow.isLiabilityPayment || flow.liabilityId == null) {
                return true;
              }
              final liability = _liabilityPaymentOptions(flow)
                  .firstWhere((item) => item.id == flow.liabilityId);
              return liability.linkedAccountId == null ||
                  account.id != liability.linkedAccountId;
            })
            .map(
              (account) => _quickChoice(
                '${account.name}${account.isDefault ? ' · Default' : ''}',
                Icons.account_balance_wallet_outlined,
                () => update(() {
                  flow.sourceAccountId = account.id;
                  if (flow.destinationId == account.id) {
                    flow.destinationId = null;
                  }
                  flow.paymentMethodId = null;
                  flow.paymentMethodChosen =
                      account.type.toLowerCase() == 'cash';
                  flow.date = null;
                }),
                selected: flow.sourceAccountId == account.id,
              ),
            )
            .toList(),
      ),
    );
    if (flow.sourceAccountId == null) return Column(children: children);
    children.add(
      _quickAnswer(_accountName(flow.options.accounts, flow.sourceAccountId)),
    );

    if (flow.isTransfer) {
      final destinations = flow.destinationType == 'GOAL'
          ? flow.options.goals
          : flow.options.accounts
                .where((account) => account.id != flow.sourceAccountId)
                .toList();
      children.add(
        _quickPrompt(
          flow.destinationType == 'GOAL'
              ? 'Which goal are you contributing to?'
              : 'Which account should receive it?',
          flow.destinationType == 'GOAL'
              ? 'Choose an active savings goal.'
              : 'Choose a different account.',
          destinations
              .map(
                (destination) => _quickChoice(
                  destination.name,
                  flow.destinationType == 'GOAL'
                      ? Icons.flag_outlined
                      : Icons.account_balance_outlined,
                  () => update(() {
                    flow.destinationId = destination.id;
                    flow.date = null;
                  }),
                  selected: flow.destinationId == destination.id,
                ),
              )
              .toList(),
        ),
      );
      if (flow.destinationId == null) return Column(children: children);
      children.add(_quickAnswer(_optionName(destinations, flow.destinationId)));
    } else if (!flow.isLiabilityPayment) {
      final account = _account(flow.options.accounts, flow.sourceAccountId);
      final isCashAccount = account?.type.toLowerCase() == 'cash';
      if (!isCashAccount) {
        children.add(
          _quickPrompt(
            flow.intent == 'income'
                ? 'How was it received?'
                : 'How was it paid?',
            'Use the account default or choose a method.',
            [
              _quickChoice(
                'Use account default',
                Icons.auto_awesome_outlined,
                () => update(() {
                  flow.paymentMethodChosen = true;
                  flow.paymentMethodId = null;
                  flow.date = null;
                }),
                selected:
                    flow.paymentMethodChosen && flow.paymentMethodId == null,
              ),
              ...?account?.paymentMethods.map(
                (method) => _quickChoice(
                  method.name,
                  Icons.payments_outlined,
                  () => update(() {
                    flow.paymentMethodChosen = true;
                    flow.paymentMethodId = method.id;
                    flow.date = null;
                  }),
                  selected: flow.paymentMethodId == method.id,
                ),
              ),
            ],
          ),
        );
        if (!flow.paymentMethodChosen) return Column(children: children);
        children.add(
          _quickAnswer(
            flow.paymentMethodId == null
                ? 'Use account default'
                : _optionName(
                    account?.paymentMethods ?? const [],
                    flow.paymentMethodId,
                  ),
          ),
        );
      }
    }

    final today = DateTime.now();
    final yesterday = today.subtract(const Duration(days: 1));
    children.add(
      _quickPrompt(
        'When did it happen?',
        'Choose a date for this transaction.',
        [
          _quickChoice(
            'Today',
            Icons.today_outlined,
            () => update(() => flow.date = DateTime.now()),
            selected: DateUtils.isSameDay(flow.date, today),
          ),
          _quickChoice(
            'Yesterday',
            Icons.history_rounded,
            () => update(
              () =>
                  flow.date = DateTime.now().subtract(const Duration(days: 1)),
            ),
            selected: DateUtils.isSameDay(flow.date, yesterday),
          ),
          _quickChoice(
            flow.date != null &&
                    !DateUtils.isSameDay(flow.date, today) &&
                    !DateUtils.isSameDay(flow.date, yesterday)
                ? DateFormat('d MMM y').format(flow.date!)
                : 'Another date',
            Icons.calendar_month_outlined,
            () => _pickQuickDate(flow),
            selected:
                flow.date != null &&
                !DateUtils.isSameDay(flow.date, today) &&
                !DateUtils.isSameDay(flow.date, yesterday),
          ),
        ],
      ),
    );
    if (flow.date == null) return Column(children: children);
    children.add(_quickAnswer(DateFormat('d MMM y').format(flow.date!)));
    children.add(_quickDetails(flow));
    return Column(children: children);
  }

  Future<void> _pickQuickDate(_QuickFlow flow) async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (!mounted || date == null || _quickFlow != flow) return;
    setState(() {
      flow.date = date;
    });
    _scrollToBottom();
  }

  ChatAccountOption? _account(List<ChatAccountOption> accounts, int? id) {
    for (final account in accounts) {
      if (account.id == id) return account;
    }
    return null;
  }

  String _accountName(List<ChatAccountOption> accounts, int? id) =>
      _account(accounts, id)?.name ?? 'Account';

  String _optionName(List<ChatOption> options, int? id) {
    for (final option in options) {
      if (option.id == id) return option.name;
    }
    return 'Selected';
  }

  Widget _quickPrompt(String question, String hint, List<Widget> choices) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: const Color(0xFFFAF9FF),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.primary.withValues(alpha: .13)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    size: 15,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        question,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        hint,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: choices),
          ],
        ),
      ),
    );
  }

  Widget _quickChoice(
    String label,
    IconData icon,
    VoidCallback onTap, {
    bool selected = false,
  }) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: selected ? Colors.white : AppColors.primaryStrong,
        backgroundColor: selected ? AppColors.primary : Colors.white,
        side: BorderSide(
          color: selected
              ? AppColors.primary
              : AppColors.primary.withValues(alpha: .22),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _quickAnswer(String text) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      margin: const EdgeInsets.only(left: 44, bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(16),
          topRight: Radius.circular(16),
          bottomLeft: Radius.circular(16),
          bottomRight: Radius.circular(4),
        ),
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    ),
  );

  Widget _quickDetails(_QuickFlow flow) {
    final liability = flow.isLiabilityPayment && flow.liabilityId != null
        ? _liabilityPaymentOptions(flow)
              .where((item) => item.id == flow.liabilityId)
              .firstOrNull
        : null;
    final paymentAmount =
        double.tryParse(_quickAmountController.text.trim()) ?? 0;
    final double cardEmiDue = liability?.liabilityType == 'CREDIT_CARD'
        ? _linkedCardEmis(flow, liability!).fold<double>(
            0,
            (sum, emi) =>
                sum +
                emi.currentInstallmentDue
                    .clamp(0, emi.currentBalance)
                    .toDouble(),
          )
        : 0;
    final double cardPurchases = liability?.liabilityType == 'CREDIT_CARD'
        ? paymentAmount.clamp(0, liability!.currentBalance).toDouble()
        : 0;
    final double cardEmi = liability?.liabilityType == 'CREDIT_CARD'
        ? (paymentAmount - cardPurchases).clamp(0, cardEmiDue).toDouble()
        : 0;
    final double cardCredit = liability?.liabilityType == 'CREDIT_CARD'
        ? (paymentAmount - cardPurchases - cardEmi)
              .clamp(0, double.infinity)
              .toDouble()
        : 0;
    final double estimatedInterest =
        liability == null || liability.liabilityType == 'CREDIT_CARD'
        ? 0
        : (liability.currentBalance * liability.interestRate / 1200)
              .clamp(0, paymentAmount)
              .toDouble();
    final double estimatedPrincipal = liability == null
        ? 0
        : (paymentAmount - estimatedInterest)
              .clamp(0, liability.currentBalance)
              .toDouble();
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: const Color(0xFFFAF9FF),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.primary.withValues(alpha: .16)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              flow.isLiabilityPayment ? 'Record payment' : 'How much was it?',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              flow.isLiabilityPayment
                  ? 'The expected amount is prefilled. Full and partial payments are supported and won’t count as new spending.'
                  : 'Add an optional note, then I’ll prepare it for review.',
              style: GoogleFonts.inter(fontSize: 11, color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _quickAmountController,
              onChanged: (_) {
                if (flow.isLiabilityPayment) setState(() {});
              },
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: flow.isLiabilityPayment ? 'Amount paid' : 'Amount',
                prefixText: '₹ ',
                filled: true,
                fillColor: Colors.white,
              ),
            ),
            if (liability != null) ...[
              const SizedBox(height: 8),
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  title: Text(
                    'Payment breakdown',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    'Optional accounting details',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      color: AppColors.muted,
                    ),
                  ),
                  children: liability.liabilityType == 'CREDIT_CARD'
                      ? [
                          _chatAllocationRow('Card purchases', cardPurchases),
                          _chatAllocationRow('Current EMI dues', cardEmi),
                          if (cardCredit > 0)
                            _chatAllocationRow('Card credit', cardCredit),
                        ]
                      : [
                          _chatAllocationRow(
                            'Estimated principal',
                            estimatedPrincipal,
                          ),
                          _chatAllocationRow(
                            'Estimated interest',
                            estimatedInterest,
                          ),
                        ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _quickNoteController,
              maxLength: 255,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                counterText: '',
                filled: true,
                fillColor: Colors.white,
              ),
            ),
            if (flow.error != null) ...[
              const SizedBox(height: 8),
              Text(
                flow.error!,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: AppColors.errorText,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _sending ? null : _submitQuickFlow,
                icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                label: const Text('Prepare review'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chatAllocationRow(String label, double amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(fontSize: 11, color: AppColors.bodyText),
        ),
        Text(
          _money.format(amount),
          style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );

  Widget _message(_ChatMessage message) {
    if (message.kind == _MessageKind.transaction && message.draft != null) {
      return _draftCard(message);
    }
    final user = message.kind == _MessageKind.user;
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 600),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: user ? AppColors.primary : AppColors.primarySoft,
          borderRadius: BorderRadius.circular(16).copyWith(
            bottomRight: user ? const Radius.circular(4) : null,
            bottomLeft: user ? null : const Radius.circular(4),
          ),
        ),
        child: Text(
          message.text,
          style: GoogleFonts.inter(
            height: 1.4,
            color: user ? Colors.white : AppColors.bodyText,
          ),
        ),
      ),
    );
  }

  Widget _thinking() => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        'Reading your transaction…',
        style: GoogleFonts.inter(color: AppColors.bodyText),
      ),
    ),
  );

  Widget _draftCard(_ChatMessage message) {
    final draft = message.draft!;
    final pending = message.status == 'pending';
    final confirmed = message.status == 'confirmed';
    final working = _workingDraftId == draft.id;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: confirmed
              ? AppColors.success.withValues(alpha: .35)
              : message.status == 'discarded'
              ? AppColors.line
              : AppColors.primary.withValues(alpha: .24),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0C211D35),
            blurRadius: 14,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                confirmed
                    ? Icons.check_circle_rounded
                    : message.status == 'discarded'
                    ? Icons.cancel_outlined
                    : Icons.auto_awesome_rounded,
                size: 19,
                color: confirmed
                    ? AppColors.success
                    : message.status == 'discarded'
                    ? AppColors.muted
                    : AppColors.primary,
              ),
              const SizedBox(width: 8),
              Text(
                confirmed
                    ? 'Saved'
                    : message.status == 'discarded'
                    ? 'Discarded'
                    : 'Review before saving',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...draft.transactions.map(_transactionRow),
          if (pending) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: working ? null : () => _discard(draft),
                  child: const Text('Discard'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: working ? null : () => _confirm(draft),
                  icon: working
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 18),
                  label: Text(working ? 'Saving…' : 'Confirm'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _transactionRow(ParsedChatTransaction item) {
    final income = item.type == 'income';
    final transfer = item.type == 'transfer';
    final color = income
        ? AppColors.success
        : transfer
        ? AppColors.info
        : AppColors.danger;
    final details = [
      item.sourceAccountName,
      if (item.destinationName != null) '→ ${item.destinationName}',
      if (item.categoryName != null) item.categoryName!,
      if (item.paymentMethodName != null) item.paymentMethodName!,
      _formatDate(item.date),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              income
                  ? Icons.south_west_rounded
                  : transfer
                  ? Icons.swap_horiz_rounded
                  : Icons.north_east_rounded,
              size: 18,
              color: color,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.note,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  details,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    height: 1.35,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${income
                ? '+'
                : item.type == 'expense'
                ? '−'
                : ''}${_money.format(item.amount)}',
            style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: color),
          ),
        ],
      ),
    );
  }

  Widget _composer() {
    final exhausted = _usage?.enabled == true && _usage!.remaining <= 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: const BoxDecoration(
        color: Color(0xFFFBFAFF),
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _messageController,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 1000,
                  enabled: !_sending && !exhausted,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: exhausted
                        ? 'AI credits unavailable'
                        : 'Describe your transaction…',
                    counterText: '',
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 13,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: AppColors.fieldBorder,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: AppColors.fieldBorder,
                      ),
                    ),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 9),
              IconButton.filled(
                onPressed: _sending || exhausted ? null : _send,
                tooltip: 'Send',
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  disabledBackgroundColor: AppColors.primarySoft,
                  minimumSize: const Size.square(48),
                ),
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              const Icon(
                Icons.shield_outlined,
                size: 13,
                color: AppColors.muted,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  'Never share OTPs, PINs, passwords, CVVs, or full account numbers.',
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

final _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
);

String _formatDate(String value) {
  final date = DateTime.tryParse(value);
  return date == null ? value : DateFormat('d MMM y').format(date);
}

String _amountInputValue(double amount) => amount == amount.roundToDouble()
    ? amount.toStringAsFixed(0)
    : amount.toStringAsFixed(2);
