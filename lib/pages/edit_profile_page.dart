import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../utils/haptics.dart';
import '../services/auth_api.dart';
import '../services/profile_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';
import '../constants/branding.dart';

/// Port of finora-web/src/pages/EditProfile.tsx (+ EditProfile.css).
///
/// Same fields and behavior as the web form: Full Name, Email (read-only),
/// Mobile Number, Date of Birth, Currency, Timezone, Salary Day, and Profile
/// Image URL, with a live preview. On success it pops back to Settings.

const List<({String value, String label})> _currencyOptions = [
  // Hisabniti records every amount in INR until multi-currency support exists.
  (value: 'INR', label: 'INR — Indian Rupee'),
];

const List<({String value, String label})> _timezoneOptions = [
  (value: 'Asia/Kolkata', label: 'Asia/Kolkata'),
  (value: 'Asia/Dubai', label: 'Asia/Dubai'),
  (value: 'Europe/London', label: 'Europe/London'),
  (value: 'America/New_York', label: 'America/New_York'),
  (value: 'America/Los_Angeles', label: 'America/Los_Angeles'),
];

const int _minimumSalaryCycleDay = 1;
const int _maximumSalaryCycleDay = 31;

class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _formKey = GlobalKey<FormState>();

  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _saveError;

  final _fullNameCtrl = TextEditingController();
  String _email = '';
  final _mobileCtrl = TextEditingController();
  final _profileImageCtrl = TextEditingController();
  final _salaryCycleDayCtrl = TextEditingController();
  String _currency = 'INR';
  String _timezone = 'Asia/Kolkata';
  DateTime? _dateOfBirth;
  bool _imageFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _mobileCtrl.dispose();
    _profileImageCtrl.dispose();
    _salaryCycleDayCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final profile = await getUserProfile();
      if (!mounted) return;
      setState(() {
        _fullNameCtrl.text = profile.fullName;
        _email = profile.email;
        _mobileCtrl.text = profile.mobileNumber ?? '';
        _profileImageCtrl.text = profile.profileImage ?? '';
        _salaryCycleDayCtrl.text = profile.salaryCycleDay?.toString() ?? '';
        final timezone = profile.timezone.trim();
        _currency = _currencyOptions.first.value;
        _timezone = timezone.isEmpty ? 'Asia/Kolkata' : timezone;
        final dob = profile.dateOfBirth;
        if (dob != null && dob.isNotEmpty) {
          _dateOfBirth = DateTime.tryParse(dob);
        }
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _loadError = err.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadError = 'Could not load profile');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onImageChanged(String _) {
    setState(() => _imageFailed = false);
  }

  Future<void> _pickDateOfBirth() async {
    FocusScope.of(context).unfocus();
    final today = DateTime.now();
    final first = DateTime(today.year - 100);
    final picked = await showDatePicker(
      context: context,
      initialDate: _dateOfBirth ?? DateTime(today.year - 30),
      firstDate: first,
      lastDate: today,
    );
    if (picked == null || !mounted) return;
    setState(() => _dateOfBirth = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saveError = null;
      if (_fullNameCtrl.text.trim().isEmpty) {
        _saveError = 'Full name is required';
      }
    });
    if (_saveError != null || !_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    try {
      await updateUserProfile(
        UpdateUserProfileData(
          fullName: _fullNameCtrl.text.trim(),
          mobileNumber: _mobileCtrl.text.trim().isEmpty
              ? null
              : _mobileCtrl.text.trim(),
          profileImage: _profileImageCtrl.text.trim().isEmpty
              ? null
              : _profileImageCtrl.text.trim(),
          currencyCode: _currency.trim().toUpperCase(),
          timezone: _timezone.trim(),
          salaryCycleDay: int.tryParse(_salaryCycleDayCtrl.text.trim()),
          dateOfBirth: _dateOfBirth == null ? null : _formatDate(_dateOfBirth!),
        ),
      );
      if (!mounted) return;
      AppHaptics.success();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile updated')));
      Navigator.of(context).pop(true);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = err is ApiException && err.message.isNotEmpty
            ? err.message
            : 'Could not save profile';
      });
    }
  }

  String _formatDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String get _initials {
    final name = _fullNameCtrl.text.trim();
    final words = (name.isEmpty ? (_email.split('@').firstOrNull ?? '') : name)
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return 'U';
    if (words.length > 1) {
      return '${words[0][0]}${words[1][0]}'.toUpperCase();
    }
    return words[0].substring(0, words[0].length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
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
            onPressed: _saving ? null : () => goBackOrTo(context, '/settings'),
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            'Edit Profile',
            style: textStyle(
              AppTextSizes.title,
              weight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                )
              : _form(),
        ),
        bottomNavigationBar: !_loading && !_keyboardOpen ? _saveBar() : null,
      ),
    );
  }

  bool get _keyboardOpen => MediaQuery.viewInsetsOf(context).bottom > 0;

  Widget _form() {
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _previewCard(),
              const SizedBox(height: 20),
              if (_loadError != null) ...[
                _inlineAlert(_loadError!),
                const SizedBox(height: 14),
              ],
              if (_saveError != null) ...[
                _inlineAlert(_saveError!),
                const SizedBox(height: 14),
              ],
              _whiteCard(
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Personal details',
                          style: textStyle(
                            AppTextSizes.bodyLarge,
                            weight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Keep your profile and regional preferences up to date.',
                          style: GoogleFonts.dmSans(
                            fontSize: AppTextSizes.small,
                            height: 1.4,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 18),
                        _textField(
                          controller: _fullNameCtrl,
                          label: 'Full Name',
                          hint: 'Your full name',
                          maxLength: 150,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => setState(() {}),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Full name is required'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        _textField(
                          controller: null,
                          label: 'Email',
                          hint: _email,
                          readOnly: true,
                          help: 'Email is managed by your login account.',
                        ),
                        const SizedBox(height: 14),
                        _textField(
                          controller: _mobileCtrl,
                          label: 'Mobile Number',
                          hint: '+91 98765 43210',
                          keyboardType: TextInputType.phone,
                          maxLength: 20,
                          textInputAction: TextInputAction.next,
                        ),
                        const SizedBox(height: 14),
                        _dateField(),
                        const SizedBox(height: 14),
                        _dropdownField(
                          label: 'Currency',
                          value: _currency,
                          items: _currencyOptions,
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _currency = value);
                            }
                          },
                        ),
                        const SizedBox(height: 14),
                        _dropdownField(
                          label: 'Timezone',
                          value: _timezone,
                          items: _timezoneOptions,
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _timezone = value);
                            }
                          },
                        ),
                        const SizedBox(height: 14),
                        _textField(
                          controller: _salaryCycleDayCtrl,
                          label: 'Salary Day',
                          hint: 'For example, 25',
                          help:
                              'Sets the start of your monthly money cycle. For shorter months, ${Branding.productName} uses the last day.',
                          keyboardType: TextInputType.number,
                          maxLength: 2,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => setState(() {}),
                          validator: (value) {
                            final raw = value?.trim() ?? '';
                            if (raw.isEmpty) return null;
                            final day = int.tryParse(raw);
                            if (day == null ||
                                day < _minimumSalaryCycleDay ||
                                day > _maximumSalaryCycleDay) {
                              return 'Enter a whole number from 1 to 31';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        _textField(
                          controller: _profileImageCtrl,
                          label: 'Profile Image URL',
                          hint: 'https://example.com/photo.jpg',
                          keyboardType: TextInputType.url,
                          maxLength: 500,
                          textInputAction: TextInputAction.done,
                          onChanged: _onImageChanged,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_keyboardOpen) ...[
                const SizedBox(height: 16),
                _saveButtons(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _previewCard() {
    final imageUrl = _profileImageCtrl.text.trim();
    final showImage = imageUrl.isNotEmpty && !_imageFailed;
    return _whiteCard(
      Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Container(
              width: 92,
              height: 92,
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: AppRadii.pagePanel,
                gradient: const LinearGradient(
                  colors: [AppColors.primary, AppColors.logoGradientEnd],
                ),
              ),
              child: showImage
                  ? Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      errorBuilder: (_, _, _) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && !_imageFailed) {
                            setState(() => _imageFailed = true);
                          }
                        });
                        return _initialsText();
                      },
                    )
                  : _initialsText(),
            ),
            const SizedBox(height: 14),
            Text(
              _fullNameCtrl.text.trim().isEmpty
                  ? 'Your Name'
                  : _fullNameCtrl.text.trim(),
              textAlign: TextAlign.center,
              style: textStyle(
                AppTextSizes.title,
                weight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _email.isEmpty ? 'Your email' : _email,
              textAlign: TextAlign.center,
              style: textStyle(AppTextSizes.small, color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            _previewMeta('Currency', _currency),
            const SizedBox(height: 10),
            _previewMeta('Timezone', _timezone.replaceAll('_', ' ')),
            const SizedBox(height: 10),
            _previewMeta(
              'Salary cycle',
              _salaryCycleDayCtrl.text.trim().isEmpty
                  ? 'Not set'
                  : 'Day ${_salaryCycleDayCtrl.text.trim()}',
            ),
          ],
        ),
      ),
    );
  }

  Widget _initialsText() => Center(
    child: Text(
      _initials,
      style: textStyle(
        AppTextSizes.display,
        weight: FontWeight.w700,
        color: Colors.white,
      ),
    ),
  );

  Widget _previewMeta(String label, String value) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    decoration: BoxDecoration(
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.line),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: textStyle(AppTextSizes.small, color: AppColors.muted),
        ),
        Text(
          value,
          textAlign: TextAlign.right,
          style: textStyle(
            AppTextSizes.small,
            weight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
      ],
    ),
  );

  Widget _textField({
    required TextEditingController? controller,
    required String label,
    required String hint,
    String? help,
    bool readOnly = false,
    int? maxLength,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    FormFieldValidator<String>? validator,
    ValueChanged<String>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: controller,
          readOnly: readOnly,
          maxLength: maxLength,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          onChanged: onChanged,
          validator: validator,
          style: textStyle(AppTextSizes.body, color: AppColors.ink),
          decoration: _decoration(
            label,
            hint,
          ).copyWith(enabled: !readOnly, counterText: ''),
        ),
        if (help != null) ...[
          const SizedBox(height: 6),
          Text(
            help,
            style: textStyle(AppTextSizes.small, color: AppColors.muted),
          ),
        ],
      ],
    );
  }

  Widget _dateField() {
    final dob = _dateOfBirth;
    final label = dob == null ? 'Select date of birth' : _formatDate(dob);
    return InkWell(
      onTap: _pickDateOfBirth,
      borderRadius: AppRadii.card,
      child: InputDecorator(
        decoration: _decoration('Date of Birth', 'YYYY-MM-DD'),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: textStyle(
                  AppTextSizes.body,
                  color: dob == null ? AppColors.muted : AppColors.ink,
                ),
              ),
            ),
            const Icon(
              Icons.calendar_today_outlined,
              size: 18,
              color: AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _dropdownField({
    required String label,
    required String value,
    required List<({String value, String label})> items,
    required ValueChanged<String?> onChanged,
  }) {
    // Profiles may contain currencies or IANA timezones that are not in our
    // short preset list. DropdownButtonFormField requires its current value to
    // occur exactly once in `items`; include an API-provided value so one
    // uncommon preference cannot prevent the entire form from rendering.
    final hasCurrentValue = items.any((option) => option.value == value);
    final effectiveItems = [
      if (!hasCurrentValue) (value: value, label: value.replaceAll('_', ' ')),
      ...items,
    ];

    return DropdownButtonFormField<String>(
      key: ValueKey('$label:$value'),
      initialValue: value,
      isExpanded: true,
      decoration: _decoration(label, ''),
      style: textStyle(AppTextSizes.body, color: AppColors.ink),
      items: [
        for (final option in effectiveItems)
          DropdownMenuItem(
            value: option.value,
            child: Text(
              option.label,
              overflow: TextOverflow.ellipsis,
              style: textStyle(AppTextSizes.body, color: AppColors.ink),
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }

  Widget _saveBar() {
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: SafeArea(
        top: false,
        // A plain Center expands to the maximum height offered to a Scaffold
        // bottomNavigationBar, covering the body. heightFactor keeps this bar
        // only as tall as its buttons while still centering it horizontally.
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: _saveButtons(),
          ),
        ),
      ),
    );
  }

  Widget _saveButtons() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _saving ? null : () => goBackOrTo(context, '/settings'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              side: const BorderSide(color: AppColors.fieldBorder),
              shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
            ),
            child: Text(
              'Cancel',
              style: textStyle(
                AppTextSizes.bodyLarge,
                weight: FontWeight.w600,
                color: AppColors.bodyText,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              disabledBackgroundColor: AppColors.primary.withValues(alpha: .6),
              disabledForegroundColor: Colors.white,
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
            ),
            child: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    'Save Profile',
                    style: textStyle(
                      AppTextSizes.bodyLarge,
                      weight: FontWeight.w600,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _inlineAlert(String message) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.dangerSoft,
      borderRadius: AppRadii.control,
      border: Border.all(color: AppColors.danger.withValues(alpha: 0.18)),
    ),
    child: Text(
      message,
      style: textStyle(AppTextSizes.small, color: AppColors.dangerInk),
    ),
  );

  Widget _whiteCard(Widget child) => Material(
    color: AppColors.card,
    borderRadius: AppRadii.card,
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  InputDecoration _decoration(String label, String hint) => InputDecoration(
    labelText: label,
    hintText: hint.isEmpty ? null : hint,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: textStyle(
      AppTextSizes.body,
      weight: FontWeight.w600,
      color: AppColors.bodyText,
    ),
    hintStyle: textStyle(AppTextSizes.label, color: AppColors.muted),
    filled: true,
    fillColor: AppColors.fieldBackground,
    contentPadding: const EdgeInsets.all(16),
    enabledBorder: OutlineInputBorder(
      borderRadius: AppRadii.card,
      borderSide: const BorderSide(color: AppColors.fieldBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: AppRadii.card,
      borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
    ),
    disabledBorder: OutlineInputBorder(
      borderRadius: AppRadii.card,
      borderSide: const BorderSide(color: AppColors.fieldBorder),
    ),
  );
}
