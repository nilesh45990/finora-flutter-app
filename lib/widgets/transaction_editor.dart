import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../utils/haptics.dart';
import '../constants/liabilities.dart';
import '../services/ai_credits.dart';
import '../offline/offline_store.dart';
import '../services/auth_api.dart' show ApiException;
import '../services/dashboard_api.dart';
import '../services/document_scans_api.dart';
import 'ai_consent_sheet.dart';
import '../services/payments_api.dart';
import '../services/transaction_capture_preferences.dart';
import '../theme/app_colors.dart';
import '../utils/amount_input.dart';
import '../utils/navigation.dart';
import '../utils/unique_id.dart';
import 'category_picker.dart';
import 'dashboard_widgets.dart';
import 'selection_controls.dart';

const _expense = 'expense';
const _income = 'income';
const _transfer = 'transfer';

/// An expense that pays a loan; a choice in the type tabs, not a stored type.
const _debtPayment = 'debt_payment';
const _accountDestination = 'ACCOUNT';
const _goalDestination = 'GOAL';
const _liabilityDestination = 'LIABILITY';
const _liabilityPaymentCategoryId = 10;
const _editorWidth = 560.0;
const _minTouchHeight = 44.0;
const _chipMaxWidth = 200.0;
const _amountBadgeSize = 52.0;
const _categoryColumns = 4;
const _categoryGap = 8.0;
const _compactCategoryWidth = 74.0;
const _fallbackCategoryPrefixes = ['Other', 'Miscellaneous'];
const _firstTransactionYear = 2020;
const _autoCreate = 'AUTO_CREATE';
const _reminder = 'REMINDER';
const _monthlyFrequencyId = 3;
const _recurringFrequencies = [
  (id: 1, name: 'Daily', unit: 'day'),
  (id: 2, name: 'Weekly', unit: 'week'),
  (id: 3, name: 'Monthly', unit: 'month'),
  (id: 4, name: 'Yearly', unit: 'year'),
];
const _paymentMethods = [
  (id: 1, name: 'UPI'),
  (id: 2, name: 'Credit Card'),
  (id: 3, name: 'Debit Card'),
  (id: 4, name: 'Net Banking'),
  (id: 5, name: 'Cash'),
  (id: 6, name: 'Bank Transfer'),
  (id: 7, name: 'EMI / Installment'),
  (id: 8, name: 'Wallet Balance'),
  (id: 9, name: 'IMPS'),
  (id: 10, name: 'NEFT'),
  (id: 11, name: 'RTGS'),
  (id: 12, name: 'Cheque'),
  (id: 13, name: 'Auto Debit'),
];
const _types = [
  (value: _expense, label: 'Expense', icon: Icons.north_east_rounded),
  (value: _income, label: 'Income', icon: Icons.south_west_rounded),
  (value: _transfer, label: 'Transfer', icon: Icons.swap_horiz_rounded),
];

/// Applies a change to the editor and to the open options sheet together.
typedef _OptionsUpdate = void Function(VoidCallback change);

/// Shared add/edit experience; routes retain their existing names and return
/// true after a successful save so their callers can refresh activity.
class TransactionEditor extends StatefulWidget {
  final TransactionDetail? transaction;
  final String? initialType;
  final String? initialDestinationType;
  final int? initialDestinationId;
  final double? initialAmount;
  final int? initialCategoryId;
  final int? initialAccountId;
  final int? initialPaymentMethodId;
  final String? initialNote;
  final String? initialDescription;
  final DateTime? initialDate;
  final int? recurringTemplateId;
  final String? recurringDueDate;
  final bool initialRecurring;

  const TransactionEditor({
    super.key,
    this.transaction,
    this.initialType,
    this.initialDestinationType,
    this.initialDestinationId,
    this.initialAmount,
    this.initialCategoryId,
    this.initialAccountId,
    this.initialPaymentMethodId,
    this.initialNote,
    this.initialDescription,
    this.initialDate,
    this.recurringTemplateId,
    this.recurringDueDate,
    this.initialRecurring = false,
  });

  @override
  State<TransactionEditor> createState() => _TransactionEditorState();
}

class _TransactionEditorState extends State<TransactionEditor> {
  // One ID for this form, so retrying a failed save never records it twice.
  final String _clientRequestId = createUniqueId();
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  final _amountFocus = FocusNode();
  final _imagePicker = ImagePicker();
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late final TextEditingController _description;
  late final TextEditingController _recurringInterval;
  late String _type;
  late DateTime _date;
  int? _categoryId;
  int? _accountId;
  int? _destinationId;
  String _destinationType = _accountDestination;
  List<CategoryOption> _categories = [];
  List<AccountOption> _accounts = [];
  List<GoalOption> _goals = [];
  List<LiabilityOption> _liabilities = [];
  int? _liabilityId;
  late bool _recurring;
  bool _excludeFromBudget = false;
  int? _recurringFrequencyId;
  DateTime _recurringStartDate = DateTime.now();
  DateTime? _recurringEndDate;
  String _recurringCreateMode = _autoCreate;
  bool _loading = true;
  bool _canHold = false;
  bool _saving = false;
  bool _submitted = false;
  String? _loadError;
  String? _saveError;
  bool _scanMode = false;
  bool _scanReview = false;
  bool _scanning = false;
  Uint8List? _receiptBytes;
  String? _receiptFilename;
  String? _receiptMimeType;
  AiCreditUsage? _scanUsage;
  double? _scanConfidence;
  String? _scanError;
  String? _scanMessage;
  int? _scannedPaymentMethodId;
  TransactionCaptureDefaults _captureDefaults =
      const TransactionCaptureDefaults();

  bool get _editing => widget.transaction != null;
  bool get _editingHeld => widget.transaction?.isHeld == true;

  /// Plain income and expenses can be saved now and completed later.
  bool get _quickEntry =>
      !_isTransfer &&
      !_isDebtPayment &&
      !_recurring &&
      widget.recurringTemplateId == null;

  // An update cannot clear a saved value, so only a value that was already
  // missing may stay missing while editing.
  bool get _categoryOptional =>
      _quickEntry &&
      (!_editing || _editingHeld || widget.transaction!.categoryId == null);
  bool get _paymentMethodOptional =>
      _quickEntry &&
      (!_editing ||
          _editingHeld ||
          widget.transaction!.paymentMethodId == null);

  /// Entries without an account need the local store to hold them.
  bool get _accountOptional =>
      _quickEntry && _canHold && (!_editing || _editingHeld);
  bool get _isTransfer => _type == _transfer;
  bool get _isGoalProgress =>
      _isTransfer && _destinationType == _goalDestination;
  bool get _isDebtPayment =>
      _type == _expense && _categoryId == _liabilityPaymentCategoryId;

  bool get _choosingReceipt => _scanMode && !_scanReview;
  List<CategoryOption> get _typeCategories =>
      _categories.where((c) => c.type == _type && c.isSelectable).toList();
  LiabilityOption? get _selectedLiability =>
      _liabilities.where((item) => item.id == _liabilityId).firstOrNull;
  List<LiabilityOption> get _liabilityPaymentOptions =>
      _liabilities.where((item) => item.status == 'ACTIVE').toList();
  AccountOption? get _selectedAccount =>
      _accounts.where((account) => account.id == _accountId).firstOrNull;
  List<({int id, String name})> get _allowedPaymentMethods {
    final account = _selectedAccount;
    if (account == null) return const [];
    final allowedIds = switch (account.type) {
      'cash' => const {5},
      'credit_card' => const {2},
      'wallet' => const {8},
      'investment' => const {4},
      _ => const {1, 3, 4, 6, 9, 10, 11, 12, 13},
    };
    return _paymentMethods
        .where(
          (method) =>
              allowedIds.contains(method.id) &&
              !(_type == _income && (method.id == 3 || method.id == 13)),
        )
        .toList();
  }

  int? _preferredPaymentMethodId(AccountOption? account) {
    if (account == null) return null;
    final automatic = defaultPaymentMethodIdForAccount(account);
    final allowedIds = _allowedPaymentMethods.map((method) => method.id);
    if (automatic != null && allowedIds.contains(automatic)) return automatic;
    if (account.type == 'bank' && _type == _income) return 6;
    return null;
  }

  void _reconcilePaymentMethod({bool preserveCurrent = true}) {
    final allowedIds = _allowedPaymentMethods.map((method) => method.id);
    if (preserveCurrent && allowedIds.contains(_scannedPaymentMethodId)) return;
    _scannedPaymentMethodId = _preferredPaymentMethodId(_selectedAccount);
  }

  AccountOption? get _selectedDestinationAccount =>
      _destinationType == _accountDestination
      ? _accounts.where((account) => account.id == _destinationId).firstOrNull
      : null;
  bool get _isCreditCardPayment =>
      _isTransfer && _selectedDestinationAccount?.type == 'credit_card';

  String _accountBalanceLabel(AccountOption account) {
    if (account.type != 'credit_card') {
      return '${formatCurrency(account.balance)} available';
    }
    final available =
        account.availableCredit ??
        (account.creditLimit == null
            ? null
            : (account.creditLimit! + account.balance).clamp(
                0,
                account.creditLimit!,
              ));
    final outstanding = (-account.balance).clamp(0, double.infinity);
    return '${formatCurrency(outstanding)} outstanding${available == null ? '' : ' · ${formatCurrency(available)} available'}';
  }

  @override
  void initState() {
    super.initState();
    final transaction = widget.transaction;
    final initialType = transaction?.type ?? widget.initialType ?? _expense;
    _type = _types.any((t) => t.value == initialType) ? initialType : _expense;
    _amount = TextEditingController(
      text:
          transaction?.amount.toStringAsFixed(2) ??
          widget.initialAmount?.toStringAsFixed(2) ??
          '',
    );
    _note = TextEditingController(
      text: transaction?.note ?? widget.initialNote ?? '',
    );
    _description = TextEditingController(
      text: transaction?.description ?? widget.initialDescription ?? '',
    );
    final recurringTemplate = transaction?.recurringTemplate;
    _recurringInterval = TextEditingController(
      text: '${recurringTemplate?.intervalCount ?? 1}',
    );
    _recurring = _editing
        ? recurringTemplate != null
        : widget.initialRecurring && _type != _transfer;
    _excludeFromBudget = transaction?.excludeFromBudget ?? false;
    _recurringFrequencyId =
        recurringTemplate?.recurringFrequencyId ?? _monthlyFrequencyId;
    _recurringStartDate =
        DateTime.tryParse(recurringTemplate?.startDate ?? '') ?? DateTime.now();
    _recurringEndDate = DateTime.tryParse(recurringTemplate?.endDate ?? '');
    _recurringCreateMode = recurringTemplate?.createMode ?? _autoCreate;
    _date = transaction != null && transaction.date > 0
        ? DateTime.fromMillisecondsSinceEpoch(transaction.date)
        : widget.initialDate ?? DateTime.now();
    _scannedPaymentMethodId = transaction == null
        ? widget.initialPaymentMethodId
        : int.tryParse(transaction.paymentMethodId ?? '');
    _destinationType =
        (transaction?.destinationType ?? widget.initialDestinationType) ==
            _goalDestination
        ? _goalDestination
        : _accountDestination;
    _loadOptions();
  }

  @override
  void dispose() {
    _amountFocus.dispose();
    _amount.dispose();
    _note.dispose();
    _description.dispose();
    _recurringInterval.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final localReady = await offlineStore.initialized;
      Future<List<T>> optionalOptions<T>(Future<List<T>> request) async {
        if (!localReady) return request;
        try {
          return await request.timeout(const Duration(seconds: 3));
        } on TimeoutException {
          return [];
        } on ApiException catch (error) {
          if (error.status == 0 || error.status >= 500 || error.status == 401) {
            return [];
          }
          rethrow;
        }
      }

      final accessFuture = () async {
        try {
          final cached = await getCachedPremiumAccess();
          if (cached != null || localReady) return cached;
          return await getAccessSnapshot();
        } catch (_) {
          return null;
        }
      }();
      final results = await Future.wait([
        fetchCategories(),
        fetchAccounts(),
        optionalOptions(fetchGoalOptions()),
        optionalOptions(fetchLiabilities()),
        accessFuture,
        loadTransactionCaptureDefaults(),
      ]);
      if (!mounted) return;
      setState(() {
        _canHold = localReady;
        _categories = results[0] as List<CategoryOption>;
        _accounts = results[1] as List<AccountOption>;
        _goals = results[2] as List<GoalOption>;
        _liabilities = results[3] as List<LiabilityOption>;
        // The shared balance is newer than the cached access after an AI request.
        _scanUsage = results[4] == null ? null : aiCredits.value;
        _captureDefaults = results[5] as TransactionCaptureDefaults;
        final transaction = widget.transaction;
        if (transaction == null && widget.initialType == null) {
          final rememberedType = _captureDefaults.type;
          if (_types.any((type) => type.value == rememberedType)) {
            _type = rememberedType!;
          }
        }
        final requestedDestinationType =
            transaction?.destinationType ?? widget.initialDestinationType;
        final requestedDestinationId =
            transaction?.destinationId ??
            widget.initialDestinationId?.toString();
        _categoryId = _knownId(
          _typeCategories.map((c) => c.id),
          transaction?.categoryId ??
              widget.initialCategoryId?.toString() ??
              (requestedDestinationType == _liabilityDestination
                  ? '$_liabilityPaymentCategoryId'
                  : null),
        );
        _accountId = transaction == null
            ? _knownId(
                    _accounts.map((a) => a.id),
                    widget.initialAccountId?.toString() ??
                        _captureDefaults.accountIdFor(_type)?.toString(),
                  ) ??
                  _accounts.where((a) => a.isDefault).firstOrNull?.id ??
                  _accounts.firstOrNull?.id
            : _knownId(_accounts.map((a) => a.id), transaction.sourceAccountId);
        _destinationId = _knownId(
          _destinationType == _goalDestination
              ? _goals.map((g) => g.id)
              : _accounts.map((a) => a.id),
          requestedDestinationId,
        );
        if (_isTransfer &&
            _destinationType == _accountDestination &&
            _destinationId == _accountId) {
          final alternativeAccounts = _accounts.where(
            (account) => account.id != _destinationId,
          );
          _accountId =
              alternativeAccounts
                  .where((account) => account.isDefault)
                  .firstOrNull
                  ?.id ??
              alternativeAccounts.firstOrNull?.id;
        }
        _liabilityId = requestedDestinationType == _liabilityDestination
            ? _knownId(
                _liabilities.map((item) => item.id),
                requestedDestinationId,
              )
            : null;
        final selectedLiability = _liabilities
            .where((item) => item.id == _liabilityId)
            .firstOrNull;
        if (selectedLiability?.regularPaymentAmount != null &&
            widget.initialAmount == null) {
          _amount.text = selectedLiability!.regularPaymentAmount!
              .toStringAsFixed(2);
        }
        if (transaction == null && widget.initialPaymentMethodId == null) {
          _scannedPaymentMethodId = _captureDefaults.paymentMethodIdFor(_type);
        }
        _reconcilePaymentMethod();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.toString();
        _loading = false;
      });
    }
  }

  int? _knownId(Iterable<int> available, String? raw) {
    final id = int.tryParse(raw ?? '');
    return available.contains(id) ? id : null;
  }

  bool get _isPremium => premiumAccess.value?.active == true;

  double get _remainingScanCredits => _scanUsage?.remaining ?? 0;

  bool get _outOfScanCredits => _scanUsage?.isOut ?? true;

  bool get _scanEnabled => _scanUsage?.enabled == true;

  void _selectEntryMode(bool scan) {
    if (scan && !_scanEnabled) {
      Navigator.of(context).pushNamed('/premium');
      return;
    }
    if (_scanMode == scan) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _scanMode = scan;
      _saveError = null;
      _submitted = false;
      if (!scan) {
        _resetScan();
        _scannedPaymentMethodId = _captureDefaults.paymentMethodIdFor(_type);
        _reconcilePaymentMethod();
      }
    });
  }

  void _resetScan() {
    _receiptBytes = null;
    _receiptFilename = null;
    _receiptMimeType = null;
    _scanReview = false;
    _scanConfidence = null;
    _scanError = null;
    _scanMessage = null;
    _scannedPaymentMethodId = null;
  }

  Future<void> _chooseReceipt() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add a receipt',
                textAlign: TextAlign.center,
                style: ink(AppTextSizes.title, weight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take a photo'),
                subtitle: const Text('Place the receipt on a flat surface'),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from photos'),
                subtitle: const Text('JPEG, PNG, or WebP · maximum 5 MB'),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      final file = await _imagePicker.pickImage(
        source: source,
        imageQuality: 90,
        maxWidth: 2400,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final mimeType = _detectReceiptMimeType(bytes);
      if (!mounted) return;
      if (mimeType == null) {
        setState(() {
          _resetScan();
          _scanError = 'Choose a JPEG, PNG, or WebP image.';
        });
        return;
      }
      if (bytes.length > documentScanMaxFileBytes) {
        setState(() {
          _resetScan();
          _scanError = 'Receipt images must be smaller than 5 MB.';
        });
        return;
      }
      setState(() {
        _resetScan();
        _receiptBytes = bytes;
        _receiptFilename = file.name;
        _receiptMimeType = mimeType;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _scanError = 'Could not open this image. $error');
    }
  }

  String? _detectReceiptMimeType(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    return null;
  }

  Future<void> _scanReceipt() async {
    final bytes = _receiptBytes;
    final filename = _receiptFilename;
    final mimeType = _receiptMimeType;
    if (bytes == null || filename == null || mimeType == null || _scanning) {
      return;
    }
    setState(() {
      _scanning = true;
      _scanError = null;
      _scanMessage = null;
    });
    try {
      final result = await withAiConsent(
        context,
        () => scanTransactionDocument(
          filename: filename,
          mimeType: mimeType,
          bytes: bytes,
        ),
      );
      if (!mounted) return;
      final transaction = result.transaction;
      setState(() {
        _type = transaction.type == _income ? _income : _expense;
        _amount.text = transaction.amount.toStringAsFixed(2);
        _categoryId = _categories
            .where(
              (category) =>
                  category.id == transaction.categoryId &&
                  category.type == _type,
            )
            .firstOrNull
            ?.id;
        _accountId = _accounts
            .where((account) => account.id == transaction.sourceAccountId)
            .firstOrNull
            ?.id;
        _description.text = transaction.description;
        _note.text = transaction.note;
        _date = transaction.date;
        _recurring = false;
        _liabilityId = null;
        _destinationId = null;
        _scannedPaymentMethodId = transaction.paymentMethodId;
        _reconcilePaymentMethod();
        _scanUsage = result.usage;
        _scanConfidence = transaction.confidence;
        _scanReview = true;
        _submitted = false;
        _scanMessage = result.cached
            ? 'Check every field before saving. Reused a recent scan at no charge.'
            : result.usage.charged == null
            ? 'Check every field before saving.'
            : 'Check every field before saving. Used ${result.usage.charged!.toStringAsFixed(3)} AI credits.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scanError = error.toString();
        _scanUsage = aiCredits.value ?? _scanUsage;
      });
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _changeType(String type) {
    if (_type == type && !_isDebtPayment) return;
    setState(() {
      _type = type;
      _categoryId = null;
      if (_destinationType == _liabilityDestination) {
        _destinationType = _accountDestination;
      }
      _accountId =
          _knownId(
            _accounts.map((account) => account.id),
            _captureDefaults.accountIdFor(type)?.toString(),
          ) ??
          _accountId;
      _destinationId = null;
      _liabilityId = null;
      _scannedPaymentMethodId = _captureDefaults.paymentMethodIdFor(type);
      _reconcilePaymentMethod();
      if (type == _transfer) _recurring = false;
      _submitted = false;
      _saveError = null;
    });
  }

  void _activateDebtPayment() {
    if (_isDebtPayment) return;
    setState(() {
      _type = _expense;
      _categoryId = _liabilityPaymentCategoryId;
      _destinationType = _liabilityDestination;
      _destinationId = null;
      _liabilityId = null;
      _scannedPaymentMethodId = _captureDefaults.paymentMethodIdFor(_expense);
      _reconcilePaymentMethod();
      _recurring = false;
      _excludeFromBudget = false;
      _submitted = false;
      _saveError = null;
    });
  }

  Future<void> _pickDateTime() async {
    FocusScope.of(context).unfocus();
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
      ),
      builder: (_) => _DateTimeSheet(initial: _date),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _pick({
    required String title,
    required List<_Option> options,
    required int? selected,
    required String emptyMessage,
    required ValueChanged<int> onSelected,
  }) async {
    FocusScope.of(context).unfocus();
    final value = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
      ),
      builder: (_) => _SelectionSheet(
        title: title,
        options: options,
        selected: selected,
        emptyMessage: emptyMessage,
      ),
    );
    if (value != null && mounted) setState(() => onSelected(value));
  }

  List<_Option> _accountOptions({bool destination = false}) {
    return [
      for (final account in _accounts)
        if (!destination || account.id != _accountId)
          _Option(
            account.id,
            account.name,
            subtitle:
                '${_accountBalanceLabel(account)}${account.isDefault ? ' · Default' : ''}',
            icon: Icons.account_balance_wallet_outlined,
            glyph: account.icon,
          ),
    ];
  }

  Future<void> _save() async {
    if (_saving || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitted = true;
      _saveError = null;
    });
    if (!_formKey.currentState!.validate()) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
      return;
    }
    final amount = parseAmountInput(_amount.text)!;
    setState(() => _saving = true);
    try {
      final hasLiability = _liabilityId != null && _isDebtPayment;
      // A held entry is not a transaction yet, so saving it creates one.
      if (_editing && !_editingHeld) {
        final editingRecurring = widget.transaction!.recurringTemplate != null;
        await updateTransaction(
          widget.transaction!.id,
          amount: amount,
          type: _type,
          note: _note.text.trim(),
          description: _description.text.trim(),
          date: _date.millisecondsSinceEpoch,
          categoryId: _isTransfer ? null : _categoryId,
          sourceAccountId: _accountId,
          destinationId: hasLiability
              ? _liabilityId
              : (_isTransfer ? _destinationId : null),
          destinationType: hasLiability
              ? 'LIABILITY'
              : (_isTransfer ? _destinationType : null),
          editScope: editingRecurring ? 'future_all' : null,
          isRecurring: editingRecurring ? true : null,
          recurringFrequencyId: editingRecurring ? _recurringFrequencyId : null,
          intervalCount: editingRecurring
              ? int.parse(_recurringInterval.text)
              : null,
          startDate: editingRecurring
              ? DateFormat('yyyy-MM-dd').format(_recurringStartDate)
              : null,
          endDate: editingRecurring && _recurringEndDate != null
              ? DateFormat('yyyy-MM-dd').format(_recurringEndDate!)
              : null,
          createMode: editingRecurring ? _recurringCreateMode : null,
          reminderEnabled: editingRecurring
              ? _recurringCreateMode == _reminder
              : null,
          excludeFromBudget: _type == _expense && _excludeFromBudget,
          paymentMethodId: _scannedPaymentMethodId,
        );
      } else {
        await createTransactionApi(
          clientRequestId: _clientRequestId,
          amount: amount,
          type: _type,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          description: _description.text.trim().isEmpty
              ? hasLiability
                    ? 'Payment for ${_selectedLiability!.name}'
                    : null
              : _description.text.trim(),
          date: _date.millisecondsSinceEpoch,
          categoryId: _isTransfer ? null : _categoryId,
          sourceAccountId: _accountId,
          destinationId: hasLiability
              ? _liabilityId
              : (_isTransfer ? _destinationId : null),
          destinationType: hasLiability
              ? 'LIABILITY'
              : (_isTransfer ? _destinationType : null),
          splitSource: hasLiability ? 'UNALLOCATED' : null,
          isRecurring: _recurring,
          recurringFrequencyId: _recurring ? _recurringFrequencyId : null,
          intervalCount: _recurring
              ? int.parse(_recurringInterval.text.trim())
              : null,
          startDate: _recurring
              ? DateFormat('yyyy-MM-dd').format(_recurringStartDate)
              : null,
          endDate: _recurring && _recurringEndDate != null
              ? DateFormat('yyyy-MM-dd').format(_recurringEndDate!)
              : null,
          createMode: _recurring ? _recurringCreateMode : null,
          reminderEnabled: _recurring
              ? _recurringCreateMode == _reminder
              : null,
          paymentMethodId: _scannedPaymentMethodId,
          recurringTemplateId: widget.recurringTemplateId,
          recurringDueDate: widget.recurringDueDate,
          excludeFromBudget: _type == _expense && _excludeFromBudget,
          heldId: _editingHeld ? int.parse(widget.transaction!.id) : null,
        );
        await saveTransactionCaptureDefaults(
          type: _type,
          accountId: _accountId,
          categoryId: _isTransfer || _isDebtPayment ? null : _categoryId,
          paymentMethodId: _scannedPaymentMethodId,
        );
      }
      if (!mounted) return;
      setState(() => _saving = false);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _accountId == null
                ? 'Saved on this device. Add an account to include it in your balance.'
                : _editing
                ? 'Transaction updated'
                : hasLiability
                ? 'Payment recorded'
                : !_isTransfer && _categoryId == null
                ? 'Transaction added. You can add a category later.'
                : 'Transaction added',
          ),
        ),
      );
      AppHaptics.success();
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_loading && _loadError == null;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        appBar: AppBar(
          backgroundColor: AppColors.pageBackground,
          foregroundColor: AppColors.ink,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          shape: const Border(),
          centerTitle: true,
          systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: AppColors.card,
            systemNavigationBarIconBrightness: Brightness.dark,
          ),
          leading: IconButton(
            onPressed: _saving
                ? null
                : () => goBackOrTo(context, '/transactions'),
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            _editing
                ? 'Edit transaction'
                : _scanMode
                ? (_scanReview ? 'Review receipt' : 'Scan receipt')
                : _isDebtPayment
                ? 'Record debt payment'
                : 'New transaction',
            style: ink(AppTextSizes.title, weight: FontWeight.w600),
          ),
          actions: [if (ready && !_editing) _entryModeAction()],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                )
              : _loadError != null
              ? _loadFailure()
              : _form(),
        ),
        // A footer inside the resized body stays above the keyboard; unlike a
        // floating button it never covers the last field.
        bottomNavigationBar:
            ready &&
                (!_scanMode || _scanReview) &&
                MediaQuery.viewInsetsOf(context).bottom == 0
            ? _saveBar()
            : null,
      ),
    );
  }

  Widget _form() {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: AbsorbPointer(
              absorbing: _saving,
              child: Form(
                key: _formKey,
                autovalidateMode: _submitted
                    ? AutovalidateMode.onUserInteraction
                    : AutovalidateMode.disabled,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _centered(
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_choosingReceipt)
                            _receiptScanner()
                          else ...[
                            if (_scanMode) ...[
                              _scanReviewBanner(),
                              const SizedBox(height: 12),
                            ],
                            _typeSelector(compact: keyboardOpen),
                            SizedBox(height: keyboardOpen ? 8 : 12),
                            _amountCard(compact: keyboardOpen),
                            SizedBox(height: keyboardOpen ? 8 : 12),
                            if (_isTransfer || _isDebtPayment)
                              _movementFields()
                            else
                              _categoryTiles(compact: keyboardOpen),
                            SizedBox(height: keyboardOpen ? 8 : 12),
                            _detailsCard(),
                            SizedBox(height: keyboardOpen ? 8 : 12),
                            _noteField(),
                            const SizedBox(height: 12),
                            _moreOptionsRow(),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (keyboardOpen) _saveBar(),
      ],
    );
  }

  Widget _centered({
    required EdgeInsetsGeometry padding,
    required Widget child,
  }) => Padding(
    padding: padding,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _editorWidth),
        child: child,
      ),
    ),
  );

  /// Switches between typing a transaction and scanning a receipt.
  Widget _entryModeAction() => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: TextButton.icon(
      onPressed: _saving || _scanning
          ? null
          : () => _selectEntryMode(!_scanMode),
      icon: Icon(
        _scanMode
            ? Icons.edit_outlined
            : _scanEnabled
            ? Icons.document_scanner_outlined
            : Icons.lock_outline_rounded,
        size: 18,
      ),
      label: Text(
        _scanMode ? 'Type' : 'Scan',
        semanticsLabel: _scanMode
            ? 'Enter manually'
            : _scanEnabled
            ? 'Scan receipt'
            : 'Scan receipt, Premium',
      ),
    ),
  );

  Widget _receiptScanner() => _whiteCard(
    Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI SCAN',
                      style: ink(
                        AppTextSizes.caption,
                        weight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Scan a receipt',
                      style: ink(
                        AppTextSizes.titleLarge,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'We’ll extract an editable amount, category, account, and date.',
                      style: ink(AppTextSizes.small, color: AppColors.bodyText),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${_remainingScanCredits.toStringAsFixed(1)} credits',
                  style: ink(
                    AppTextSizes.caption,
                    weight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Material(
            color: AppColors.pageBackground,
            borderRadius: AppRadii.card,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _scanning ? null : _chooseReceipt,
              child: _receiptBytes == null
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 34,
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.add_a_photo_outlined,
                            size: 34,
                            color: AppColors.primary,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Take or choose a receipt photo',
                            textAlign: TextAlign.center,
                            style: ink(
                              AppTextSizes.label,
                              weight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'JPEG, PNG, or WebP · maximum 5 MB',
                            textAlign: TextAlign.center,
                            style: ink(
                              AppTextSizes.small,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AspectRatio(
                          aspectRatio: 16 / 10,
                          child: Image.memory(
                            _receiptBytes!,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            _receiptFilename!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ink(
                              AppTextSizes.small,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (_scanError != null) ...[
            const SizedBox(height: 12),
            Text(
              _scanError!,
              style: ink(AppTextSizes.small, color: AppColors.dangerInk),
            ),
          ],
          if (_outOfScanCredits) ...[
            const SizedBox(height: 12),
            Text(
              [
                'Not enough AI credits.',
                ?_scanUsage?.renewalText(premium: _isPremium),
                'You can still enter it manually.',
              ].where((part) => part.isNotEmpty).join(' '),
              style: ink(AppTextSizes.small, color: AppColors.muted),
            ),
            if (!_isPremium)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pushNamed('/premium'),
                  child: const Text('See Premium'),
                ),
              ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _receiptBytes == null || _scanning || _outOfScanCredits
                ? null
                : _scanReceipt,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
            ),
            icon: _scanning
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.document_scanner_outlined),
            label: Text(_scanning ? 'Scanning receipt…' : 'Scan receipt'),
          ),
        ],
      ),
    ),
  );

  Widget _scanReviewBanner() {
    final confidence = _scanConfidence == null
        ? null
        : (_scanConfidence! > 1 ? _scanConfidence! / 100 : _scanConfidence!);
    final confidenceLabel = confidence == null
        ? null
        : confidence >= .85
        ? 'High confidence'
        : confidence >= .65
        ? 'Medium confidence'
        : 'Low confidence';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.primary.withValues(alpha: .18)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.auto_awesome_outlined,
            size: 20,
            color: AppColors.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ['AI draft', ?confidenceLabel].join(' · '),
                  style: ink(AppTextSizes.label, weight: FontWeight.w600),
                ),
                Text(
                  _scanMessage ?? 'Check every field before saving.',
                  style: ink(AppTextSizes.caption, color: AppColors.bodyText),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _scanning
                ? null
                : () => setState(() {
                    _scanReview = false;
                    _scanError = null;
                  }),
            child: const Text('Change', semanticsLabel: 'Change receipt'),
          ),
        ],
      ),
    );
  }

  Widget _typeSelector({required bool compact}) => AppTypeTabs(
    compact: compact,
    selected: _isDebtPayment ? _debtPayment : _type,
    onSelected: (value) =>
        value == _debtPayment ? _activateDebtPayment() : _changeType(value),
    tabs: [
      for (final type in _types)
        AppTypeTab(
          value: type.value,
          label: type.label,
          icon: type.icon,
          color: type.value == _income
              ? AppColors.successInk
              : AppColors.primary,
        ),
      const AppTypeTab(
        value: _debtPayment,
        label: 'Debt',
        semanticsLabel: 'Debt payment',
        icon: Icons.receipt_long_rounded,
      ),
    ],
  );

  /// The one value every transaction needs typed, beside a badge that takes
  /// the chosen category's icon and colour.
  Widget _amountCard({required bool compact}) => _whiteCard(
    InkWell(
      onTap: _amountFocus.requestFocus,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          compact ? 8 : 12,
          16,
          compact ? 8 : 10,
        ),
        child: _validated(
          valid: () => parseAmountInput(_amount.text) != null,
          message: 'Enter an amount greater than zero.',
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!compact)
                      Text(
                        _isDebtPayment
                            ? 'You paid'
                            : _isGoalProgress
                            ? 'Goal progress'
                            : _isTransfer
                            ? 'You moved'
                            : _type == _income
                            ? 'You received'
                            : 'You spent',
                        style: ink(
                          AppTextSizes.small,
                          weight: FontWeight.w500,
                          color: AppColors.bodyText,
                        ),
                      ),
                    _amountField(),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _amountBadge(),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _amountBadge() {
    final category = _isTransfer
        ? null
        : _categories.where((item) => item.id == _categoryId).firstOrNull;
    final color = category == null
        ? (_type == _income ? AppColors.successInk : AppColors.primary)
        : Color(category.colorValue ?? defaultCategoryColors.last);
    final icon = category == null
        ? _types.firstWhere((type) => type.value == _type).icon
        : categoryIcon(category.icon);
    return ExcludeSemantics(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: _amountBadgeSize,
        height: _amountBadgeSize,
        decoration: BoxDecoration(
          color: color.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(_amountBadgeSize * .34),
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, animation) =>
              ScaleTransition(scale: animation, child: child),
          child: Icon(
            icon,
            key: ValueKey((icon, color)),
            size: 26,
            color: _readableCategoryColor(color),
          ),
        ),
      ),
    );
  }

  Widget _amountField() => Row(
    children: [
      ExcludeSemantics(
        child: Text(
          '₹',
          style: ink(
            AppTextSizes.display,
            weight: FontWeight.w500,
            color: AppColors.muted,
          ),
        ),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Semantics(
          label: 'Amount in rupees',
          child: TextField(
            controller: _amount,
            focusNode: _amountFocus,
            autofocus: !_editing && !_scanMode && _amount.text.isEmpty,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [AmountInputFormatter()],
            textInputAction: TextInputAction.done,
            style: ink(
              AppTextSizes.hero,
              weight: FontWeight.w600,
            ).copyWith(letterSpacing: -1),
            cursorColor: AppColors.primary,
            cursorHeight: AppTextSizes.hero,
            decoration: InputDecoration(
              hintText: '0',
              hintStyle: ink(
                AppTextSizes.hero,
                weight: FontWeight.w600,
                color: AppColors.muted.withValues(alpha: .45),
              ),
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 2),
            ),
          ),
        ),
      ),
    ],
  );

  /// Form validation for controls that are not text fields. The value is read
  /// from editor state, so the control needs no copy of it.
  Widget _validated({
    required bool Function() valid,
    required String message,
    required Widget child,
  }) => FormField<void>(
    validator: (_) => valid() ? null : message,
    builder: (_) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        child,
        if (_submitted && !valid())
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: ink(
                  AppTextSizes.small,
                  weight: FontWeight.w600,
                  color: AppColors.dangerInk,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  bool get _canExcludeFromBudget => _type == _expense && !_isDebtPayment;

  bool get _canRepeat =>
      (!_editing || widget.transaction!.recurringTemplate != null) &&
      !_isTransfer &&
      !_isDebtPayment;

  /// Options that are switched on stay visible here, so a saved transaction
  /// never carries a setting the user could not see.
  Widget _moreOptionsRow() {
    final description = _description.text.trim();
    final activeOptions = [
      if (_canRepeat && _recurring)
        _recurringIntervalLabel(int.tryParse(_recurringInterval.text) ?? 1),
      if (_canExcludeFromBudget && _excludeFromBudget) 'Not in budget',
      if (description.isNotEmpty) description,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _whiteCard(
          ListTile(
            onTap: _openMoreOptions,
            visualDensity: VisualDensity.compact,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14),
            leading: const AppOptionIcon(
              fallbackIcon: Icons.tune_rounded,
              size: 36,
              iconSize: 18,
            ),
            title: Text(
              'More options',
              style: ink(AppTextSizes.label, weight: FontWeight.w600),
            ),
            subtitle: Text(
              (activeOptions.isNotEmpty
                      ? activeOptions
                      : [
                          if (_canRepeat) 'Repeat',
                          if (_canExcludeFromBudget) 'Budget',
                          'Description',
                        ])
                  .join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ink(
                AppTextSizes.small,
                weight: activeOptions.isEmpty
                    ? FontWeight.w400
                    : FontWeight.w600,
                color: activeOptions.isEmpty
                    ? AppColors.muted
                    : AppColors.primary,
              ),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.muted,
            ),
          ),
        ),
        if (_editing && _canRepeat)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(
              'Changes apply to this and all future payments.',
              style: ink(AppTextSizes.small, color: AppColors.bodyText),
            ),
          ),
      ],
    );
  }

  Future<void> _openMoreOptions() async {
    FocusScope.of(context).unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
      ),
      builder: (_) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          void update(VoidCallback change) {
            setState(change);
            if (sheetContext.mounted) setSheetState(() {});
          }

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              20 + MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'More options',
                    style: ink(
                      AppTextSizes.titleLarge,
                      weight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_canRepeat) ..._recurringFields(update),
                  if (_canExcludeFromBudget)
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _excludeFromBudget,
                      onChanged: (value) =>
                          update(() => _excludeFromBudget = value),
                      title: Text(
                        'Exclude from budget',
                        style: ink(AppTextSizes.body, weight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Still changes your account balance and reports.',
                        style: ink(AppTextSizes.small, color: AppColors.muted),
                      ),
                      activeTrackColor: AppColors.primary,
                    ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _description,
                    textCapitalization: TextCapitalization.sentences,
                    minLines: 2,
                    maxLines: 4,
                    style: ink(AppTextSizes.body),
                    decoration: _decoration(
                      'Description (optional)',
                      'Anything else you’d like to remember',
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    style: _primaryButtonStyle(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    // Show the edited description on the main screen.
    if (mounted) setState(() {});
  }

  List<Widget> _recurringFields(_OptionsUpdate update) => [
    if (!_editing)
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(
          _type == _income ? 'Recurring income' : 'Recurring payment',
          style: ink(AppTextSizes.body, weight: FontWeight.w600),
        ),
        subtitle: Text(
          'Repeat automatically or receive a reminder.',
          style: ink(AppTextSizes.small, color: AppColors.muted),
        ),
        value: _recurring,
        onChanged: (value) => update(() => _recurring = value),
        activeTrackColor: AppColors.primary,
      ),
    if (_recurring) ...[
      const SizedBox(height: 14),
      DropdownButtonFormField<int>(
        initialValue: _recurringFrequencyId,
        decoration: const InputDecoration(labelText: 'Frequency'),
        items: [
          for (final frequency in _recurringFrequencies)
            DropdownMenuItem(value: frequency.id, child: Text(frequency.name)),
        ],
        onChanged: (value) {
          if (value != null) update(() => _recurringFrequencyId = value);
        },
      ),
      const SizedBox(height: 14),
      DropdownButtonFormField<int>(
        key: ValueKey(
          'recurring-interval-$_recurringFrequencyId-${_recurringInterval.text}',
        ),
        initialValue: int.tryParse(_recurringInterval.text) ?? 1,
        decoration: const InputDecoration(labelText: 'Repeat schedule'),
        items: [
          for (final interval in _recurringIntervalOptions)
            DropdownMenuItem(
              value: interval,
              child: Text(_recurringIntervalLabel(interval)),
            ),
        ],
        onChanged: (value) {
          if (value != null) update(() => _recurringInterval.text = '$value');
        },
      ),
      const SizedBox(height: 14),
      _recurringDateField(
        label: 'Start date',
        value: _recurringStartDate,
        onTap: () => _pickRecurringStartDate(update),
      ),
      const SizedBox(height: 14),
      _recurringDateField(
        label: 'End date (optional)',
        value: _recurringEndDate,
        onTap: () => _pickRecurringEndDate(update),
        onClear: _recurringEndDate == null
            ? null
            : () => update(() => _recurringEndDate = null),
      ),
      const SizedBox(height: 14),
      DropdownButtonFormField<String>(
        initialValue: _recurringCreateMode,
        decoration: const InputDecoration(labelText: 'Create mode'),
        items: const [
          DropdownMenuItem(value: _autoCreate, child: Text('Auto create')),
          DropdownMenuItem(value: _reminder, child: Text('Reminder')),
        ],
        onChanged: (value) {
          if (value != null) update(() => _recurringCreateMode = value);
        },
      ),
      const SizedBox(height: 8),
    ],
  ];

  String _recurringIntervalLabel(int interval) {
    final frequency = _recurringFrequencies
        .where((item) => item.id == _recurringFrequencyId)
        .firstOrNull;
    final unit = frequency?.unit ?? 'period';
    if (interval == 1) return 'Every $unit';
    return 'Every $interval ${unit}s';
  }

  List<int> get _recurringIntervalOptions {
    final options = List<int>.generate(12, (index) => index + 1);
    final savedValue = int.tryParse(_recurringInterval.text);
    if (savedValue != null && savedValue > 0 && !options.contains(savedValue)) {
      options.add(savedValue);
      options.sort();
    }
    return options;
  }

  Widget _recurringDateField({
    required String label,
    required DateTime? value,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) => InkWell(
    onTap: onTap,
    borderRadius: AppRadii.card,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: onClear == null
            ? const Icon(Icons.calendar_month_outlined)
            : IconButton(
                onPressed: onClear,
                tooltip: 'Clear end date',
                icon: const Icon(Icons.close_rounded),
              ),
      ),
      child: Text(
        value == null ? 'No end date' : DateFormat('dd MMM yyyy').format(value),
        style: ink(
          AppTextSizes.body,
          color: value == null ? AppColors.muted : AppColors.ink,
        ),
      ),
    ),
  );

  Future<void> _pickRecurringStartDate(_OptionsUpdate update) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _recurringStartDate,
      firstDate: DateTime(_firstTransactionYear),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked == null || !mounted) return;
    update(() {
      _recurringStartDate = picked;
      if (_recurringEndDate?.isBefore(picked) == true) {
        _recurringEndDate = null;
      }
    });
  }

  Future<void> _pickRecurringEndDate(_OptionsUpdate update) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _recurringEndDate ?? _recurringStartDate,
      firstDate: _recurringStartDate,
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked != null && mounted) {
      update(() => _recurringEndDate = picked);
    }
  }

  /// Recent categories first. New users get one everyday category from each
  /// group, so the choices cover food, transport, home and so on.
  List<CategoryOption> get _quickCategories {
    final choices = _typeCategories
        .where((category) => category.id != _liabilityPaymentCategoryId)
        .toList();
    final everyday = choices
        .where(
          (category) =>
              !_fallbackCategoryPrefixes.any(category.name.startsWith),
        )
        .toList();
    final groups = <int>{};
    final onePerGroup = everyday
        .where(
          (category) => groups.add(category.parentCategoryId ?? category.id),
        )
        .toList();
    final ranked = <CategoryOption>{
      for (final id in _captureDefaults.recentCategoryIdsFor(_type))
        ?choices.where((category) => category.id == id).firstOrNull,
      ...onePerGroup,
      ...everyday,
      ...choices,
    }.toList();
    final quick = ranked.take(maxRecentCategories).toList();
    final selected = choices
        .where((category) => category.id == _categoryId)
        .firstOrNull;
    if (selected != null && !quick.contains(selected)) {
      quick
        ..removeLast()
        ..insert(0, selected);
    }
    return quick;
  }

  Widget _categoryTiles({required bool compact}) {
    Widget tile(CategoryOption category) => _CategoryTile(
      icon: categoryIcon(category.icon),
      label: category.name,
      color: Color(category.colorValue ?? defaultCategoryColors.last),
      selected: category.id == _categoryId,
      compact: compact,
      onTap: () {
        AppHaptics.selection();
        final clear = _categoryOptional && category.id == _categoryId;
        setState(() => _categoryId = clear ? null : category.id);
      },
    );
    final all = _CategoryTile(
      icon: Icons.grid_view_rounded,
      label: 'All',
      semanticsLabel: 'All categories',
      color: AppColors.primary,
      compact: compact,
      onTap: _pickCategory,
    );
    final tiles = _validated(
      valid: () => _categoryOptional || _categoryId != null,
      message: 'Choose a category to continue.',
      child: _whiteCard(
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 8,
            vertical: compact ? 4 : 10,
          ),
          child: compact
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        key: ValueKey('categories-$_type'),
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final category in _quickCategories)
                              SizedBox(
                                width: _compactCategoryWidth,
                                child: tile(category),
                              ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(width: _compactCategoryWidth, child: all),
                  ],
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final width =
                        (constraints.maxWidth -
                            _categoryGap * (_categoryColumns - 1)) /
                        _categoryColumns;
                    return Wrap(
                      spacing: _categoryGap,
                      runSpacing: 6,
                      children: [
                        for (final category in _quickCategories)
                          SizedBox(width: width, child: tile(category)),
                        SizedBox(width: width, child: all),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
    if (compact || !_categoryOptional || _categoryId != null) return tiles;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tiles,
        const SizedBox(height: 6),
        Text(
          'Category is optional. You can add it later.',
          style: ink(AppTextSizes.small, color: AppColors.bodyText),
        ),
      ],
    );
  }

  Future<void> _pickCategory() async {
    FocusScope.of(context).unfocus();
    final value = await showAppCategoryPicker(
      context: context,
      selected: _categoryId?.toString(),
      categories: [
        for (final c in _typeCategories)
          AppCategoryOption(
            id: '${c.id}',
            name: c.name,
            type: c.type,
            group: c.parentName,
            subtitle:
                c.name.startsWith('Other ') ||
                    c.name.startsWith('Miscellaneous')
                ? 'Use when no category fits'
                : null,
            icon: categoryIcon(c.icon),
          ),
      ],
    );
    final id = int.tryParse(value ?? '');
    if (id == null || !mounted) return;
    if (id == _liabilityPaymentCategoryId) {
      _activateDebtPayment();
      return;
    }
    setState(() => _categoryId = id);
  }

  /// Prefilled values that rarely change.
  Widget _detailsCard() {
    final account = _selectedAccount;
    final method = _allowedPaymentMethods
        .where((method) => method.id == _scannedPaymentMethodId)
        .firstOrNull;
    final showMethod = _allowedPaymentMethods.length > 1 && !_isGoalProgress;
    final showAccount = !_isTransfer && !_isDebtPayment;
    final missingAccount = showAccount && account == null && !_accountOptional;
    bool methodValid() =>
        !showMethod ||
        _type != _expense ||
        method != null ||
        _paymentMethodOptional;
    final time = TimeOfDay.fromDateTime(_date).format(context);
    final values = [
      if (showAccount)
        _DetailValue(
          icon: Icons.account_balance_wallet_outlined,
          title: _type == _income ? 'To' : 'From',
          value: account?.name,
          onTap: _pickAccount,
        ),
      if (showMethod)
        _DetailValue(
          icon: Icons.payments_outlined,
          title: _type == _income ? 'Via' : 'Paid by',
          value: method?.name,
          onTap: _pickPaymentMethod,
        ),
      _DetailValue(
        icon: Icons.calendar_today_outlined,
        title: _editing ? time : 'Date',
        value: _dateLabel(),
        semanticsValue: '${DateFormat('EEE, d MMM yyyy').format(_date)}, $time',
        onTap: _pickDateTime,
      ),
    ];
    return _validated(
      valid: () => !missingAccount && methodValid(),
      message: missingAccount
          ? 'Choose an account to continue.'
          : 'Choose a payment method to continue.',
      child: _whiteCard(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, value) in values.indexed) ...[
                if (index > 0)
                  const VerticalDivider(
                    width: 1,
                    indent: 12,
                    endIndent: 12,
                    color: AppColors.line,
                  ),
                Expanded(child: value),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _dateLabel() {
    final now = DateTime.now();
    if (DateUtils.isSameDay(_date, now)) return 'Today';
    if (DateUtils.isSameDay(_date, DateUtils.addDaysToDate(now, -1))) {
      return 'Yesterday';
    }
    return DateFormat(_date.year == now.year ? 'd MMM' : 'd MMM yy')
        .format(_date);
  }

  String get _accountTitle => _isDebtPayment
      ? 'Paid from'
      : _isGoalProgress
      ? 'Reference account'
      : _type == _income
      ? 'To account'
      : 'From account';

  String get _paymentMethodTitle =>
      _type == _income ? 'Received via' : 'Payment method';

  Future<void> _pickAccount() => _pick(
    title: _accountTitle,
    options: _accountOptions(),
    selected: _accountId,
    emptyMessage: _accountOptional
        ? 'No accounts yet. You can save this entry now and add an account later.'
        : 'No accounts available. Add an account before recording a transaction.',
    onSelected: (id) {
      _accountId = id;
      _reconcilePaymentMethod(preserveCurrent: false);
      if (_destinationType == _accountDestination && _destinationId == id) {
        _destinationId = null;
      }
    },
  );

  Future<void> _pickPaymentMethod() => _pick(
    title: _paymentMethodTitle,
    options: [
      for (final method in _allowedPaymentMethods)
        _Option(method.id, method.name, icon: Icons.payments_outlined),
    ],
    selected: _scannedPaymentMethodId,
    emptyMessage: 'No payment methods are available for this account.',
    onSelected: (id) => _scannedPaymentMethodId = id,
  );

  /// Transfers, goal progress, and debt payments: where money leaves and lands.
  Widget _movementFields() {
    final goal = _isGoalProgress;
    final account = _selectedAccount;
    final destination = _selectedDestinationAccount;
    final liability = _selectedLiability;
    final hint = goal
        ? 'Planning progress only · no money moves'
        : _isCreditCardPayment
        ? 'Card payment · not counted as another expense'
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_isTransfer) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final type in [_accountDestination, _goalDestination])
                _DetailChip(
                  icon: type == _accountDestination
                      ? Icons.account_balance_outlined
                      : Icons.flag_outlined,
                  label: type == _accountDestination
                      ? 'To an account'
                      : 'Goal progress',
                  selected: _destinationType == type,
                  onTap: () {
                    if (_destinationType == type) return;
                    setState(() {
                      _destinationType = type;
                      _destinationId = null;
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _validated(
                valid: () => _accountId != null,
                message: 'Choose an account.',
                child: _MovementTile(
                  title: _accountTitle,
                  value: account?.name,
                  icon: Icons.account_balance_wallet_outlined,
                  glyph: account?.icon,
                  onTap: _pickAccount,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(6, 22, 6, 0),
              child: Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: AppColors.muted,
              ),
            ),
            Expanded(
              child: _isDebtPayment
                  ? _validated(
                      valid: () => _liabilityId != null,
                      message: 'Select the loan or debt you are paying.',
                      child: _MovementTile(
                        title: 'Commitment',
                        value: liability?.name,
                        icon: Icons.credit_card_rounded,
                        glyph: liability == null
                            ? null
                            : liabilityTypeFor(liability.liabilityType).icon,
                        onTap: _pickLiability,
                      ),
                    )
                  : _validated(
                      valid: () => _destinationId != null,
                      message: 'Choose a destination.',
                      child: _MovementTile(
                        title: goal ? 'Goal' : 'To account',
                        value: goal
                            ? _goals
                                  .where((g) => g.id == _destinationId)
                                  .firstOrNull
                                  ?.name
                            : destination?.name,
                        icon: goal
                            ? Icons.flag_outlined
                            : Icons.account_balance_outlined,
                        glyph: destination?.icon,
                        onTap: _pickDestination,
                      ),
                    ),
            ),
          ],
        ),
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(hint, style: ink(AppTextSizes.small, color: AppColors.bodyText)),
        ],
      ],
    );
  }

  Future<void> _pickDestination() {
    final goal = _isGoalProgress;
    return _pick(
      title: goal ? 'Choose goal' : 'To account',
      selected: _destinationId,
      options: goal
          ? [
              for (final g in _goals)
                _Option(
                  g.id,
                  g.name,
                  subtitle:
                      '${formatCurrency(g.contributedAmount)} of ${formatCurrency(g.targetAmount)}',
                  icon: Icons.flag_outlined,
                ),
            ]
          : _accountOptions(destination: true),
      emptyMessage: goal
          ? 'No active goals available.'
          : 'Choose a different account to receive the transfer.',
      onSelected: (id) => _destinationId = id,
    );
  }

  Future<void> _pickLiability() => _pick(
    title: 'Which commitment are you paying?',
    options: [
      for (final l in _liabilityPaymentOptions)
        _Option(
          l.id,
          l.name,
          subtitle:
              '${formatCurrency(l.regularPaymentAmount ?? 0)} expected payment',
          icon: Icons.credit_card_rounded,
          glyph: liabilityTypeFor(l.liabilityType).icon,
        ),
    ],
    selected: _liabilityId,
    emptyMessage: 'No active commitments found. Add one first.',
    onSelected: (id) {
      _liabilityId = id;
      final expected = _selectedLiability?.regularPaymentAmount;
      if (expected != null) _amount.text = expected.toStringAsFixed(2);
    },
  );

  Widget _noteField() => TextField(
    controller: _note,
    textCapitalization: TextCapitalization.sentences,
    textInputAction: TextInputAction.done,
    style: ink(AppTextSizes.body),
    decoration: InputDecoration(
      hintText: 'Add a note (optional)',
      hintStyle: ink(AppTextSizes.label, color: AppColors.muted),
      prefixIcon: const Icon(
        Icons.edit_note_rounded,
        size: 20,
        color: AppColors.muted,
      ),
      fillColor: AppColors.fieldBackground,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
    ),
  );

  Widget _saveBar() => Material(
    color: AppColors.card,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _editorWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_saveError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      _saveError!,
                      style: ink(
                        AppTextSizes.small,
                        color: AppColors.dangerInk,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    disabledBackgroundColor: AppColors.primary.withValues(
                      alpha: .6,
                    ),
                    disabledForegroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
                  ),
                  icon: _saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          _editing ? Icons.check_rounded : Icons.add_rounded,
                          size: 22,
                        ),
                  label: Text(
                    _saving
                        ? 'Saving…'
                        : _editing
                        ? 'Save changes'
                        : _isDebtPayment
                        ? 'Record payment'
                        : _isTransfer
                        ? _isGoalProgress
                              ? 'Record goal progress'
                              : _isCreditCardPayment
                              ? 'Pay credit card'
                              : 'Save transfer'
                        : 'Add ${_type == _income ? 'income' : 'expense'}',
                    style: textStyle(
                      AppTextSizes.bodyLarge,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _loadFailure() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 40,
            color: AppColors.primary,
          ),
          const SizedBox(height: 16),
          Text(
            'Couldn’t load transaction details',
            textAlign: TextAlign.center,
            style: ink(AppTextSizes.title, weight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            _loadError!,
            textAlign: TextAlign.center,
            style: ink(AppTextSizes.label, color: AppColors.bodyText),
          ),
          const SizedBox(height: 18),
          FilledButton.tonalIcon(
            onPressed: _loadOptions,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}

Widget _whiteCard(Widget child) => Material(
  color: AppColors.card,
  borderRadius: AppRadii.card,
  clipBehavior: Clip.antiAlias,
  child: child,
);

InputDecoration _decoration(String label, String hint) => InputDecoration(
  labelText: label,
  hintText: hint,
  floatingLabelBehavior: FloatingLabelBehavior.always,
  labelStyle: ink(
    AppTextSizes.body,
    weight: FontWeight.w600,
    color: AppColors.bodyText,
  ),
  hintStyle: ink(AppTextSizes.label, color: AppColors.muted),
  fillColor: AppColors.fieldBackground,
  contentPadding: const EdgeInsets.all(16),
  errorMaxLines: 2,
);

ButtonStyle _primaryButtonStyle() => FilledButton.styleFrom(
  backgroundColor: AppColors.primary,
  minimumSize: const Size.fromHeight(50),
  shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
);

/// Small tappable choice.
class _DetailChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _DetailChip({
    required this.icon,
    required this.label,
    this.selected = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? AppColors.primaryStrong : AppColors.bodyText;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.primarySoft : AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.pill,
          side: BorderSide(
            color: selected ? AppColors.primary : AppColors.line,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: _minTouchHeight,
              maxWidth: _chipMaxWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 17, color: foreground),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ink(
                        AppTextSizes.small,
                        weight: FontWeight.w600,
                        color: selected ? foreground : AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Light category colours need depth to read on white and under white.
Color _readableCategoryColor(Color color) =>
    Color.lerp(color, AppColors.ink, .18)!;

/// One-tap category in the category's own colour.
class _CategoryTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? semanticsLabel;
  final Color color;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;
  const _CategoryTile({
    required this.icon,
    required this.label,
    this.semanticsLabel,
    required this.color,
    this.selected = false,
    required this.compact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final strong = _readableCategoryColor(color);
    final size = compact ? 40.0 : 46.0;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.card,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: selected ? strong : color.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(size * .36),
                  boxShadow: [
                    if (selected)
                      BoxShadow(
                        color: color.withValues(alpha: .4),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                  ],
                ),
                child: Icon(
                  icon,
                  size: compact ? 20 : 23,
                  color: selected ? Colors.white : strong,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: AppTextSizes.maxTabLabelTextScale),
                semanticsLabel: semanticsLabel,
                maxLines: compact ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: ink(
                  AppTextSizes.caption,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? strong : AppColors.ink,
                ).copyWith(height: 1.15),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A prefilled detail: small caption above its current value.
class _DetailValue extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? value;
  final String? semanticsValue;
  final VoidCallback onTap;
  const _DetailValue({
    required this.icon,
    required this.title,
    required this.value,
    this.semanticsValue,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: AppColors.primary),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ink(AppTextSizes.caption, color: AppColors.bodyText),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                Flexible(
                  child: Text(
                    value ?? 'Choose',
                    semanticsLabel: semanticsValue,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ink(
                      AppTextSizes.label,
                      weight: FontWeight.w600,
                      color: value == null ? AppColors.primary : AppColors.ink,
                    ),
                  ),
                ),
                const Icon(
                  Icons.expand_more_rounded,
                  size: 17,
                  color: AppColors.muted,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// One side of a transfer or debt payment.
class _MovementTile extends StatelessWidget {
  final String title;
  final String? value;
  final IconData icon;
  final String? glyph;
  final VoidCallback onTap;
  const _MovementTile({
    required this.title,
    required this.value,
    required this.icon,
    this.glyph,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: _whiteCard(
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              AppOptionIcon(
                glyph: glyph,
                fallbackIcon: icon,
                size: 32,
                iconSize: 17,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ink(
                        AppTextSizes.caption,
                        color: AppColors.bodyText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value ?? 'Choose',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ink(
                        AppTextSizes.label,
                        weight: FontWeight.w600,
                        color: value == null
                            ? AppColors.primary
                            : AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Date and time chosen together; pops with the combined value.
class _DateTimeSheet extends StatefulWidget {
  final DateTime initial;
  const _DateTimeSheet({required this.initial});

  @override
  State<_DateTimeSheet> createState() => _DateTimeSheetState();
}

class _DateTimeSheetState extends State<_DateTimeSheet> {
  late DateTime _value = widget.initial;

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_value),
    );
    if (picked == null || !mounted) return;
    setState(
      () => _value = DateTime(
        _value.year,
        _value.month,
        _value.day,
        picked.hour,
        picked.minute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final earliest = DateTime(_firstTransactionYear);
    final latest = DateTime.now().add(const Duration(days: 1));
    final initial = widget.initial;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CalendarDatePicker(
              initialDate: initial,
              firstDate: initial.isBefore(earliest) ? initial : earliest,
              lastDate: initial.isAfter(latest) ? initial : latest,
              onDateChanged: (day) => setState(
                () => _value = DateTime(
                  day.year,
                  day.month,
                  day.day,
                  _value.hour,
                  _value.minute,
                ),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule_rounded),
              title: const Text('Time'),
              trailing: Text(
                TimeOfDay.fromDateTime(_value).format(context),
                style: ink(AppTextSizes.body, weight: FontWeight.w600),
              ),
              onTap: _pickTime,
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(_value),
              style: _primaryButtonStyle(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Option {
  final int id;
  final String name;
  final String? subtitle;
  final IconData icon;
  final String? glyph;
  const _Option(
    this.id,
    this.name, {
    this.subtitle,
    required this.icon,
    this.glyph,
  });
}

class _SelectionSheet extends StatefulWidget {
  final String title;
  final List<_Option> options;
  final int? selected;
  final String emptyMessage;
  const _SelectionSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.emptyMessage,
  });

  @override
  State<_SelectionSheet> createState() => _SelectionSheetState();
}

class _SelectionSheetState extends State<_SelectionSheet> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final options = widget.options
        .where((o) => o.name.toLowerCase().contains(query))
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .65,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: ink(
                        AppTextSizes.titleLarge,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: ink(AppTextSizes.body),
                decoration: InputDecoration(
                  hintText: 'Search',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () => setState(_search.clear),
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: options.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          widget.options.isEmpty
                              ? widget.emptyMessage
                              : 'No matches. Try another search.',
                          textAlign: TextAlign.center,
                          style: ink(
                            AppTextSizes.body,
                            color: AppColors.bodyText,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        12,
                        0,
                        12,
                        MediaQuery.paddingOf(context).bottom + 20,
                      ),
                      itemCount: options.length,
                      itemBuilder: (context, index) {
                        final option = options[index];
                        final selected = option.id == widget.selected;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: AppSelectionOptionTile(
                            title: option.name,
                            subtitle: option.subtitle,
                            glyph: option.glyph,
                            fallbackIcon: option.icon,
                            selected: selected,
                            onTap: () => Navigator.of(context).pop(option.id),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
