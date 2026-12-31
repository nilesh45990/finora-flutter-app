import '../constants/api.dart';
import '../utils/coercion.dart';
import '../utils/number_parsers.dart';
import 'auth_api.dart';

dynamic _unwrap(dynamic payload) => unwrapApiData(payload);

int _integer(dynamic value) => parseInt(value);

double _number(dynamic value) => parseDouble(value);

class ChatUsage {
  final bool enabled;
  final double used;
  final double limit;
  final double remaining;
  final double? charged;
  final String? resetAt;

  const ChatUsage({
    required this.enabled,
    required this.used,
    required this.limit,
    required this.remaining,
    this.charged,
    this.resetAt,
  });

  factory ChatUsage.fromJson(dynamic value) {
    final json = value is Map<String, dynamic>
        ? value
        : const <String, dynamic>{};
    return ChatUsage(
      enabled: json['enabled'] == true,
      used: _number(json['used']),
      limit: _number(json['limit']),
      remaining: _number(json['remaining']),
      charged: json['charged'] == null ? null : _number(json['charged']),
      resetAt: json['reset_at']?.toString(),
    );
  }
}

class ParsedChatTransaction {
  final double amount;
  final String type;
  final int sourceAccountId;
  final String sourceAccountName;
  final int? destinationId;
  final String? destinationName;
  final String? destinationType;
  final int? categoryId;
  final String? categoryName;
  final int? paymentMethodId;
  final String? paymentMethodName;
  final String note;
  final String? description;
  final String date;

  const ParsedChatTransaction({
    required this.amount,
    required this.type,
    required this.sourceAccountId,
    required this.sourceAccountName,
    this.destinationId,
    this.destinationName,
    this.destinationType,
    this.categoryId,
    this.categoryName,
    this.paymentMethodId,
    this.paymentMethodName,
    required this.note,
    this.description,
    required this.date,
  });

  factory ParsedChatTransaction.fromJson(Map<String, dynamic> json) =>
      ParsedChatTransaction(
        amount: _number(json['amount']),
        type: json['type']?.toString() ?? 'expense',
        sourceAccountId: _integer(json['source_account_id']),
        sourceAccountName: json['source_account_name']?.toString() ?? 'Account',
        destinationId: json['destination_id'] == null
            ? null
            : _integer(json['destination_id']),
        destinationName: json['destination_account_name']?.toString(),
        destinationType: json['destination_type']?.toString(),
        categoryId: json['category_id'] == null
            ? null
            : _integer(json['category_id']),
        categoryName: json['category_name']?.toString(),
        paymentMethodId: json['payment_method_id'] == null
            ? null
            : _integer(json['payment_method_id']),
        paymentMethodName: json['payment_method_name']?.toString(),
        note: json['note']?.toString() ?? 'Transaction',
        description: json['description']?.toString(),
        date: json['date']?.toString() ?? '',
      );
}

class ChatDraft {
  final String id;
  final List<ParsedChatTransaction> transactions;
  final String expiresAt;
  final ChatUsage usage;

  const ChatDraft({
    required this.id,
    required this.transactions,
    required this.expiresAt,
    required this.usage,
  });

  factory ChatDraft.fromJson(Map<String, dynamic> json) => ChatDraft(
    id: json['draft_id']?.toString() ?? '',
    transactions: (json['transactions'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ParsedChatTransaction.fromJson)
        .toList(),
    expiresAt: json['expires_at']?.toString() ?? '',
    usage: ChatUsage.fromJson(json['usage']),
  );
}

class ChatHistoryItem {
  final String id;
  final String inputText;
  final List<ParsedChatTransaction> transactions;
  final String status;
  final String expiresAt;

  const ChatHistoryItem({
    required this.id,
    required this.inputText,
    required this.transactions,
    required this.status,
    required this.expiresAt,
  });

  factory ChatHistoryItem.fromJson(Map<String, dynamic> json) =>
      ChatHistoryItem(
        id: json['draft_id']?.toString() ?? '',
        inputText: json['input_text']?.toString() ?? '',
        transactions: (json['transactions'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ParsedChatTransaction.fromJson)
            .toList(),
        status: json['status']?.toString() ?? 'pending',
        expiresAt: json['expires_at']?.toString() ?? '',
      );
}

class ChatOption {
  final int id;
  final String name;

  const ChatOption({required this.id, required this.name});

  factory ChatOption.fromJson(Map<String, dynamic> json) => ChatOption(
    id: _integer(json['id']),
    name: json['name']?.toString() ?? '',
  );
}

class ChatAccountOption extends ChatOption {
  final String type;
  final bool isDefault;
  final List<ChatOption> paymentMethods;

  const ChatAccountOption({
    required super.id,
    required super.name,
    required this.type,
    required this.isDefault,
    required this.paymentMethods,
  });

  factory ChatAccountOption.fromJson(Map<String, dynamic> json) =>
      ChatAccountOption(
        id: _integer(json['id']),
        name: json['name']?.toString() ?? '',
        type: json['type']?.toString() ?? 'bank',
        isDefault: json['is_default'] == true,
        paymentMethods: (json['payment_methods'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ChatOption.fromJson)
            .toList(),
      );

  bool get isSelectable => true;
}

class ChatLiabilityOption extends ChatOption {
  final String liabilityType;
  final String repaymentModel;
  final double currentBalance;
  final double interestRate;
  final double regularPaymentAmount;
  final double currentInstallmentDue;
  final int? linkedAccountId;
  final int? sourceTransactionId;

  const ChatLiabilityOption({
    required super.id,
    required super.name,
    required this.liabilityType,
    required this.repaymentModel,
    required this.currentBalance,
    required this.interestRate,
    required this.regularPaymentAmount,
    required this.currentInstallmentDue,
    required this.linkedAccountId,
    required this.sourceTransactionId,
  });

  bool get isLinkedCardEmi =>
      linkedAccountId != null &&
      const ['CREDIT_CARD_EMI', 'NO_COST_EMI'].contains(liabilityType);

  factory ChatLiabilityOption.fromJson(Map<String, dynamic> json) =>
      ChatLiabilityOption(
        id: _integer(json['id']),
        name: json['name']?.toString() ?? '',
        liabilityType: json['liability_type']?.toString() ?? '',
        repaymentModel: json['repayment_model']?.toString() ?? '',
        currentBalance: _number(json['current_balance']),
        interestRate: _number(json['interest_rate']),
        regularPaymentAmount: _number(json['regular_payment_amount']),
        currentInstallmentDue: json['current_installment_due'] == null
            ? _number(json['regular_payment_amount'])
            : _number(json['current_installment_due']),
        linkedAccountId: json['linked_account_id'] == null
            ? null
            : _integer(json['linked_account_id']),
        sourceTransactionId: json['source_transaction_id'] == null
            ? null
            : _integer(json['source_transaction_id']),
      );
}

class ChatQuickOptions {
  final String intent;
  final List<ChatAccountOption> accounts;
  final List<ChatOption> categories;
  final List<ChatOption> goals;
  final List<ChatLiabilityOption> liabilities;

  const ChatQuickOptions({
    required this.intent,
    required this.accounts,
    required this.categories,
    required this.goals,
    required this.liabilities,
  });

  factory ChatQuickOptions.fromJson(Map<String, dynamic> json) =>
      ChatQuickOptions(
        intent: json['intent']?.toString() ?? 'expense',
        accounts: (json['accounts'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ChatAccountOption.fromJson)
            .toList(),
        categories: (json['categories'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ChatOption.fromJson)
            .toList(),
        goals: (json['goals'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ChatOption.fromJson)
            .toList(),
        liabilities: (json['liabilities'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ChatLiabilityOption.fromJson)
            .toList(),
      );
}

class ChatQuickSuggestion {
  final String kind;
  final String type;
  final String label;
  final double amount;
  final int sourceAccountId;
  final String sourceAccountName;
  final int categoryId;
  final String categoryName;
  final int? paymentMethodId;
  final String note;
  final String? lastDate;
  final int? recurringTemplateId;
  final String? recurringDueDate;

  const ChatQuickSuggestion({
    required this.kind,
    required this.type,
    required this.label,
    required this.amount,
    required this.sourceAccountId,
    required this.sourceAccountName,
    required this.categoryId,
    required this.categoryName,
    this.paymentMethodId,
    required this.note,
    this.lastDate,
    this.recurringTemplateId,
    this.recurringDueDate,
  });

  bool get isDue => kind == 'due';

  factory ChatQuickSuggestion.fromJson(Map<String, dynamic> json) =>
      ChatQuickSuggestion(
        kind: json['kind']?.toString() ?? 'recent',
        type: json['type']?.toString() ?? 'expense',
        label: json['label']?.toString() ?? 'Transaction',
        amount: _number(json['amount']),
        sourceAccountId: _integer(json['source_account_id']),
        sourceAccountName: json['source_account_name']?.toString() ?? 'Account',
        categoryId: _integer(json['category_id']),
        categoryName: json['category_name']?.toString() ?? '',
        paymentMethodId: json['payment_method_id'] == null
            ? null
            : _integer(json['payment_method_id']),
        note: json['note']?.toString() ?? '',
        lastDate: json['last_date']?.toString(),
        recurringTemplateId: json['recurring_template_id'] == null
            ? null
            : _integer(json['recurring_template_id']),
        recurringDueDate: json['recurring_due_date']?.toString(),
      );
}

const _chatUrl = '${ApiConfig.apiBase}/api/v1/chat-transactions';

Future<ChatDraft> parseChatTransactions(
  String message, {
  String? intent,
}) async {
  final payload = await apiPost('$_chatUrl/parse', {
    'message': message,
    'intent': ?intent,
  }, timeout: slowRequestTimeout);
  final data = _unwrap(payload);
  if (data is! Map<String, dynamic>) {
    throw const ApiException('Invalid chat response', 500);
  }
  return ChatDraft.fromJson(data);
}

Future<List<ChatHistoryItem>> getChatHistory({
  int offset = 0,
  int limit = 20,
}) async {
  final query = Uri(queryParameters: {'offset': '$offset', 'limit': '$limit'})
      .query;
  final data = _unwrap(await apiGet('$_chatUrl/history?$query'));
  final rows = data is Map<String, dynamic> ? data['items'] : null;
  return (rows is List ? rows : const [])
      .whereType<Map<String, dynamic>>()
      .map(ChatHistoryItem.fromJson)
      .toList();
}

Future<ChatQuickOptions> getChatQuickOptions(String intent) async {
  final query = Uri(queryParameters: {'intent': intent}).query;
  final data = _unwrap(await apiGet('$_chatUrl/quick-actions?$query'));
  if (data is! Map<String, dynamic>) {
    throw const ApiException('Could not load quick actions', 500);
  }
  return ChatQuickOptions.fromJson(data);
}

Future<List<ChatQuickSuggestion>> getChatQuickSuggestions() async {
  final data = _unwrap(await apiGet('$_chatUrl/quick-suggestions'));
  final rows = data is Map<String, dynamic> ? data['items'] : null;
  return (rows is List ? rows : const [])
      .whereType<Map<String, dynamic>>()
      .map(ChatQuickSuggestion.fromJson)
      .toList();
}

Future<ChatDraft> createChatQuickDraft(Map<String, dynamic> values) async {
  final data = _unwrap(await apiPost('$_chatUrl/quick-drafts', values));
  if (data is! Map<String, dynamic>) {
    throw const ApiException('Could not prepare transaction', 500);
  }
  return ChatDraft.fromJson(data);
}

Future<List<int>> confirmChatDraft(String draftId) async {
  final data = _unwrap(
    await apiPost(
      '$_chatUrl/drafts/${Uri.encodeComponent(draftId)}/confirm',
      null,
    ),
  );
  if (data is! Map<String, dynamic>) return const [];
  return (data['transaction_ids'] as List? ?? const [])
      .map(_integer)
      .where((id) => id > 0)
      .toList();
}

Future<void> discardChatDraft(String draftId) async {
  await apiPost(
    '$_chatUrl/drafts/${Uri.encodeComponent(draftId)}/discard',
    null,
  );
}
