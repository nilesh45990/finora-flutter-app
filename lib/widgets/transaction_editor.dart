import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../constants/liabilities.dart';
import '../services/dashboard_api.dart';
import '../services/document_scans_api.dart';
import '../services/payments_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';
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
const _types = [
  (value: _expense, label: 'Expense', icon: Icons.north_east_rounded),
  (value: _income, label: 'Income', icon: Icons.south_west_rounded),
  (value: _transfer, label: 'Transfer', icon: Icons.swap_horiz_rounded),
];

/// Shared add/edit experience; routes retain their existing names and return
/// true after a successful save so their callers can refresh activity.
class TransactionEditor extends StatefulWidget {
  final TransactionDetail? transaction;
  final String initialType;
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
    this.initialType = _expense,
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
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  final _imagePicker = ImagePicker();
  late final TextEditingController _amount;
  late final TextEditingController _interestAmount;
  late final TextEditingController _feeAmount;
  late final TextEditingController _note;
  late final TextEditingController _description;
  late final TextEditingController _emiTenure;
  late final TextEditingController _emiInstallmentAmount;
  late final TextEditingController _emiInterestRate;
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
  bool _emiEnabled = false;
  late bool _recurring;
  int? _recurringFrequencyId;
  DateTime _recurringStartDate = DateTime.now();
  DateTime? _recurringEndDate;
  String _recurringCreateMode = _autoCreate;
  bool _loading = true;
  bool _saving = false;
  bool _submitted = false;
  String? _loadError;
  String? _saveError;
  AccessFeatureUsage? _documentScanAccess;
  bool _scanMode = false;
  bool _scanReview = false;
  bool _scanning = false;
  Uint8List? _receiptBytes;
  String? _receiptFilename;
  String? _receiptMimeType;
  DocumentScanUsage? _scanUsage;
  double? _scanConfidence;
  String? _scanError;
  String? _scanMessage;
  int? _scannedPaymentMethodId;

  bool get _editing => widget.transaction != null;
  bool get _isTransfer => _type == _transfer;
  bool get _isDebtPayment =>
      _type == _expense && _categoryId == _liabilityPaymentCategoryId;
  Color get _accent =>
      _type == _income ? AppColors.successInk : AppColors.primary;
  List<CategoryOption> get _typeCategories =>
      _categories.where((c) => c.type == _type && c.isSelectable).toList();
  LiabilityOption? get _selectedLiability =>
      _liabilities.where((item) => item.id == _liabilityId).firstOrNull;
  List<LiabilityOption> get _liabilityPaymentOptions =>
      _liabilities.where((item) {
        if (isLinkedCreditCardEmi(item.liabilityType, item.linkedAccountId)) {
          return false;
        }
        if (item.liabilityType != 'CREDIT_CARD') return item.status == 'ACTIVE';
        final hasActiveEmi = _liabilities.any(
          (candidate) =>
              candidate.status == 'ACTIVE' &&
              isLinkedCreditCardEmi(
                candidate.liabilityType,
                candidate.linkedAccountId,
              ) &&
              candidate.linkedAccountId == item.linkedAccountId,
        );
        return item.currentBalance > 0 || hasActiveEmi;
      }).toList();
  bool get _isConsolidatedCardPayment =>
      _selectedLiability?.liabilityType == 'CREDIT_CARD' &&
      _selectedLiability?.linkedAccountId != null;
  List<LiabilityOption> _activeCardEmis(LiabilityOption card) => _liabilities
      .where(
        (item) =>
            item.status == 'ACTIVE' &&
            isLinkedCreditCardEmi(item.liabilityType, item.linkedAccountId) &&
            item.linkedAccountId == card.linkedAccountId,
      )
      .toList();
  double _cardMonthlyEmi(LiabilityOption card) => _activeCardEmis(card).fold(
    0,
    (sum, item) =>
        sum +
        item.currentInstallmentDue.clamp(0, item.currentBalance).toDouble(),
  );
  double _cardStatementDue(LiabilityOption card) => creditCardStatementTotalDue(
    revolvingBalance: card.currentBalance,
    monthlyInstallments: [_cardMonthlyEmi(card)],
  );
  List<LiabilityOption> get _selectedCardEmis => !_isConsolidatedCardPayment
      ? const []
      : _activeCardEmis(_selectedLiability!);
  double get _selectedCardMonthlyEmi =>
      !_isConsolidatedCardPayment ? 0 : _cardMonthlyEmi(_selectedLiability!);
  double get _selectedCardStatementDue =>
      !_isConsolidatedCardPayment ? 0 : _cardStatementDue(_selectedLiability!);
  bool get _needsLiabilitySplit =>
      !_isConsolidatedCardPayment &&
      _selectedLiability?.repaymentModel == 'REVOLVING';
  AccountOption? get _selectedAccount =>
      _accounts.where((account) => account.id == _accountId).firstOrNull;
  bool get _isCreditCardPurchase =>
      _type == _expense && _selectedAccount?.type == 'credit_card';
  AccountOption? get _selectedDestinationAccount =>
      _destinationType == _accountDestination
      ? _accounts.where((account) => account.id == _destinationId).firstOrNull
      : null;
  bool get _isCreditCardPayment =>
      _isTransfer && _selectedDestinationAccount?.type == 'credit_card';

  void _updateEmiInstallment(String tenureValue) {
    final purchaseAmount = double.tryParse(_amount.text.trim());
    final tenure = int.tryParse(tenureValue.trim());
    if (purchaseAmount == null ||
        !purchaseAmount.isFinite ||
        purchaseAmount <= 0 ||
        tenure == null ||
        tenure <= 0) {
      return;
    }
    _emiInstallmentAmount.text = (purchaseAmount / tenure).toStringAsFixed(2);
  }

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
    final initialType = transaction?.type ?? widget.initialType;
    _type = _types.any((t) => t.value == initialType) ? initialType : _expense;
    _amount = TextEditingController(
      text:
          transaction?.amount.toStringAsFixed(2) ??
          widget.initialAmount?.toStringAsFixed(2) ??
          '',
    );
    _interestAmount = TextEditingController(text: '0');
    _feeAmount = TextEditingController(text: '0');
    _note = TextEditingController(
      text: transaction?.note ?? widget.initialNote ?? '',
    );
    _description = TextEditingController(
      text: transaction?.description ?? widget.initialDescription ?? '',
    );
    _emiTenure = TextEditingController(text: '3');
    _emiInstallmentAmount = TextEditingController();
    _emiInterestRate = TextEditingController(text: '0');
    _recurringInterval = TextEditingController(text: '1');
    _recurring = !_editing && widget.initialRecurring && _type != _transfer;
    _date = transaction != null && transaction.date > 0
        ? DateTime.fromMillisecondsSinceEpoch(transaction.date)
        : widget.initialDate ?? DateTime.now();
    _scannedPaymentMethodId = widget.initialPaymentMethodId;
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
    _interestAmount.dispose();
    _feeAmount.dispose();
    _note.dispose();
    _description.dispose();
    _emiTenure.dispose();
    _emiInstallmentAmount.dispose();
    _emiInterestRate.dispose();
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
      final accessFuture = () async {
        try {
          return await getCachedPremiumAccess() ?? await getAccessSnapshot();
        } catch (_) {
          return null;
        }
      }();
      final results = await Future.wait([
        fetchCategories(),
        fetchAccounts(),
        fetchGoalOptions(),
        fetchLiabilities(),
        accessFuture,
      ]);
      if (!mounted) return;
      setState(() {
        _categories = results[0] as List<CategoryOption>;
        _accounts = results[1] as List<AccountOption>;
        _goals = results[2] as List<GoalOption>;
        _liabilities = results[3] as List<LiabilityOption>;
        _documentScanAccess = (results[4] as AccessSnapshot?)?.documentScans;
        final transaction = widget.transaction;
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
                    widget.initialAccountId?.toString(),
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
        final requestedLiability = _liabilities
            .where((item) => item.id == _liabilityId)
            .firstOrNull;
        if (requestedLiability != null &&
            isLinkedCreditCardEmi(
              requestedLiability.liabilityType,
              requestedLiability.linkedAccountId,
            )) {
          _liabilityId = _liabilities
              .where(
                (item) =>
                    item.liabilityType == 'CREDIT_CARD' &&
                    item.linkedAccountId == requestedLiability.linkedAccountId,
              )
              .firstOrNull
              ?.id;
        }
        final selectedLiability = _liabilities
            .where((item) => item.id == _liabilityId)
            .firstOrNull;
        if (selectedLiability != null &&
            (isLinkedCreditCardEmi(
                  selectedLiability.liabilityType,
                  selectedLiability.linkedAccountId,
                ) ||
                selectedLiability.liabilityType == 'CREDIT_CARD') &&
            selectedLiability.linkedAccountId == _accountId) {
          final fundingAccounts = _accounts.where(
            (account) => account.type != 'credit_card',
          );
          _accountId =
              fundingAccounts
                  .where((account) => account.isDefault)
                  .firstOrNull
                  ?.id ??
              fundingAccounts.firstOrNull?.id;
        }
        if (selectedLiability?.liabilityType == 'CREDIT_CARD') {
          _amount.text = _selectedCardStatementDue.toStringAsFixed(2);
        }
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

  double get _remainingScanCredits =>
      _scanUsage?.remaining ?? _documentScanAccess?.remaining ?? 0;

  bool get _scanEnabled => _documentScanAccess?.enabled == true;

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
                style: _style(17, weight: FontWeight.w700),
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
      final result = await scanTransactionDocument(
        filename: filename,
        mimeType: mimeType,
        bytes: bytes,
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
        _emiEnabled = false;
        _liabilityId = null;
        _destinationId = null;
        _scannedPaymentMethodId = transaction.paymentMethodId;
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
      setState(() => _scanError = error.toString());
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _changeType(String type) {
    if (_type == type && !_isDebtPayment) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _type = type;
      _categoryId = null;
      _destinationId = null;
      _liabilityId = null;
      _emiEnabled = false;
      _scannedPaymentMethodId = null;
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
      _emiEnabled = false;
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
    final linkedEmiCardId =
        !destination &&
            _selectedLiability != null &&
            (isLinkedCreditCardEmi(
                  _selectedLiability!.liabilityType,
                  _selectedLiability!.linkedAccountId,
                ) ||
                _isConsolidatedCardPayment)
        ? _selectedLiability?.linkedAccountId
        : null;
    return [
      for (final account in _accounts)
        if ((!destination || account.id != _accountId) &&
            account.id != linkedEmiCardId)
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
    final amount = double.parse(_amount.text.trim());
    final interestAmount = _needsLiabilitySplit
        ? double.parse(_interestAmount.text.trim())
        : null;
    final feeAmount = _needsLiabilitySplit
        ? double.parse(_feeAmount.text.trim())
        : null;
    setState(() => _saving = true);
    try {
      final hasLiability = _liabilityId != null && _isDebtPayment;
      final recordsCardStatement = hasLiability && _isConsolidatedCardPayment;
      if (_editing) {
        await updateTransaction(
          widget.transaction!.id,
          amount: amount,
          type: hasLiability ? _transfer : _type,
          note: _note.text.trim(),
          description: _description.text.trim(),
          date: _date.millisecondsSinceEpoch,
          categoryId: hasLiability || _isTransfer ? null : _categoryId,
          sourceAccountId: _accountId,
          destinationId: recordsCardStatement
              ? _selectedLiability!.linkedAccountId
              : hasLiability
              ? _liabilityId
              : (_isTransfer ? _destinationId : null),
          destinationType: recordsCardStatement
              ? _accountDestination
              : hasLiability
              ? 'LIABILITY'
              : (_isTransfer ? _destinationType : null),
        );
      } else {
        await createTransactionApi(
          amount: amount,
          type: hasLiability ? _transfer : _type,
          note: _note.text.trim(),
          description: _description.text.trim().isEmpty
              ? recordsCardStatement
                    ? 'Credit card statement payment to ${_selectedLiability!.name}'
                    : null
              : _description.text.trim(),
          date: _date.millisecondsSinceEpoch,
          categoryId: hasLiability || _isTransfer ? null : _categoryId,
          sourceAccountId: _accountId,
          destinationId: recordsCardStatement
              ? _selectedLiability!.linkedAccountId
              : hasLiability
              ? _liabilityId
              : (_isTransfer ? _destinationId : null),
          destinationType: recordsCardStatement
              ? _accountDestination
              : hasLiability
              ? 'LIABILITY'
              : (_isTransfer ? _destinationType : null),
          interestAmount: interestAmount,
          feeAmount: feeAmount,
          splitSource: _needsLiabilitySplit ? 'USER_ENTERED' : null,
          emiPlan: _emiEnabled
              ? {
                  'name': _description.text.trim().isNotEmpty
                      ? _description.text.trim()
                      : _note.text.trim(),
                  'tenure_months': int.parse(_emiTenure.text.trim()),
                  'installment_amount': double.parse(
                    _emiInstallmentAmount.text.trim(),
                  ),
                  'interest_rate':
                      double.tryParse(_emiInterestRate.text.trim()) ?? 0,
                }
              : null,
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
            style: _style(18, weight: FontWeight.w700),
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
                                ? 'TRANSFER DETAILS'
                                : 'TRANSACTION DETAILS',
                          ),
                          const SizedBox(height: 10),
                          _whiteCard(
                            Column(
                              children: [
                                _accountField(),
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
                                if (!_editing &&
                                    _isDebtPayment &&
                                    _selectedLiability != null)
                                  _liabilitySplitFields(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          _amountCard(),
                          if (!_editing && _isCreditCardPurchase) ...[
                            const SizedBox(height: 16),
                            _emiCard(),
                          ],
                          if (!_editing && !_isTransfer && !_isDebtPayment) ...[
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
                                    style: _style(14),
                                    validator: (value) =>
                                        !_isDebtPayment &&
                                            (value == null ||
                                                value.trim().isEmpty)
                                        ? 'Add a short note for this transaction.'
                                        : null,
                                    decoration: _decoration(
                                      'Note',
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
                                    style: _style(14),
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
              subtitle: _scanEnabled ? 'AI powered' : 'Premium',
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
                    style: _style(12, weight: FontWeight.w700),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _style(12, color: AppColors.muted),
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
                      'PREMIUM · AI SCAN',
                      style: _style(
                        10,
                        weight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Scan a receipt',
                      style: _style(19, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'We’ll extract an editable amount, category, account, and date.',
                      style: _style(12, color: AppColors.bodyText),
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
                  style: _style(
                    10,
                    weight: FontWeight.w700,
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
                            style: _style(13, weight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'JPEG, PNG, or WebP · maximum 5 MB',
                            textAlign: TextAlign.center,
                            style: _style(12, color: AppColors.muted),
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
                            style: _style(12, weight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (_scanError != null) ...[
            const SizedBox(height: 12),
            Text(_scanError!, style: _style(12, color: AppColors.dangerInk)),
          ],
          if (_remainingScanCredits <= 0) ...[
            const SizedBox(height: 12),
            Text(
              'Your included AI credits renew with your next billing cycle.',
              style: _style(12, color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed:
                _receiptBytes == null || _scanning || _remainingScanCredits <= 0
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
                      style: _style(13, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Check the amount, category, account, date, and note before saving.',
                      style: _style(12, color: AppColors.bodyText),
                    ),
                  ],
                ),
              ),
              if (confidenceLabel != null)
                Text(
                  confidenceLabel,
                  style: _style(
                    10,
                    weight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
            ],
          ),
          if (_scanMessage != null) ...[
            const SizedBox(height: 8),
            Text(_scanMessage!, style: _style(12, color: AppColors.muted)),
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
                                  style: _style(
                                    11,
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
          style: _style(13, weight: FontWeight.w500, color: AppColors.bodyText),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _amount,
          onChanged: (_) {
            if (_isDebtPayment) setState(() {});
          },
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          textAlign: TextAlign.center,
          style: _style(
            40,
            weight: FontWeight.w700,
            color: _accent,
          ).copyWith(letterSpacing: -1),
          cursorColor: _accent,
          validator: (value) {
            final parsed = double.tryParse(value?.trim() ?? '');
            return parsed == null || !parsed.isFinite || parsed <= 0
                ? 'Enter an amount greater than zero.'
                : null;
          },
          decoration: InputDecoration(
            prefixIcon: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '₹',
                style: _style(32, weight: FontWeight.w500, color: _accent),
              ),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 32),
            hintText: '0.00',
            hintStyle: _style(
              40,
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
          style: _style(12, color: AppColors.bodyText),
        ),
      ],
    ),
  );

  Widget _emiCard() => _whiteCard(
    Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Purchase converted to EMI',
              style: _style(14, weight: FontWeight.w700),
            ),
            subtitle: Text(
              'The purchase is counted once; instalments are card payments.',
              style: _style(12, color: AppColors.muted),
            ),
            value: _emiEnabled,
            onChanged: (value) {
              setState(() {
                _emiEnabled = value;
                if (value) _recurring = false;
                if (value && _emiInstallmentAmount.text.trim().isEmpty) {
                  _updateEmiInstallment(_emiTenure.text);
                }
              });
            },
          ),
          if (_emiEnabled) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _emiTenure,
                    onChanged: _updateEmiInstallment,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Tenure (months)',
                    ),
                    validator: (value) {
                      if (!_emiEnabled) return null;
                      final tenure = int.tryParse(value?.trim() ?? '');
                      return tenure == null || tenure <= 0
                          ? 'Enter the tenure'
                          : null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _emiInstallmentAmount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Monthly instalment',
                      prefixText: '₹ ',
                    ),
                    validator: (value) {
                      if (!_emiEnabled) return null;
                      final amount = double.tryParse(value?.trim() ?? '');
                      return amount == null || amount <= 0
                          ? 'Enter the instalment'
                          : null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _emiInterestRate,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Interest % (Optional)',
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'The first due date will remain unset until it appears on the card statement.',
              style: _style(12, color: AppColors.muted),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _recurringCard() => _whiteCard(
    Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Recurring payment',
              style: _style(14, weight: FontWeight.w700),
            ),
            subtitle: Text(
              'Repeat this payment automatically or receive a reminder.',
              style: _style(12, color: AppColors.muted),
            ),
            value: _recurring,
            onChanged: (value) {
              setState(() {
                _recurring = value;
                if (value) _emiEnabled = false;
              });
            },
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
            TextFormField(
              controller: _recurringInterval,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Repeat every',
                helperText: 'Number of frequency periods',
              ),
              validator: (value) {
                if (!_recurring) return null;
                final interval = int.tryParse(value?.trim() ?? '');
                return interval == null || interval <= 0
                    ? 'Enter a number greater than zero.'
                    : null;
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
        style: _style(
          14,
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
        : _type == _income
        ? 'To account'
        : 'From account';
    return _selectionField(
      fieldKey: '$_type-source-$_accountId',
      title: title,
      value: account?.name,
      subtitle: account == null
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
          _scannedPaymentMethodId = null;
          if (_accounts.where((item) => item.id == id).firstOrNull?.type !=
              'credit_card') {
            _emiEnabled = false;
          }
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
      onTap: () => _pick(
        title: 'Choose category',
        options: [
          for (final c in _typeCategories)
            _Option(
              c.id,
              c.name,
              group: c.parentName ?? 'Custom categories',
              subtitle:
                  c.name.startsWith('Other ') ||
                      c.name.startsWith('Miscellaneous')
                  ? 'Use when no category fits'
                  : null,
              icon: categoryIcon(c.icon),
            ),
        ],
        selected: _categoryId,
        emptyMessage: 'No categories available for this transaction type.',
        onSelected: (id) {
          _categoryId = id;
          if (id != _liabilityPaymentCategoryId) _liabilityId = null;
        },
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
          _sectionLabel('LOAN OR DEBT'),
          const SizedBox(height: 10),
          _SelectionRow(
            title: 'Loan or debt',
            value: liability?.name ?? 'Select a loan or debt',
            subtitle: liability != null
                ? liability.liabilityType == 'CREDIT_CARD'
                      ? '${formatCurrency(_cardStatementDue(liability))} statement due'
                      : '${formatCurrency(liability.currentBalance)} outstanding'
                : null,
            icon: Icons.credit_card_rounded,
            glyph: liabilityIcon,
            selected: _liabilityId != null,
            onTap: () => _pick(
              title: 'Which loan or debt are you paying?',
              options: [
                for (final l in _liabilityPaymentOptions)
                  _Option(
                    l.id,
                    l.name,
                    subtitle: l.liabilityType == 'CREDIT_CARD'
                        ? '${formatCurrency(_cardStatementDue(l))} statement due · ${formatCurrency(l.currentBalance)} purchases + ${formatCurrency(_cardMonthlyEmi(l))} EMI'
                        : '${formatCurrency(l.currentBalance)} outstanding',
                    icon: Icons.credit_card_rounded,
                    glyph: liabilityTypeFor(l.liabilityType).icon,
                  ),
              ],
              selected: _liabilityId,
              emptyMessage: 'No loans or debt found. Add one first.',
              onSelected: (id) {
                _liabilityId = id;
                final selected = _liabilityPaymentOptions
                    .where((item) => item.id == id)
                    .firstOrNull;
                if (selected != null &&
                    selected.liabilityType == 'CREDIT_CARD') {
                  _amount.text = _cardStatementDue(selected).toStringAsFixed(2);
                }
                if (selected != null &&
                    (isLinkedCreditCardEmi(
                          selected.liabilityType,
                          selected.linkedAccountId,
                        ) ||
                        selected.liabilityType == 'CREDIT_CARD') &&
                    selected.linkedAccountId == _accountId) {
                  final fundingAccounts = _accounts.where(
                    (account) => account.type != 'credit_card',
                  );
                  _accountId =
                      fundingAccounts
                          .where((account) => account.isDefault)
                          .firstOrNull
                          ?.id ??
                      fundingAccounts.firstOrNull?.id;
                }
                field.didChange(id);
              },
            ),
          ),
          if (_isConsolidatedCardPayment)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
              child: Text(
                'Currently due: ${formatCurrency(_selectedLiability!.currentBalance)} in purchases and ${formatCurrency(_selectedCardMonthlyEmi)} across ${_selectedCardEmis.length} EMI${_selectedCardEmis.length == 1 ? '' : 's'}. Full or partial payment is supported.',
                style: _style(12, color: AppColors.muted),
              ),
            ),
          if (field.hasError)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Text(
                field.errorText!,
                style: _style(12, color: AppColors.dangerInk),
              ),
            ),
        ],
      ),
    );
  }

  Widget _liabilitySplitFields() => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 18),
      childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      title: Text(
        'Payment breakdown',
        style: _style(13, weight: FontWeight.w700),
      ),
      subtitle: Text(
        'Optional accounting details',
        style: _style(12, color: AppColors.muted),
      ),
      children: [
        if (_isConsolidatedCardPayment) ...[
          _allocationRow('Card purchases', _cardPurchaseAllocation()),
          _allocationRow('Current EMI dues', _cardEmiAllocation()),
          if (_cardCreditAllocation() > 0)
            _allocationRow('Card credit', _cardCreditAllocation()),
          const SizedBox(height: 8),
          Text(
            'Applied automatically to purchases first, then linked EMIs from oldest to newest.',
            style: _style(12, color: AppColors.muted),
          ),
        ] else if (_needsLiabilitySplit) ...[
          Text(
            'Enter any interest or fees from the statement. The rest reduces the borrowed amount.',
            style: _style(12, color: AppColors.muted),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _interestAmount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Interest portion',
                    prefixText: '₹ ',
                  ),
                  validator: (value) => _validateAllocationAmount(
                    value,
                    label: 'interest amount',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _feeAmount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Fee portion',
                    prefixText: '₹ ',
                  ),
                  validator: (value) {
                    final error = _validateAllocationAmount(
                      value,
                      label: 'fee amount',
                    );
                    if (error != null) return error;
                    final payment = double.tryParse(_amount.text.trim());
                    final interest = double.tryParse(
                      _interestAmount.text.trim(),
                    );
                    final fee = double.tryParse(value!.trim());
                    return payment != null &&
                            interest != null &&
                            fee != null &&
                            interest + fee >= payment
                        ? 'Interest and fees must be below the payment.'
                        : null;
                  },
                ),
              ),
            ],
          ),
        ] else
          Text(
            'Finora works out how much went toward the borrowed amount and interest. You can review the breakdown after saving.',
            style: _style(12, color: AppColors.muted),
          ),
      ],
    ),
  );

  double _enteredPaymentAmount() => double.tryParse(_amount.text.trim()) ?? 0;

  double _cardPurchaseAllocation() => !_isConsolidatedCardPayment
      ? 0
      : _enteredPaymentAmount()
            .clamp(0, _selectedLiability!.currentBalance)
            .toDouble();

  double _cardEmiAllocation() => !_isConsolidatedCardPayment
      ? 0
      : (_enteredPaymentAmount() - _cardPurchaseAllocation())
            .clamp(0, _selectedCardMonthlyEmi)
            .toDouble();

  double _cardCreditAllocation() => !_isConsolidatedCardPayment
      ? 0
      : (_enteredPaymentAmount() -
                _cardPurchaseAllocation() -
                _cardEmiAllocation())
            .clamp(0, double.infinity)
            .toDouble();

  Widget _allocationRow(String label, double amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: _style(12, color: AppColors.bodyText)),
        Text(
          formatCurrency(amount),
          style: _style(12, weight: FontWeight.w700),
        ),
      ],
    ),
  );

  String? _validateAllocationAmount(String? value, {required String label}) {
    final amount = double.tryParse(value?.trim() ?? '');
    return amount == null || !amount.isFinite || amount < 0
        ? 'Enter a valid $label.'
        : null;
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
                    type == _accountDestination ? 'To an account' : 'To a goal',
                  ),
                  selected: _destinationType == type,
                  selectedColor: AppColors.primarySoft,
                  backgroundColor: AppColors.card,
                  labelStyle: _style(
                    12,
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
          title: goal ? 'Destination goal' : 'To account',
          value: name,
          subtitle: goal
              ? 'Choose a savings goal'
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
  }) => FormField<int>(
    key: ValueKey(fieldKey),
    initialValue: id,
    autovalidateMode: _submitted
        ? AutovalidateMode.always
        : AutovalidateMode.disabled,
    validator: (value) => value == null ? missingMessage : null,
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
              style: _style(12, color: AppColors.dangerInk),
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
                      style: _style(12, color: AppColors.dangerInk),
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
                        ? _isCreditCardPayment
                              ? 'Pay credit card'
                              : 'Save transfer'
                        : 'Add ${_type == _income ? 'income' : 'expense'}',
                    style: GoogleFonts.dmSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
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
            style: _style(18, weight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            _loadError!,
            textAlign: TextAlign.center,
            style: _style(13, color: AppColors.bodyText),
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

TextStyle _style(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = AppColors.ink,
}) => GoogleFonts.dmSans(fontSize: size, fontWeight: weight, color: color);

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
    style: _style(
      10,
      weight: FontWeight.w700,
      color: AppColors.bodyText,
    ).copyWith(letterSpacing: 1.2),
  ),
);

InputDecoration _decoration(String label, String hint) => InputDecoration(
  labelText: label,
  hintText: hint,
  floatingLabelBehavior: FloatingLabelBehavior.always,
  labelStyle: _style(14, weight: FontWeight.w600, color: AppColors.bodyText),
  hintStyle: _style(13, color: AppColors.muted),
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
                Text(title, style: _style(12, color: AppColors.bodyText)),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: _style(
                    14,
                    weight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? AppColors.ink : AppColors.bodyText,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(subtitle!, style: _style(12, color: AppColors.bodyText)),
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
  final String? group;
  const _Option(
    this.id,
    this.name, {
    this.subtitle,
    this.group,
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
        .where(
          (o) =>
              o.name.toLowerCase().contains(query) ||
              (o.group?.toLowerCase().contains(query) ?? false),
        )
        .toList();
    final rows = <Object>[];
    String? previousGroup;
    for (final option in options) {
      if (option.group != null && option.group != previousGroup) {
        rows.add(_OptionGroup(option.group!));
      }
      rows.add(option);
      previousGroup = option.group;
    }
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
                      style: _style(20, weight: FontWeight.w700),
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
                style: _style(14),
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
                          style: _style(14, color: AppColors.bodyText),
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
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        if (row is _OptionGroup) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
                            child: Text(
                              row.name.toUpperCase(),
                              style: _style(
                                10,
                                weight: FontWeight.w800,
                                color: AppColors.muted,
                              ).copyWith(letterSpacing: 1.1),
                            ),
                          );
                        }
                        final option = row as _Option;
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

class _OptionGroup {
  final String name;

  const _OptionGroup(this.name);
}
