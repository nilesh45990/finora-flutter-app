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
const _accountDestination = 'ACCOUNT';
const _goalDestination = 'GOAL';
const _liabilityDestination = 'LIABILITY';
const _liabilityPaymentCategoryId = 10;
const _editorWidth = 560.0;
const _firstTransactionYear = 2020;
const _autoCreate = 'AUTO_CREATE';
const _reminder = 'REMINDER';
const _recurringFrequencies = [
  (id: 1, name: 'Daily'),
  (id: 2, name: 'Weekly'),
  (id: 3, name: 'Monthly'),
  (id: 4, name: 'Yearly'),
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
  bool get _isTransfer => _type == _transfer;
  bool get _isGoalProgress =>
      _isTransfer && _destinationType == _goalDestination;
  bool get _isDebtPayment =>
      _type == _expense && _categoryId == _liabilityPaymentCategoryId;
  Color get _accent =>
      _type == _income ? AppColors.successInk : AppColors.primary;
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
    _recurringFrequencyId = recurringTemplate?.recurringFrequencyId;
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
                  : _captureDefaults.categoryIdFor(_type)?.toString()),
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
      if (!scan) _resetScan();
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
            ? 'A recent result for this image was reused without another charge.'
            : result.usage.charged == null
            ? 'Receipt scanned. Check every field before saving.'
            : 'Receipt scanned using ${result.usage.charged!.toStringAsFixed(3)} AI credits.';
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
    FocusScope.of(context).unfocus();
    setState(() {
      _type = type;
      _categoryId = _knownId(
        _typeCategories.map((category) => category.id),
        _captureDefaults.categoryIdFor(type)?.toString(),
      );
      _accountId =
          _knownId(
            _accounts.map((account) => account.id),
            _captureDefaults.accountIdFor(type)?.toString(),
          ) ??
          _accountId;
      _destinationId = null;
      _liabilityId = null;
      _scannedPaymentMethodId = _captureDefaults.paymentMethodIdFor(type);
      _reconcilePaymentMethod(preserveCurrent: false);
      if (type == _transfer) _recurring = false;
      _submitted = false;
      _saveError = null;
    });
  }

  void _activateDebtPayment() {
    FocusScope.of(context).unfocus();
    setState(() {
      _type = _expense;
      _categoryId = _liabilityPaymentCategoryId;
      _destinationType = _liabilityDestination;
      _destinationId = null;
      _liabilityId = null;
      _scannedPaymentMethodId = null;
      _recurring = false;
      _submitted = false;
      _saveError = null;
    });
  }

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final earliest = DateTime(_firstTransactionYear);
    final latest = DateTime.now().add(const Duration(days: 1));
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _date.isBefore(earliest) ? _date : earliest,
      lastDate: _date.isAfter(latest) ? _date : latest,
    );
    if (picked == null || !mounted) return;
    setState(
      () => _date = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _date.hour,
        _date.minute,
      ),
    );
  }

  Future<void> _pickTime() async {
    FocusScope.of(context).unfocus();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_date),
    );
    if (picked == null || !mounted) return;
    setState(
      () => _date = DateTime(
        _date.year,
        _date.month,
        _date.day,
        picked.hour,
        picked.minute,
      ),
    );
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
      if (_editing) {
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
        );
        await saveTransactionCaptureDefaults(
          type: _type,
          accountId: _accountId!,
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
            _editing
                ? 'Transaction updated'
                : hasLiability
                ? 'Payment recorded'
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
          surfaceTintColor: Colors.transparent,
          elevation: 0,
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
                : _scanMode && _scanReview
                ? 'Review scanned transaction'
                : _isDebtPayment
                ? 'Record debt payment'
                : 'New transaction',
            style: ink(AppTextSizes.title, weight: FontWeight.w600),
          ),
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
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _editorWidth),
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
                        if (!_editing) ...[
                          _entryModeSelector(),
                          const SizedBox(height: 16),
                        ],
                        if (_scanMode && !_scanReview)
                          _receiptScanner()
                        else ...[
                          if (_scanMode) ...[
                            _scanReviewBanner(),
                            const SizedBox(height: 16),
                          ],
                          _typeSelector(),
                          const SizedBox(height: 16),
                          _dateTimeCard(),
                          const SizedBox(height: 20),
                          _sectionLabel(
                            _isDebtPayment
                                ? 'PAYMENT DETAILS'
                                : _isTransfer
                                ? _isGoalProgress
                                      ? 'GOAL PROGRESS'
                                      : 'TRANSFER DETAILS'
                                : 'TRANSACTION DETAILS',
                          ),
                          const SizedBox(height: 10),
                          _whiteCard(
                            Column(
                              children: [
                                _accountField(),
                                if (_allowedPaymentMethods.length > 1 &&
                                    !_isGoalProgress) ...[
                                  const Divider(
                                    height: 1,
                                    indent: 62,
                                    color: AppColors.line,
                                  ),
                                  _paymentMethodField(),
                                ],
                                const Divider(
                                  height: 1,
                                  indent: 62,
                                  color: AppColors.line,
                                ),
                                if (_isTransfer && !_isDebtPayment)
                                  _destinationFields()
                                else if (!_isDebtPayment)
                                  _categoryField(),
                                if (_isDebtPayment) _buildLiabilityField(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          _amountCard(),
                          if (_type == _expense && !_isDebtPayment) ...[
                            const SizedBox(height: 16),
                            _budgetExclusionCard(),
                          ],
                          if ((!_editing ||
                                  widget.transaction!.recurringTemplate !=
                                      null) &&
                              !_isTransfer &&
                              !_isDebtPayment) ...[
                            const SizedBox(height: 16),
                            _recurringCard(),
                          ],
                          const SizedBox(height: 24),
                          _sectionLabel('A LITTLE CONTEXT'),
                          const SizedBox(height: 10),
                          _whiteCard(
                            Padding(
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  TextFormField(
                                    controller: _note,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    textInputAction: TextInputAction.next,
                                    style: ink(AppTextSizes.body),
                                    decoration: _decoration(
                                      'Note (optional)',
                                      _isTransfer
                                          ? 'e.g. Monthly savings'
                                          : _type == _income
                                          ? 'e.g. September salary'
                                          : 'e.g. Lunch with the team',
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  TextFormField(
                                    controller: _description,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    minLines: 2,
                                    maxLines: 4,
                                    style: ink(AppTextSizes.body),
                                    decoration: _decoration(
                                      'Description (optional)',
                                      'Anything else you’d like to remember',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (keyboardOpen) _saveBar(),
      ],
    );
  }

  Widget _budgetExclusionCard() => _whiteCard(
    SwitchListTile.adaptive(
      value: _excludeFromBudget,
      onChanged: (value) => setState(() => _excludeFromBudget = value),
      secondary: const Icon(
        Icons.pie_chart_outline_rounded,
        color: AppColors.primary,
      ),
      title: Text(
        'Exclude from budget spending',
        style: ink(AppTextSizes.body, weight: FontWeight.w600),
      ),
      subtitle: Text(
        'The expense still changes your account balance and reports.',
        style: ink(AppTextSizes.small, color: AppColors.muted),
      ),
      activeTrackColor: AppColors.primary,
    ),
  );

  Widget _entryModeSelector() => _whiteCard(
    Padding(
      padding: const EdgeInsets.all(5),
      child: Row(
        children: [
          Expanded(
            child: _entryModeButton(
              selected: !_scanMode,
              icon: Icons.edit_outlined,
              title: 'Enter manually',
              subtitle: 'Fill transaction details',
              onTap: () => _selectEntryMode(false),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _entryModeButton(
              selected: _scanMode,
              icon: _scanEnabled
                  ? Icons.document_scanner_outlined
                  : Icons.lock_outline_rounded,
              title: 'Scan receipt',
              subtitle: _scanEnabled
                  ? '${_remainingScanCredits.toStringAsFixed(1)} AI credits left'
                  : 'Premium',
              onTap: () => _selectEntryMode(true),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _entryModeButton({
    required bool selected,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => Material(
    color: selected ? AppColors.primarySoft : Colors.transparent,
    borderRadius: AppRadii.card,
    child: InkWell(
      onTap: onTap,
      borderRadius: AppRadii.card,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: selected ? AppColors.primary : AppColors.muted,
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
                    style: ink(AppTextSizes.small, weight: FontWeight.w600),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ink(AppTextSizes.small, color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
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
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.primary.withValues(alpha: .18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.auto_awesome_outlined,
                size: 21,
                color: AppColors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI-generated draft — please review',
                      style: ink(AppTextSizes.label, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Check the amount, category, account, date, and note before saving.',
                      style: ink(AppTextSizes.small, color: AppColors.bodyText),
                    ),
                  ],
                ),
              ),
              if (confidenceLabel != null)
                Text(
                  confidenceLabel,
                  style: ink(
                    AppTextSizes.caption,
                    weight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
            ],
          ),
          if (_scanMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _scanMessage!,
              style: ink(AppTextSizes.small, color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _scanning
                  ? null
                  : () => setState(() {
                      _scanReview = false;
                      _scanError = null;
                    }),
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Change receipt'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _typeSelector() {
    final modes = [
      ..._types,
      (
        value: 'debt_payment',
        label: 'Debt payment',
        icon: Icons.receipt_long_rounded,
      ),
    ];
    return _whiteCard(
      Padding(
        padding: const EdgeInsets.all(5),
        child: Row(
          children: [
            for (final type in modes)
              Expanded(
                child: Builder(
                  builder: (context) {
                    final selected = type.value == 'debt_payment'
                        ? _isDebtPayment
                        : _type == type.value && !_isDebtPayment;
                    return Semantics(
                      selected: selected,
                      child: Material(
                        color: selected ? _accent : Colors.transparent,
                        borderRadius: AppRadii.card,
                        child: InkWell(
                          onTap: () => type.value == 'debt_payment'
                              ? _activateDebtPayment()
                              : _changeType(type.value),
                          borderRadius: AppRadii.card,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 2,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  type.icon,
                                  size: 20,
                                  color: selected
                                      ? Colors.white
                                      : AppColors.bodyText,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  type.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: ink(
                                    AppTextSizes.caption,
                                    weight: FontWeight.w600,
                                    color: selected
                                        ? Colors.white
                                        : AppColors.bodyText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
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

  Widget _amountCard() => Container(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
    decoration: BoxDecoration(
      color: _type == _income
          ? AppColors.successSoft
          : AppColors.primarySoft.withValues(alpha: .6),
      borderRadius: AppRadii.pagePanel,
    ),
    child: Column(
      children: [
        Text(
          _isDebtPayment
              ? 'Amount paid'
              : _isTransfer
              ? 'Amount to transfer'
              : _type == _income
              ? 'Amount received'
              : 'How much did you spend?',
          style: ink(
            AppTextSizes.label,
            weight: FontWeight.w500,
            color: AppColors.bodyText,
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _amount,
          onChanged: (_) {
            if (_isDebtPayment) setState(() {});
          },
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [AmountInputFormatter()],
          textInputAction: TextInputAction.done,
          textAlign: TextAlign.center,
          style: ink(
            AppTextSizes.hero,
            weight: FontWeight.w600,
            color: _accent,
          ).copyWith(letterSpacing: -1),
          cursorColor: _accent,
          validator: (value) {
            return parseAmountInput(value ?? '') == null
                ? 'Enter an amount greater than zero.'
                : null;
          },
          decoration: InputDecoration(
            prefixIcon: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '₹',
                style: ink(
                  AppTextSizes.displayLarge,
                  weight: FontWeight.w500,
                  color: _accent,
                ),
              ),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 32),
            hintText: '0.00',
            hintStyle: ink(
              AppTextSizes.hero,
              weight: FontWeight.w600,
              color: _accent.withValues(alpha: .35),
            ),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            errorBorder: InputBorder.none,
            focusedErrorBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            errorMaxLines: 2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'INR · Indian rupee',
          style: ink(AppTextSizes.small, color: AppColors.bodyText),
        ),
      ],
    ),
  );

  Widget _recurringCard() => _whiteCard(
    Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_editing)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.update_rounded),
              title: Text(
                'Recurring schedule',
                style: ink(AppTextSizes.body, weight: FontWeight.w600),
              ),
              subtitle: Text(
                'Changes here apply to this payment and all future payments.',
                style: ink(AppTextSizes.small, color: AppColors.muted),
              ),
            )
          else
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Recurring payment',
                style: ink(AppTextSizes.body, weight: FontWeight.w600),
              ),
              subtitle: Text(
                'Repeat this payment automatically or receive a reminder.',
                style: ink(AppTextSizes.small, color: AppColors.muted),
              ),
              value: _recurring,
              onChanged: (value) => setState(() => _recurring = value),
            ),
          if (_recurring) ...[
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              initialValue: _recurringFrequencyId,
              decoration: const InputDecoration(labelText: 'Frequency'),
              items: [
                for (final frequency in _recurringFrequencies)
                  DropdownMenuItem(
                    value: frequency.id,
                    child: Text(frequency.name),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => _recurringFrequencyId = value),
              validator: (value) => _recurring && value == null
                  ? 'Choose how often this payment repeats.'
                  : null,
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
                if (value != null) {
                  setState(() => _recurringInterval.text = '$value');
                }
              },
            ),
            const SizedBox(height: 14),
            _recurringDateField(
              label: 'Start date',
              value: _recurringStartDate,
              onTap: _pickRecurringStartDate,
            ),
            const SizedBox(height: 14),
            _recurringDateField(
              label: 'End date (optional)',
              value: _recurringEndDate,
              onTap: _pickRecurringEndDate,
              onClear: _recurringEndDate == null
                  ? null
                  : () => setState(() => _recurringEndDate = null),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _recurringCreateMode,
              decoration: const InputDecoration(labelText: 'Create mode'),
              items: const [
                DropdownMenuItem(
                  value: _autoCreate,
                  child: Text('Auto create'),
                ),
                DropdownMenuItem(value: _reminder, child: Text('Reminder')),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _recurringCreateMode = value);
                }
              },
            ),
          ],
        ],
      ),
    ),
  );

  String _recurringIntervalLabel(int interval) {
    final frequency = _recurringFrequencies
        .where((item) => item.id == _recurringFrequencyId)
        .firstOrNull;
    final unit = (frequency?.name ?? 'period').toLowerCase();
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

  Future<void> _pickRecurringStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _recurringStartDate,
      firstDate: DateTime(_firstTransactionYear),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _recurringStartDate = picked;
      if (_recurringEndDate?.isBefore(picked) == true) {
        _recurringEndDate = null;
      }
    });
  }

  Future<void> _pickRecurringEndDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _recurringEndDate ?? _recurringStartDate,
      firstDate: _recurringStartDate,
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked != null && mounted) {
      setState(() => _recurringEndDate = picked);
    }
  }

  Widget _accountField() {
    final account = _accounts.where((a) => a.id == _accountId).firstOrNull;
    final title = _isDebtPayment
        ? 'Paid from'
        : _isGoalProgress
        ? 'Reference account'
        : _type == _income
        ? 'To account'
        : 'From account';
    return _selectionField(
      fieldKey: '$_type-source-$_accountId',
      title: title,
      value: account?.name,
      subtitle: _isGoalProgress
          ? 'For context only · balance will not change'
          : account == null
          ? 'Choose an account'
          : _accountBalanceLabel(account),
      icon: Icons.account_balance_wallet_outlined,
      glyph: account?.icon,
      id: _accountId,
      missingMessage: 'Choose an account to continue.',
      onTap: () => _pick(
        title: title,
        options: _accountOptions(),
        selected: _accountId,
        emptyMessage: 'No accounts available. Add an account before recording a transaction.',
        onSelected: (id) {
          _accountId = id;
          _reconcilePaymentMethod(preserveCurrent: false);
          if (_destinationType == _accountDestination && _destinationId == id) {
            _destinationId = null;
          }
        },
      ),
    );
  }

  Widget _categoryField() {
    final category = _typeCategories
        .where((c) => c.id == _categoryId)
        .firstOrNull;
    return _selectionField(
      fieldKey: '$_type-category-$_categoryId',
      title: 'Category',
      value: category?.displayName,
      subtitle: _type == _income
          ? 'Choose an income category'
          : 'Choose a spending category',
      icon: categoryIcon(category?.icon),
      id: _categoryId,
      missingMessage: 'Choose a category to continue.',
      onTap: () async {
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
        setState(() {
          _categoryId = id;
          if (id != _liabilityPaymentCategoryId) _liabilityId = null;
        });
      },
    );
  }

  Widget _paymentMethodField() {
    final selectedMethod = _allowedPaymentMethods
        .where((method) => method.id == _scannedPaymentMethodId)
        .firstOrNull;
    final title = _type == _income ? 'Received via' : 'Payment method';
    return _selectionField(
      fieldKey: '$_type-payment-method-$_accountId-$_scannedPaymentMethodId',
      title: title,
      value: selectedMethod?.name,
      subtitle: _type == _income
          ? 'Choose how the money was received'
          : 'Choose a payment method',
      icon: Icons.payments_outlined,
      id: _scannedPaymentMethodId,
      missingMessage: 'Choose a payment method to continue.',
      requiredValue: _type == _expense,
      onTap: () => _pick(
        title: title,
        options: [
          for (final method in _allowedPaymentMethods)
            _Option(method.id, method.name, icon: Icons.payments_outlined),
        ],
        selected: _scannedPaymentMethodId,
        emptyMessage: 'No payment methods are available for this account.',
        onSelected: (id) => _scannedPaymentMethodId = id,
      ),
    );
  }

  Widget _buildLiabilityField() {
    final liability = _liabilities
        .where((l) => l.id == _liabilityId)
        .firstOrNull;
    final liabilityIcon = liability == null
        ? null
        : liabilityTypeFor(liability.liabilityType).icon;
    return FormField<int>(
      key: const ValueKey('_liability'),
      initialValue: _liabilityId,
      autovalidateMode: _submitted
          ? AutovalidateMode.always
          : AutovalidateMode.disabled,
      validator: (value) =>
          _categoryId == _liabilityPaymentCategoryId && value == null
          ? 'Select the loan or debt you are paying.'
          : null,
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('PAYMENT COMMITMENT'),
          const SizedBox(height: 10),
          _SelectionRow(
            title: 'Commitment',
            value: liability?.name ?? 'Select a commitment',
            subtitle: liability != null
                ? '${formatCurrency(liability.regularPaymentAmount ?? 0)} expected payment'
                : null,
            icon: Icons.credit_card_rounded,
            glyph: liabilityIcon,
            selected: _liabilityId != null,
            onTap: () => _pick(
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
                final selected = _liabilityPaymentOptions
                    .where((item) => item.id == id)
                    .firstOrNull;
                if (selected?.regularPaymentAmount != null) {
                  _amount.text = selected!.regularPaymentAmount!
                      .toStringAsFixed(2);
                }
                field.didChange(id);
              },
            ),
          ),
          if (field.hasError)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Text(
                field.errorText!,
                style: ink(AppTextSizes.small, color: AppColors.dangerInk),
              ),
            ),
        ],
      ),
    );
  }

  Widget _destinationFields() {
    final goal = _destinationType == _goalDestination;
    final selectedAccount = goal
        ? null
        : _accounts.where((a) => a.id == _destinationId).firstOrNull;
    final name = goal
        ? _goals.where((g) => g.id == _destinationId).firstOrNull?.name
        : selectedAccount?.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 4),
          child: Wrap(
            spacing: 8,
            children: [
              for (final type in [_accountDestination, _goalDestination])
                ChoiceChip(
                  label: Text(
                    type == _accountDestination
                        ? 'To an account'
                        : 'Goal progress',
                  ),
                  selected: _destinationType == type,
                  selectedColor: AppColors.primarySoft,
                  backgroundColor: AppColors.card,
                  labelStyle: ink(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
                    color: _destinationType == type
                        ? AppColors.primaryStrong
                        : AppColors.bodyText,
                  ),
                  side: BorderSide(
                    color: _destinationType == type
                        ? AppColors.primarySoft
                        : AppColors.line,
                  ),
                  onSelected: (_) {
                    if (_destinationType == type) return;
                    setState(() {
                      _destinationType = type;
                      _destinationId = null;
                    });
                  },
                ),
            ],
          ),
        ),
        _selectionField(
          fieldKey: '$_destinationType-destination-$_destinationId',
          title: goal ? 'Goal' : 'To account',
          value: name,
          subtitle: goal
              ? 'Planning progress only · no money moves'
              : selectedAccount?.type == 'credit_card'
              ? 'Card payment · not counted as another expense'
              : 'Choose the receiving account',
          icon: goal ? Icons.flag_outlined : Icons.account_balance_outlined,
          glyph: selectedAccount?.icon,
          id: _destinationId,
          missingMessage: 'Choose a destination to continue.',
          onTap: () => _pick(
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
          ),
        ),
      ],
    );
  }

  Widget _selectionField({
    required String fieldKey,
    required String title,
    required String? value,
    required String subtitle,
    required IconData icon,
    String? glyph,
    required int? id,
    required String missingMessage,
    required VoidCallback onTap,
    bool requiredValue = true,
  }) => FormField<int>(
    key: ValueKey(fieldKey),
    initialValue: id,
    autovalidateMode: _submitted
        ? AutovalidateMode.always
        : AutovalidateMode.disabled,
    validator: (value) =>
        requiredValue && value == null ? missingMessage : null,
    builder: (field) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SelectionRow(
          title: title,
          value: value ?? subtitle,
          subtitle: value != null && title.contains('account')
              ? subtitle
              : null,
          icon: icon,
          glyph: glyph,
          selected: value != null,
          onTap: onTap,
        ),
        if (field.hasError)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Text(
              field.errorText!,
              style: ink(AppTextSizes.small, color: AppColors.dangerInk),
            ),
          ),
      ],
    ),
  );

  Widget _dateTimeCard() => _whiteCard(
    Column(
      children: [
        _SelectionRow(
          title: 'Date',
          value: DateFormat('EEE, d MMM yyyy').format(_date),
          icon: Icons.calendar_today_outlined,
          selected: true,
          onTap: _pickDate,
        ),
        const Divider(height: 1, indent: 62, color: AppColors.line),
        _SelectionRow(
          title: 'Time',
          value: TimeOfDay.fromDateTime(_date).format(context),
          icon: Icons.schedule_rounded,
          selected: true,
          onTap: _pickTime,
        ),
      ],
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

Widget _sectionLabel(String label) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 4),
  child: Text(
    label,
    style: ink(
      AppTextSizes.caption,
      weight: FontWeight.w600,
      color: AppColors.bodyText,
    ).copyWith(letterSpacing: 1.2),
  ),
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

class _SelectionRow extends StatelessWidget {
  final String title;
  final String value;
  final String? subtitle;
  final IconData icon;
  final String? glyph;
  final bool selected;
  final VoidCallback onTap;
  const _SelectionRow({
    required this.title,
    required this.value,
    this.subtitle,
    required this.icon,
    this.glyph,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
      child: Row(
        children: [
          AppOptionIcon(
            glyph: glyph,
            fallbackIcon: icon,
            size: 36,
            backgroundColor: AppColors.primarySoft.withValues(alpha: .6),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: ink(AppTextSizes.small, color: AppColors.bodyText),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: ink(
                    AppTextSizes.body,
                    weight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? AppColors.ink : AppColors.bodyText,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: ink(AppTextSizes.small, color: AppColors.bodyText),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: AppColors.muted,
          ),
        ],
      ),
    ),
  );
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
