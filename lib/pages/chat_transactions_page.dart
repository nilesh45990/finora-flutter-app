import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../utils/haptics.dart';
import '../services/ai_consent_api.dart';
import '../services/ai_credits.dart';
import '../services/auth_api.dart';
import '../services/chat_transactions_api.dart';
import '../services/payments_api.dart';
import '../theme/app_colors.dart';
import '../widgets/ai_consent_sheet.dart';
import '../widgets/app_shell.dart';
import '../widgets/chat_account_recovery.dart';
import '../widgets/cloud_feature_gate.dart';

const int _historyPageSize = 10;
const int _liabilityPaymentCategoryId = 10;

const String _preparingText = 'Preparing your review…';
const String _safetyNote =
    'Never share OTPs, PINs, passwords, CVVs, or full account numbers.';

enum _QuickStep {
  amount,
  transferType,
  category,
  liability,
  source,
  destination,
  paymentMethod,
  date,
  details,
}

enum _MessageKind { user, assistant, transaction, recovery }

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

  /// Answered step the user reopened; null follows the normal order.
  _QuickStep? editing;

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
  final ChatAccountRecovery? recovery;
  final String? status;

  const _ChatMessage({
    required this.id,
    required this.kind,
    this.text = '',
    this.draft,
    this.recovery,
    this.status,
  });

  _ChatMessage copyWith({String? status}) => _ChatMessage(
    id: id,
    kind: kind,
    text: text,
    draft: draft,
    recovery: recovery,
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
  final _quickFlowKey = GlobalKey();
  final List<_ChatMessage> _messages = [];
  AiCreditUsage? _usage;
  AiCreditNotice? _creditNotice;
  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasOlder = false;
  String? _busyText;
  int _historyOffset = 0;
  String? _workingDraftId;
  _QuickFlow? _quickFlow;
  List<ChatQuickSuggestion> _suggestions = const [];

  bool get _sending => _busyText != null;

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _loadSuggestions();
    _loadCredits();
    aiCredits.addListener(_refreshCreditNotice);
  }

  @override
  void dispose() {
    aiCredits.removeListener(_refreshCreditNotice);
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

  bool get _isPremium => premiumAccess.value?.active == true;

  Future<void> _refreshCreditNotice() async {
    final usage = aiCredits.value;
    final notice = usage?.enabled == true
        ? usage!.notice(premium: _isPremium)
        : null;
    final seen =
        notice == null || await hasSeenAiCreditNotice(notice.kind, usage!);
    // Ignore this result when a newer balance arrived while storage was read.
    if (!mounted || usage != aiCredits.value) return;
    setState(() => _creditNotice = seen ? null : notice);
  }

  Future<void> _closeCreditNotice() async {
    final notice = _creditNotice;
    final usage = aiCredits.value;
    setState(() => _creditNotice = null);
    if (notice != null && usage != null) {
      await markAiCreditNoticeSeen(notice.kind, usage);
    }
  }

  Future<void> _loadCredits() async {
    try {
      final access = await getAccessSnapshot();
      // A reply that arrived first already carries a newer balance.
      if (mounted) setState(() => _usage ??= access.aiCredits);
    } catch (_) {
      // The balance is optional here because the server checks it on every request.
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
    setState(() => _busyText = _preparingText);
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
        setState(() => _busyText = null);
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
          usage: const AiCreditUsage(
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

  /// Brings the current question into view, starting from its top when it is
  /// taller than the screen.
  void _scrollToQuickFlow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _quickFlowKey.currentContext;
      if (target == null) {
        _scrollToBottom();
        return;
      }
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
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
      _busyText = 'Reading your transaction…';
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
      final recovery = ChatAccountRecovery.fromError(error);
      if (recovery != null) {
        final usage = (error as ApiException).details?['usage'];
        setState(() {
          if (usage is Map<String, dynamic>) {
            _usage = AiCreditUsage.fromJson(usage);
          }
          if (!_messages.any(
            (message) => message.recovery?.id == recovery.id,
          )) {
            _messages.add(
              _ChatMessage(
                id: recovery.id,
                kind: _MessageKind.recovery,
                recovery: recovery,
              ),
            );
          }
        });
        return;
      }
      // A failed request can still use credits, so show the latest balance.
      setState(() => _usage = aiCredits.value ?? _usage);
      // Nothing was sent, so give the message back for another try.
      if (error is ApiException && error.code == aiConsentRequiredCode) {
        _messageController.text = text;
      }
      _addAssistantError(error);
    } finally {
      if (mounted) {
        setState(() => _busyText = null);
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
      _busyText = 'Loading your options…';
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
      if (mounted) setState(() => _busyText = null);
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
      _busyText = _preparingText;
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
        setState(() => _busyText = null);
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
    final isPhone = MediaQuery.sizeOf(context).width <= appPhoneMaxWidth;
    final chat = Column(
      children: [
        Expanded(child: _conversation()),
        if (_quickFlow == null) _composer(),
      ],
    );
    if (!signedIn.value) {
      return const AppShell(
        title: 'Chat Agent',
        sub: 'Record transactions in your own words',
        selectedId: 'chat-transactions',
        body: CloudFeatureGate(
          title: 'Chat Agent needs an account',
          message: 'AI chat runs in the cloud. You can still add expenses manually while offline. Sign in to use this feature.',
          guest: true,
        ),
      );
    }
    return AppShell(
      title: 'Chat Agent',
      sub: 'Record transactions in your own words',
      selectedId: 'chat-transactions',
      backgroundColor: isPhone ? Colors.white : AppColors.surfaceSubtle,
      fullWidthOnPhone: true,
      onInfo: _showChatInfo,
      body: isPhone
          ? chat
          : Center(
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
                  child: chat,
                ),
              ),
            ),
    );
  }

  void _showChatInfo() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Using Chat Agent',
                style: textStyle(
                  AppTextSizes.title,
                  weight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 16),
              _infoRow(
                Icons.chat_bubble_outline_rounded,
                'Describe it in your own words, or tap Expense, Income, Transfer, or Debt payment for step-by-step entry.',
              ),
              _infoRow(
                Icons.fact_check_outlined,
                'Check every draft. Nothing is saved until you confirm.',
              ),
              _infoRow(Icons.shield_outlined, _safetyNote),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoRow(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: AppColors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: textStyle(AppTextSizes.label, color: AppColors.bodyText),
          ),
        ),
      ],
    ),
  );

  Widget _quickActionRow() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          _quickChip(Icons.north_east_rounded, 'Expense', 'expense'),
          _quickChip(Icons.south_west_rounded, 'Income', 'income'),
          _quickChip(Icons.swap_horiz_rounded, 'Transfer', 'transfer'),
          _quickChip(
            Icons.receipt_long_rounded,
            'Debt payment',
            'expense',
            debtPayment: true,
          ),
          ..._suggestionChips(),
        ],
      ),
    );
  }

  List<Widget> _suggestionChips() {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    String dueLabel(String? dueDate) {
      if (dueDate == null || dueDate == today) return 'due today';
      return dueDate.compareTo(today) < 0 ? 'overdue' : 'due tomorrow';
    }

    return [
      for (final suggestion in _suggestions)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ActionChip(
            onPressed: _sending ? null : () => _addSuggestion(suggestion),
            avatar: Icon(
              suggestion.isDue ? Icons.schedule_rounded : Icons.replay_rounded,
              size: 16,
              color: suggestion.isDue ? AppColors.warning : AppColors.primary,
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
    ];
  }

  Widget _quickChip(
    IconData icon,
    String label,
    String intent, {
    bool debtPayment = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        onPressed: _sending
            ? null
            : () => _openQuickAction(intent, debtPayment: debtPayment),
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
      ),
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
          if (_quickFlow != null)
            KeyedSubtree(key: _quickFlowKey, child: _guidedEntry(_quickFlow!)),
          if (_busyText != null) _busyBubble(_busyText!),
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
        'Type what happened, for example: “Paid ₹450 for groceries from HDFC via UPI today.” Or tap an option below to go step by step. Nothing saves until you confirm.\n\n$_safetyNote',
        style: GoogleFonts.dmSans(height: 1.45, color: AppColors.bodyText),
      ),
    ),
  );

  List<ChatLiabilityOption> _liabilityPaymentOptions(_QuickFlow flow) =>
      flow.options.liabilities;

  double _liabilityDue(_QuickFlow flow, ChatLiabilityOption liability) {
    return liability.regularPaymentAmount;
  }

  List<_QuickStep> _quickSteps(_QuickFlow flow) {
    final account = _account(flow.options.accounts, flow.sourceAccountId);
    final isCashAccount = account?.type.toLowerCase() == 'cash';
    return [
      if (!flow.isLiabilityPayment) _QuickStep.amount,
      if (flow.isTransfer) _QuickStep.transferType else _QuickStep.category,
      if (flow.isLiabilityPayment) _QuickStep.liability,
      _QuickStep.source,
      if (flow.isTransfer)
        _QuickStep.destination
      else if (!flow.isLiabilityPayment && !isCashAccount)
        _QuickStep.paymentMethod,
      _QuickStep.date,
    ];
  }

  bool _isAnswered(_QuickFlow flow, _QuickStep step) => switch (step) {
    _QuickStep.amount => flow.amountConfirmed,
    _QuickStep.transferType => flow.destinationType != null,
    _QuickStep.category => flow.categoryId != null,
    _QuickStep.liability => flow.liabilityId != null,
    _QuickStep.source => flow.sourceAccountId != null,
    _QuickStep.destination => flow.destinationId != null,
    _QuickStep.paymentMethod => flow.paymentMethodChosen,
    _QuickStep.date => flow.date != null,
    _QuickStep.details => false,
  };

  String _answerLabel(_QuickFlow flow, _QuickStep step) => switch (step) {
    _QuickStep.amount => _money.format(
      double.tryParse(_quickAmountController.text.trim()) ?? 0,
    ),
    _QuickStep.transferType =>
      flow.destinationType == 'GOAL' ? 'Savings goal' : 'Move money',
    _QuickStep.category =>
      flow.isLiabilityPayment
          ? 'Debt payment'
          : _optionName(flow.options.categories, flow.categoryId),
    _QuickStep.liability => _selectedLiability(flow)?.name ?? 'Debt',
    _QuickStep.source => _accountName(
      flow.options.accounts,
      flow.sourceAccountId,
    ),
    _QuickStep.destination =>
      '→ ${_optionName(_destinationOptions(flow), flow.destinationId)}',
    _QuickStep.paymentMethod =>
      flow.paymentMethodId == null
          ? 'Default method'
          : _optionName(
              _account(
                    flow.options.accounts,
                    flow.sourceAccountId,
                  )?.paymentMethods ??
                  const [],
              flow.paymentMethodId,
            ),
    _QuickStep.date => DateFormat('d MMM y').format(flow.date!),
    _QuickStep.details => '',
  };

  ChatLiabilityOption? _selectedLiability(_QuickFlow flow) =>
      _liabilityPaymentOptions(flow)
          .where((item) => item.id == flow.liabilityId)
          .firstOrNull;

  List<ChatOption> _destinationOptions(_QuickFlow flow) =>
      flow.destinationType == 'GOAL'
      ? flow.options.goals
      : flow.options.accounts
            .where((account) => account.id != flow.sourceAccountId)
            .toList();

  /// Applies an answer, then moves on to the next unanswered question.
  void _answerQuickStep(_QuickFlow flow, VoidCallback change) {
    setState(() {
      change();
      flow.error = null;
      flow.editing = null;
    });
    _scrollToQuickFlow();
  }

  void _editQuickStep(_QuickFlow flow, _QuickStep step) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      flow.error = null;
      if (step == _QuickStep.amount) {
        flow.amountConfirmed = false;
        flow.editing = null;
      } else {
        flow.editing = step;
      }
    });
    _scrollToQuickFlow();
  }

  /// Shows earlier answers as chips and only the current question in full.
  Widget _guidedEntry(_QuickFlow flow) {
    final steps = _quickSteps(flow);
    final current =
        flow.editing ??
        steps.where((step) => !_isAnswered(flow, step)).firstOrNull ??
        _QuickStep.details;
    final answered = steps
        .where((step) => step != current && _isAnswered(flow, step))
        .toList();
    final title = flow.isLiabilityPayment
        ? 'New debt payment'
        : 'New ${flow.intent}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: textStyle(
                  AppTextSizes.bodyLarge,
                  weight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
            ),
            TextButton(
              onPressed: _sending
                  ? null
                  : () => setState(() => _quickFlow = null),
              child: const Text('Exit'),
            ),
          ],
        ),
        if (answered.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final step in answered)
                ActionChip(
                  onPressed: _sending ? null : () => _editQuickStep(flow, step),
                  tooltip: 'Change ${_answerLabel(flow, step)}',
                  avatar: const Icon(
                    Icons.edit_outlined,
                    size: 15,
                    color: AppColors.primary,
                  ),
                  label: Text(_answerLabel(flow, step)),
                  labelStyle: textStyle(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
                    color: AppColors.primaryStrong,
                  ),
                  backgroundColor: AppColors.primarySoft,
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
                ),
            ],
          ),
          const SizedBox(height: 4),
        ],
        KeyedSubtree(
          key: ValueKey(current),
          child: _quickQuestion(flow, current),
        ),
      ],
    );
  }

  Widget _quickQuestion(_QuickFlow flow, _QuickStep step) => switch (step) {
    _QuickStep.amount => _quickAmountPrompt(flow),
    _QuickStep.transferType => _quickTransferTypePrompt(flow),
    _QuickStep.category => _quickCategoryPrompt(flow),
    _QuickStep.liability => _quickLiabilityPrompt(flow),
    _QuickStep.source => _quickSourcePrompt(flow),
    _QuickStep.destination => _quickDestinationPrompt(flow),
    _QuickStep.paymentMethod => _quickPaymentMethodPrompt(flow),
    _QuickStep.date => _quickDatePrompt(flow),
    _QuickStep.details => _quickDetails(flow),
  };

  Widget _quickTransferTypePrompt(_QuickFlow flow) {
    Widget choice(String label, IconData icon, String type) => _quickChoice(
      label,
      icon,
      () => _answerQuickStep(flow, () {
        if (flow.destinationType != type) flow.destinationId = null;
        flow.destinationType = type;
      }),
      selected: flow.destinationType == type,
    );

    return _quickPrompt(
      'What would you like to record?',
      'Choose money movement or planning progress.',
      [
        choice(
          'Move money to another account',
          Icons.account_balance_outlined,
          'ACCOUNT',
        ),
        choice('Savings-goal progress', Icons.flag_outlined, 'GOAL'),
      ],
    );
  }

  Widget _quickLiabilityPrompt(_QuickFlow flow) => _quickPrompt(
    'Which loan or debt are you paying?',
    'Choose one debt. Full and partial payments are supported.',
    [
      for (final liability in _liabilityPaymentOptions(flow))
        _quickChoice(
          '${liability.name} · ${_money.format(_liabilityDue(flow, liability))} due',
          Icons.credit_card_outlined,
          () => _answerQuickStep(flow, () {
            flow.liabilityId = liability.id;
            _quickAmountController.text = _amountInputValue(
              _liabilityDue(flow, liability),
            );
            if (liability.linkedAccountId != null &&
                flow.sourceAccountId == liability.linkedAccountId) {
              flow.sourceAccountId = null;
            }
          }),
          selected: flow.liabilityId == liability.id,
        ),
    ],
  );

  Widget _quickSourcePrompt(_QuickFlow flow) {
    final forGoal = flow.isTransfer && flow.destinationType == 'GOAL';
    final linkedAccountId = flow.isLiabilityPayment
        ? _selectedLiability(flow)?.linkedAccountId
        : null;
    return _quickPrompt(
      flow.isLiabilityPayment
          ? 'Which account did you pay from?'
          : flow.intent == 'income'
          ? 'Which account received it?'
          : forGoal
          ? 'Which account is this progress associated with?'
          : 'Which account was it from?',
      forGoal
          ? 'For context only. Its balance will not change.'
          : 'Choose one of your accounts.',
      [
        for (final account in flow.options.accounts)
          if (linkedAccountId == null || account.id != linkedAccountId)
            _quickChoice(
              '${account.name}${account.isDefault ? ' · Default' : ''}',
              Icons.account_balance_wallet_outlined,
              () => _answerQuickStep(flow, () {
                if (flow.sourceAccountId != account.id) {
                  flow.paymentMethodId = null;
                  flow.paymentMethodChosen = false;
                }
                flow.sourceAccountId = account.id;
                if (!forGoal && flow.destinationId == account.id) {
                  flow.destinationId = null;
                }
              }),
              selected: flow.sourceAccountId == account.id,
            ),
      ],
    );
  }

  Widget _quickDestinationPrompt(_QuickFlow flow) {
    final forGoal = flow.destinationType == 'GOAL';
    return _quickPrompt(
      forGoal
          ? 'Which goal do you want to update?'
          : 'Which account should receive it?',
      forGoal
          ? 'Choose an active savings goal. No money will move.'
          : 'Choose a different account.',
      [
        for (final destination in _destinationOptions(flow))
          _quickChoice(
            destination.name,
            forGoal ? Icons.flag_outlined : Icons.account_balance_outlined,
            () => _answerQuickStep(
              flow,
              () => flow.destinationId = destination.id,
            ),
            selected: flow.destinationId == destination.id,
          ),
      ],
    );
  }

  Widget _quickPaymentMethodPrompt(_QuickFlow flow) {
    final account = _account(flow.options.accounts, flow.sourceAccountId);
    Widget choice(String label, IconData icon, int? id) => _quickChoice(
      label,
      icon,
      () => _answerQuickStep(flow, () {
        flow.paymentMethodChosen = true;
        flow.paymentMethodId = id;
      }),
      selected: flow.paymentMethodChosen && flow.paymentMethodId == id,
    );

    return _quickPrompt(
      flow.intent == 'income' ? 'How was it received?' : 'How was it paid?',
      'Use the account default or choose a method.',
      [
        choice('Use account default', Icons.auto_awesome_outlined, null),
        ...?account?.paymentMethods.map(
          (method) => choice(method.name, Icons.payments_outlined, method.id),
        ),
      ],
    );
  }

  Widget _quickDatePrompt(_QuickFlow flow) {
    final today = DateTime.now();
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final isToday = DateUtils.isSameDay(flow.date, today);
    final isYesterday = DateUtils.isSameDay(flow.date, yesterday);
    final isOther = flow.date != null && !isToday && !isYesterday;
    return _quickPrompt(
      'When did it happen?',
      'Choose a date for this transaction.',
      [
        _quickChoice(
          'Today',
          Icons.today_outlined,
          () => _answerQuickStep(flow, () => flow.date = today),
          selected: isToday,
        ),
        _quickChoice(
          'Yesterday',
          Icons.history_rounded,
          () => _answerQuickStep(flow, () => flow.date = yesterday),
          selected: isYesterday,
        ),
        _quickChoice(
          isOther ? DateFormat('d MMM y').format(flow.date!) : 'Another date',
          Icons.calendar_month_outlined,
          () => _pickQuickDate(flow),
          selected: isOther,
        ),
      ],
    );
  }

  Widget _quickAmountPrompt(_QuickFlow flow) {
    void continueFlow() {
      final amount = double.tryParse(_quickAmountController.text.trim());
      if (amount == null || amount <= 0) {
        setState(() => flow.error = 'Enter an amount greater than zero.');
        return;
      }
      FocusManager.instance.primaryFocus?.unfocus();
      _answerQuickStep(flow, () => flow.amountConfirmed = true);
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
            SizedBox(
              width: double.infinity,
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
      initialDate: flow.date ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (!mounted || date == null || _quickFlow != flow) return;
    _answerQuickStep(flow, () => flow.date = date);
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
            if (choices.isEmpty)
              Text(
                'Nothing to choose here yet. Exit and add one first.',
                style: textStyle(AppTextSizes.small, color: AppColors.muted),
              )
            else
              Wrap(spacing: 8, runSpacing: 8, children: choices),
          ],
        ),
      ),
    );
  }

  Widget _quickCategoryPrompt(_QuickFlow flow) {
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
              onChanged: (value) => setState(() {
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
                        () => _answerQuickStep(flow, () {
                          final wasDebtPayment = flow.isLiabilityPayment;
                          flow.categoryId = category.id;
                          flow.categoryQuery = '';
                          if (wasDebtPayment && !flow.isLiabilityPayment) {
                            // The debt's due amount was filled in for them.
                            flow.liabilityId = null;
                            flow.amountConfirmed = false;
                          }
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
                onPressed: () => setState(() => flow.showAllCategories = true),
                icon: const Icon(Icons.expand_more_rounded, size: 18),
                label: Text('See all categories ($hiddenCount more)'),
              ),
            ] else if (query.isEmpty && flow.showAllCategories) ...[
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () => setState(() => flow.showAllCategories = false),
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

  Widget _quickDetails(_QuickFlow flow) {
    final liability = flow.isLiabilityPayment ? _selectedLiability(flow) : null;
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
            SizedBox(
              width: double.infinity,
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
    if (message.kind == _MessageKind.recovery && message.recovery != null) {
      return ChatAccountRecoveryCard(
        key: ValueKey(message.id),
        recovery: message.recovery!,
        onRecovered: (draft) {
          if (!mounted) return;
          setState(() {
            _usage = draft.usage;
            final index = _messages.indexWhere((item) => item.id == message.id);
            if (index >= 0) {
              _messages[index] = _ChatMessage(
                id: draft.id,
                kind: _MessageKind.transaction,
                draft: draft,
                status: 'pending',
              );
            }
          });
          _scrollToBottom();
        },
        onCancel: () {
          setState(() {
            final index = _messages.indexWhere((item) => item.id == message.id);
            if (index >= 0) {
              _messages[index] = _ChatMessage(
                id: message.id,
                kind: _MessageKind.assistant,
                text: 'Transaction recovery cancelled.',
              );
            }
          });
        },
      );
    }
    if (message.kind == _MessageKind.transaction && message.draft != null) {
      return _draftCard(message);
    }
    final user = message.kind == _MessageKind.user;
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 600),
        margin: EdgeInsets.only(
          left: user ? 44 : 0,
          right: user ? 0 : 24,
          bottom: 12,
        ),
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

  Widget _busyBubble(String text) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: AppRadii.card,
      ),
      child: Text(text, style: GoogleFonts.dmSans(color: AppColors.bodyText)),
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
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: working ? null : () => _discard(draft),
                    child: const Text('Discard'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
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

  Widget _creditNoticeCard(AiCreditNotice notice) => Container(
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              Text(
                notice.text,
                style: GoogleFonts.dmSans(
                  fontSize: AppTextSizes.small,
                  height: 1.35,
                  color: AppColors.ink,
                ),
              ),
              if (notice.offerPremium)
                TextButton(
                  onPressed: () => Navigator.of(context).pushNamed('/premium'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    foregroundColor: AppColors.primary,
                  ),
                  child: const Text('See Premium'),
                ),
            ],
          ),
        ),
        IconButton(
          onPressed: _closeCreditNotice,
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded, size: 18),
          color: AppColors.muted,
        ),
      ],
    ),
  );

  Widget _creditBalance(AiCreditUsage usage) {
    // The notice already says when credits return, so do not repeat it here.
    final detail = !usage.isOut
        ? usage.breakdown
        : _creditNotice == null
        ? usage.renewalText(premium: _isPremium)
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          [
            '${usage.remaining.toStringAsFixed(1)} AI credits left',
            ?detail,
          ].join(' · '),
          style: GoogleFonts.dmSans(
            fontSize: AppTextSizes.caption,
            color: AppColors.muted,
          ),
        ),
      ),
    );
  }

  Widget _composer() {
    final exhausted = _usage?.enabled == true && _usage!.isOut;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        color: AppColors.surfaceSubtle,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: Column(
        children: [
          _quickActionRow(),
          const SizedBox(height: 6),
          if (_creditNotice != null) _creditNoticeCard(_creditNotice!),
          if (_usage?.enabled == true) _creditBalance(_usage!),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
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
                          ? 'Not enough AI credits'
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
