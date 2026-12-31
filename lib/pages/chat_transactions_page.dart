import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../utils/haptics.dart';
import '../services/ai_consent_api.dart';
import '../services/auth_api.dart';
import '../services/chat_transactions_api.dart';
import '../theme/app_colors.dart';
import '../widgets/ai_consent_sheet.dart';
import '../widgets/app_shell.dart';

const int _historyPageSize = 10;
const int _liabilityPaymentCategoryId = 10;

enum _MessageKind { user, assistant, transaction }

class _QuickFlow {
  final ChatQuickOptions options;
  bool amountConfirmed = false;
  bool showAllCategories = false;
  String categoryQuery = '';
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
  bool _guidedMenuOpen = false;
  int _historyOffset = 0;
  String? _workingDraftId;
  _QuickFlow? _quickFlow;
  List<ChatQuickSuggestion> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _loadSuggestions();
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

  Future<void> _loadSuggestions() async {
    try {
      final items = await getChatQuickSuggestions();
      if (mounted) setState(() => _suggestions = items);
    } catch (_) {
      // Suggestions are optional, so chat stays usable when they cannot load.
      if (mounted) setState(() => _suggestions = const []);
    }
  }

  Future<void> _addSuggestion(ChatQuickSuggestion suggestion) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final draft = await createChatQuickDraft({
        'intent': suggestion.type,
        'amount': suggestion.amount,
        'source_account_id': suggestion.sourceAccountId,
        'category_id': suggestion.categoryId,
        'payment_method_id': ?suggestion.paymentMethodId,
        'note': suggestion.note,
        'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        if (suggestion.recurringTemplateId != null &&
            suggestion.recurringDueDate != null) ...{
          'recurring_template_id': suggestion.recurringTemplateId,
          'recurring_due_date': suggestion.recurringDueDate,
        },
      });
      if (!mounted) return;
      setState(() {
        _usage = draft.usage;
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
      _guidedMenuOpen = false;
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
      final draft = await withAiConsent(
        context,
        () => parseChatTransactions(text),
      );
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
      if (!mounted) return;
      // Nothing was sent, so give the message back for another try.
      if (error is ApiException && error.code == aiConsentRequiredCode) {
        _messageController.text = text;
      }
      _addAssistantError(error);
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
      AppHaptics.success();
      _loadSuggestions();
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
        _guidedMenuOpen = false;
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
        _guidedMenuOpen = false;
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
      backgroundColor: AppColors.surfaceSubtle,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Container(
            margin: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: AppRadii.card,
              border: Border.all(color: AppColors.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _entryModeHeader(),
                Expanded(child: _conversation()),
                if (_quickFlow == null) _composer() else _guidedFooter(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _entryModeHeader() {
    final guidedActive = _quickFlow != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      decoration: const BoxDecoration(
        color: AppColors.surfaceSubtle,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadii.control,
                ),
                child: Icon(
                  guidedActive
                      ? Icons.checklist_rounded
                      : Icons.chat_bubble_outline_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      guidedActive
                          ? 'Guided entry in progress'
                          : 'How would you like to add it?',
                      style: textStyle(
                        AppTextSizes.body,
                        weight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      guidedActive
                          ? 'Answer one question at a time. The chat box is hidden until you finish or exit.'
                          : 'Type what happened below, or use guided entry for step-by-step help.',
                      style: GoogleFonts.dmSans(
                        fontSize: AppTextSizes.small,
                        height: 1.35,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (guidedActive)
                TextButton(
                  onPressed: _sending
                      ? null
                      : () => setState(() => _quickFlow = null),
                  child: const Text('Exit'),
                )
              else
                OutlinedButton.icon(
                  onPressed: _sending
                      ? null
                      : () =>
                            setState(() => _guidedMenuOpen = !_guidedMenuOpen),
                  icon: Icon(
                    _guidedMenuOpen
                        ? Icons.expand_less_rounded
                        : Icons.format_list_bulleted_rounded,
                    size: 17,
                  ),
                  label: Text(
                    _guidedMenuOpen ? 'Hide guided entry' : 'Guided entry',
                  ),
                ),
            ],
          ),
          if (!guidedActive && _suggestions.isNotEmpty) ...[
            const SizedBox(height: 12),
            _suggestionRow(),
          ],
          if (_guidedMenuOpen && !guidedActive) ...[
            const SizedBox(height: 12),
            Text(
              'What do you want to record?',
              style: textStyle(
                AppTextSizes.small,
                weight: FontWeight.w600,
                color: AppColors.fieldLabel,
              ),
            ),
            const SizedBox(height: 8),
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
                  labelStyle: textStyle(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: AppColors.cardBorder),
                  shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _guidedFooter() => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
    decoration: const BoxDecoration(
      color: AppColors.surfaceSubtle,
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
    child: Row(
      children: [
        const Icon(Icons.checklist_rounded, size: 17, color: AppColors.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Guided entry is active. Continue with the question above.',
            style: textStyle(AppTextSizes.small, color: AppColors.bodyText),
          ),
        ),
      ],
    ),
  );

  Widget _suggestionRow() {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    String dueLabel(String? dueDate) {
      if (dueDate == null || dueDate == today) return 'due today';
      return dueDate.compareTo(today) < 0 ? 'overdue' : 'due tomorrow';
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final suggestion in _suggestions)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                onPressed: _sending ? null : () => _addSuggestion(suggestion),
                avatar: Icon(
                  suggestion.isDue
                      ? Icons.schedule_rounded
                      : Icons.replay_rounded,
                  size: 16,
                  color: suggestion.isDue
                      ? AppColors.warning
                      : AppColors.primary,
                ),
                label: Text(
                  '${suggestion.label} · ${_money.format(suggestion.amount)} · '
                  '${suggestion.isDue ? dueLabel(suggestion.recurringDueDate) : suggestion.sourceAccountName}',
                ),
                labelStyle: textStyle(
                  AppTextSizes.small,
                  weight: FontWeight.w600,
                  color: AppColors.ink,
                ),
                backgroundColor: suggestion.isDue
                    ? AppColors.warningSoft
                    : Colors.white,
                side: const BorderSide(color: AppColors.cardBorder),
                shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
              ),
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
      labelStyle: textStyle(
        AppTextSizes.small,
        weight: FontWeight.w600,
        color: AppColors.ink,
      ),
      backgroundColor: Colors.white,
      side: const BorderSide(color: AppColors.cardBorder),
      shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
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
        borderRadius: AppRadii.card,
      ),
      child: Text(
        'Type what happened in your own words, for example: “Paid ₹450 for groceries from HDFC via UPI today.” Prefer a form? Choose Guided entry above. Nothing saves until you confirm.',
        style: GoogleFonts.dmSans(height: 1.45, color: AppColors.bodyText),
      ),
    ),
  );

  List<ChatLiabilityOption> _liabilityPaymentOptions(_QuickFlow flow) =>
      flow.options.liabilities;

  double _liabilityDue(_QuickFlow flow, ChatLiabilityOption liability) {
    return liability.regularPaymentAmount;
  }

  Widget _quickConversation(_QuickFlow flow) {
    void update(VoidCallback change) {
      setState(change);
      _scrollToBottom();
    }

    final children = <Widget>[];

    if (!flow.isLiabilityPayment) {
      if (!flow.amountConfirmed) {
        children.add(_quickAmountPrompt(flow, update));
        return Column(children: children);
      }
      children.add(
        _quickEditableAnswer(
          _money.format(double.parse(_quickAmountController.text.trim())),
          'Change amount',
          () => update(() => flow.amountConfirmed = false),
        ),
      );
    }

    if (flow.isTransfer) {
      children.add(
        _quickPrompt(
          'What would you like to record?',
          'Choose money movement or planning progress.',
          [
            _quickChoice(
              'Move money to another account',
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
              'Savings-goal progress',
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
          flow.destinationType == 'GOAL'
              ? 'Savings-goal progress'
              : 'Move money to another account',
        ),
      );
    } else {
      if (!flow.isLiabilityPayment) {
        children.add(_quickCategoryPrompt(flow, update));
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
            'Which loan or debt are you paying?',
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
            : flow.isTransfer && flow.destinationType == 'GOAL'
            ? 'Which account is this progress associated with?'
            : 'Which account was it from?',
        flow.isTransfer && flow.destinationType == 'GOAL'
            ? 'For context only. Its balance will not change.'
            : 'Choose one of your accounts.',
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
              ? 'Which goal do you want to update?'
              : 'Which account should receive it?',
          flow.destinationType == 'GOAL'
              ? 'Choose an active savings goal. No money will move.'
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

  Widget _quickAmountPrompt(
    _QuickFlow flow,
    void Function(VoidCallback) update,
  ) {
    void continueFlow() {
      final amount = double.tryParse(_quickAmountController.text.trim());
      update(() {
        if (amount == null || amount <= 0) {
          flow.error = 'Enter an amount greater than zero.';
          return;
        }
        flow.error = null;
        flow.amountConfirmed = true;
      });
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          borderRadius: AppRadii.card,
          border: Border.all(color: AppColors.primary.withValues(alpha: .13)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'How much was it?',
              style: textStyle(
                AppTextSizes.body,
                weight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Start with the amount. We’ll collect the remaining details next.',
              style: textStyle(AppTextSizes.small, color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _quickAmountController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => continueFlow(),
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
                filled: true,
                fillColor: Colors.white,
              ),
            ),
            if (flow.error != null) ...[
              const SizedBox(height: 8),
              Text(
                flow.error!,
                style: textStyle(
                  AppTextSizes.small,
                  color: AppColors.errorText,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: continueFlow,
                child: const Text('Continue'),
              ),
            ),
          ],
        ),
      ),
    );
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
          color: AppColors.surfaceSubtle,
          borderRadius: AppRadii.card,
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
                        style: textStyle(
                          AppTextSizes.body,
                          weight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        hint,
                        style: textStyle(
                          AppTextSizes.small,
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

  Widget _quickCategoryPrompt(
    _QuickFlow flow,
    void Function(VoidCallback) update,
  ) {
    final query = flow.categoryQuery.trim().toLowerCase();
    final matching = query.isEmpty
        ? flow.options.categories
        : flow.options.categories
              .where((category) => category.name.toLowerCase().contains(query))
              .toList();
    final visible = query.isNotEmpty || flow.showAllCategories
        ? matching
        : matching.take(6).toList();
    final hiddenCount = flow.options.categories.length - visible.length;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          borderRadius: AppRadii.card,
          border: Border.all(color: AppColors.primary.withValues(alpha: .13)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              flow.intent == 'income'
                  ? 'What kind of income was it?'
                  : 'What was the expense for?',
              style: textStyle(
                AppTextSizes.body,
                weight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Search by what it was for, or choose one of the suggested categories.',
              style: textStyle(AppTextSizes.small, color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: flow.categoryQuery,
              onChanged: (value) => update(() {
                flow.categoryQuery = value;
                flow.showAllCategories = false;
              }),
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Search categories, e.g. groceries',
                prefixIcon: Icon(Icons.search_rounded),
                filled: true,
                fillColor: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            if (visible.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: visible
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
              )
            else
              Text(
                'No categories match “${flow.categoryQuery.trim()}”. Try a shorter search.',
                style: textStyle(AppTextSizes.small, color: AppColors.muted),
              ),
            if (query.isEmpty && hiddenCount > 0) ...[
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () => update(() => flow.showAllCategories = true),
                icon: const Icon(Icons.expand_more_rounded, size: 18),
                label: Text('See all categories ($hiddenCount more)'),
              ),
            ] else if (query.isEmpty && flow.showAllCategories) ...[
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () => update(() => flow.showAllCategories = false),
                icon: const Icon(Icons.expand_less_rounded, size: 18),
                label: const Text('Show fewer categories'),
              ),
            ],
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
        shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
        textStyle: textStyle(AppTextSizes.small, weight: FontWeight.w600),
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
          topLeft: AppRadii.cardRadius,
          topRight: AppRadii.cardRadius,
          bottomLeft: AppRadii.cardRadius,
          bottomRight: AppRadii.messageTailRadius,
        ),
      ),
      child: Text(
        text,
        style: textStyle(
          AppTextSizes.small,
          weight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    ),
  );

  Widget _quickEditableAnswer(
    String text,
    String actionLabel,
    VoidCallback onEdit,
  ) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      margin: const EdgeInsets.only(left: 44, bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 7, 7, 7),
      decoration: const BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.only(
          topLeft: AppRadii.cardRadius,
          topRight: AppRadii.cardRadius,
          bottomLeft: AppRadii.cardRadius,
          bottomRight: AppRadii.messageTailRadius,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: textStyle(
              AppTextSizes.small,
              weight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 4),
          TextButton(
            onPressed: onEdit,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    ),
  );

  Widget _quickDetails(_QuickFlow flow) {
    final liability = flow.isLiabilityPayment && flow.liabilityId != null
        ? _liabilityPaymentOptions(flow)
              .where((item) => item.id == flow.liabilityId)
              .firstOrNull
        : null;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          borderRadius: AppRadii.card,
          border: Border.all(color: AppColors.primary.withValues(alpha: .16)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              flow.isLiabilityPayment
                  ? 'Record payment'
                  : 'Add a note and review',
              style: textStyle(
                AppTextSizes.body,
                weight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              flow.isLiabilityPayment
                  ? 'The expected amount is prefilled. Full and partial payments are supported and won’t count as new spending.'
                  : 'Add an optional note, then prepare the transaction for review.',
              style: textStyle(AppTextSizes.small, color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            if (flow.isLiabilityPayment)
              TextField(
                controller: _quickAmountController,
                onChanged: (_) => setState(() {}),
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Amount paid',
                  prefixText: '₹ ',
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),
            if (liability != null) ...[
              const SizedBox(height: 8),
              Text(
                'This will be recorded as one expense in ${liability.name}\'s payment history.',
                style: textStyle(AppTextSizes.small, color: AppColors.muted),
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
                style: textStyle(
                  AppTextSizes.small,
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
          borderRadius: AppRadii.card.copyWith(
            bottomRight: user ? AppRadii.messageTailRadius : null,
            bottomLeft: user ? null : AppRadii.messageTailRadius,
          ),
        ),
        child: Text(
          message.text,
          style: GoogleFonts.dmSans(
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
        borderRadius: AppRadii.card,
      ),
      child: Text(
        'Reading your transaction…',
        style: GoogleFonts.dmSans(color: AppColors.bodyText),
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
        borderRadius: AppRadii.card,
        border: Border.all(
          color: confirmed
              ? AppColors.success.withValues(alpha: .35)
              : message.status == 'discarded'
              ? AppColors.line
              : AppColors.primary.withValues(alpha: .24),
        ),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowSubtle,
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
                style: GoogleFonts.dmSans(
                  fontWeight: FontWeight.w600,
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
        ? AppColors.successInk
        : transfer
        ? AppColors.info
        : AppColors.dangerInk;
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
              borderRadius: AppRadii.control,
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
                  style: GoogleFonts.dmSans(
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  details,
                  style: GoogleFonts.dmSans(
                    fontSize: AppTextSizes.small,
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
            style: GoogleFonts.dmSans(
              fontWeight: FontWeight.w700,
              color: color,
            ),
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
        color: AppColors.surfaceSubtle,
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
                      borderRadius: AppRadii.card,
                      borderSide: const BorderSide(
                        color: AppColors.fieldBorder,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: AppRadii.card,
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
                  style: textStyle(AppTextSizes.small, color: AppColors.muted),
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
