import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mime/mime.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/driver_application/data/become_driver_repository.dart';
import 'package:ridex/features/driver_application/presentation/providers/become_driver_provider.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_history_icons.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:storage_client/storage_client.dart';

/// Heritage 3-step Become a Driver application flow.
///
/// Step 1: Personal & License details (National ID, license number, city)
/// Step 2: Vehicle details (make, model, year, color, plate number)
/// Step 3: Review summary & Submit via [BecomeDriverRepository]
class BecomeDriverScreen extends ConsumerStatefulWidget {
  const BecomeDriverScreen({super.key});

  @override
  ConsumerState<BecomeDriverScreen> createState() => _BecomeDriverScreenState();
}

class _BecomeDriverScreenState extends ConsumerState<BecomeDriverScreen> {
  static final _platePattern =
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9 -]*[A-Za-z0-9]$');

  int _step = 0; // 0, 1, 2
  bool _submitting = false;
  DriverApplicationResult? _submittedResult;
  String? _errorMessage;

  final _nationalIdController = TextEditingController();
  final _licenseController = TextEditingController();
  final _cityController = TextEditingController(text: 'Amman');

  final _makeController = TextEditingController();
  final _modelController = TextEditingController();
  final _yearController = TextEditingController();
  final _colorController = TextEditingController();
  final _plateController = TextEditingController();
  final _seatsController = TextEditingController(text: '4');
  String _vehicleType = 'economy';
  String? _licenseObjectKey;
  String? _registrationObjectKey;
  String? _licenseFileName;
  String? _registrationFileName;

  @override
  void dispose() {
    _nationalIdController.dispose();
    _licenseController.dispose();
    _cityController.dispose();
    _makeController.dispose();
    _modelController.dispose();
    _yearController.dispose();
    _colorController.dispose();
    _plateController.dispose();
    _seatsController.dispose();
    super.dispose();
  }

  bool get _isArabic =>
      Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

  String? _validateStep1() {
    final isAr = _isArabic;
    final nationalId = _nationalIdController.text.trim();
    final license = _licenseController.text.trim();
    final city = _cityController.text.trim();

    if (nationalId.length < 4 || nationalId.length > 40) {
      return isAr
          ? 'يرجى إدخال رقم وطني صحيح (4 إلى 40 حرفاً).'
          : 'Enter a valid national ID (4 to 40 characters).';
    }
    if (license.length < 4 || license.length > 40) {
      return isAr
          ? 'يرجى إدخال رقم رخصة قيادة صحيح (4 إلى 40 حرفاً).'
          : 'Enter a valid driver license number (4 to 40 characters).';
    }
    if (city.length < 2 || city.length > 80) {
      return isAr ? 'يرجى إدخال اسم المدينة.' : 'Enter your city.';
    }
    return null;
  }

  String? _validateStep2() {
    final isAr = _isArabic;
    final make = _makeController.text.trim();
    final model = _modelController.text.trim();
    final yearRaw = _yearController.text.trim();
    final color = _colorController.text.trim();
    final plate = _plateController.text.trim().toUpperCase();

    if (make.isEmpty) {
      return isAr
          ? 'يرجى إدخال الشركة المصنعة للمركبة.'
          : 'Enter the vehicle make.';
    }
    if (model.isEmpty) {
      return isAr ? 'يرجى إدخال طراز المركبة.' : 'Enter the vehicle model.';
    }
    final year = int.tryParse(yearRaw);
    if (year == null || year < 1990 || year > 2100) {
      return isAr
          ? 'يرجى إدخال سنة صنع صحيحة (1990 إلى 2100).'
          : 'Enter a valid manufacturing year (1990 to 2100).';
    }
    if (color.isEmpty) {
      return isAr ? 'يرجى إدخال لون المركبة.' : 'Enter the vehicle color.';
    }
    if (plate.length < 3 ||
        plate.length > 32 ||
        !_platePattern.hasMatch(plate)) {
      return isAr
          ? 'يرجى إدخال رقم لوحة صحيح (حروف وأرقام إنجليزية أو شرطة).'
          : 'Enter a valid plate number (letters, digits, spaces, or dashes).';
    }
    final seats = int.tryParse(_seatsController.text.trim());
    if (seats == null || seats < 1 || seats > 12) {
      return isAr
          ? 'يرجى إدخال سعة ركاب صحيحة.'
          : 'Enter a valid seat capacity.';
    }
    if (_licenseObjectKey == null || _registrationObjectKey == null) {
      return isAr
          ? 'يرجى تحميل رخصة القيادة ورخصة المركبة.'
          : 'Upload both the driver license and vehicle registration.';
    }
    return null;
  }

  void _nextStep() {
    final error = _step == 0 ? _validateStep1() : _validateStep2();
    if (error != null) {
      setState(() => _errorMessage = error);
      return;
    }
    setState(() {
      _errorMessage = null;
      _step = (_step + 1).clamp(0, 2);
    });
  }

  void _previousStep() {
    if (_step > 0) {
      setState(() {
        _errorMessage = null;
        _step--;
      });
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      context.go('/rider/profile');
    }
  }

  String _failureMessage(BecomeDriverFailureReason reason) {
    final isAr = _isArabic;
    return switch (reason) {
      BecomeDriverFailureReason.rpcNotDeployed => isAr
          ? 'خدمة تقديم طلبات السائقين غير مفعّلة على الخادم بعد. يرجى المحاولة لاحقاً بعد تحديث قاعدة البيانات.'
          : 'Driver application service is not yet deployed on the backend. Please try again after the database update.',
      BecomeDriverFailureReason.unauthorized => isAr
          ? 'انتهت صلاحية الجلسة أو ليس لديك صلاحية للتقديم حالياً.'
          : 'Your session has expired or you are not authorized to apply right now.',
      BecomeDriverFailureReason.duplicatePlate => isAr
          ? 'رقم لوحة المركبة مسجّل مسبقاً في النظام.'
          : 'This plate number is already registered in the system.',
      BecomeDriverFailureReason.validation => isAr
          ? 'يرجى التحقق من صحة جميع الحقول والمحاولة مرة أخرى.'
          : 'Please check all fields and try again.',
      BecomeDriverFailureReason.unavailable => isAr
          ? 'تعذر إرسال الطلب حالياً. تحقق من اتصالك وحاول مرة أخرى.'
          : 'Could not submit your application right now. Check your connection and try again.',
    };
  }

  Future<void> _submit() async {
    final step1Err = _validateStep1();
    if (step1Err != null) {
      setState(() {
        _step = 0;
        _errorMessage = step1Err;
      });
      return;
    }
    final step2Err = _validateStep2();
    if (step2Err != null) {
      setState(() {
        _step = 1;
        _errorMessage = step2Err;
      });
      return;
    }

    final repo = ref.read(becomeDriverRepositoryProvider);
    if (repo == null) {
      setState(() {
        _errorMessage = _isArabic
            ? 'يتطلب إرسال الطلب جلسة راكب متصلة بالخادم.'
            : 'Submitting an application requires an active connected Rider session.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      final result = await repo.submit(
        DriverApplicationSubmission(
          nationalId: _nationalIdController.text.trim(),
          licenseNumber: _licenseController.text.trim(),
          city: _cityController.text.trim(),
          vehicleMake: _makeController.text.trim(),
          vehicleModel: _modelController.text.trim(),
          vehicleYear: int.parse(_yearController.text.trim()),
          vehicleColor: _colorController.text.trim(),
          plateNumber: _plateController.text.trim().toUpperCase(),
          vehicleType: _vehicleType,
          seatCapacity: int.parse(_seatsController.text.trim()),
          licenseObjectKey: _licenseObjectKey!,
          registrationObjectKey: _registrationObjectKey!,
        ),
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submittedResult = result;
      });
    } on BecomeDriverException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = _failureMessage(e.reason);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = _failureMessage(BecomeDriverFailureReason.unavailable);
      });
    }
  }

  Future<void> _pickAndUpload({required bool license}) async {
    final client = ref.read(supabaseClientProvider);
    final user = ref.read(sessionControllerProvider).user;
    if (client == null ||
        user == null ||
        client.auth.currentUser?.id != user.id) {
      setState(
          () => _errorMessage = 'An authenticated Rider session is required.');
      return;
    }
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
        withData: true,
        allowMultiple: false,
      );
      if (result == null || result.files.single.bytes == null) return;
      final file = result.files.single;
      if (file.size > 10 * 1024 * 1024) {
        setState(
            () => _errorMessage = 'Each document must be 10 MB or smaller.');
        return;
      }
      setState(() {
        _submitting = true;
        _errorMessage = null;
      });
      final path =
          '${user.id}/${DateTime.now().microsecondsSinceEpoch}_${license ? 'license' : 'registration'}.${file.extension!.toLowerCase()}';
      await client.storage.from('driver-applications').uploadBinary(
            path,
            file.bytes!,
            fileOptions: FileOptions(
                contentType:
                    lookupMimeType(file.name) ?? 'application/octet-stream'),
          );
      if (!mounted || client.auth.currentUser?.id != user.id) return;
      setState(() {
        if (license) {
          _licenseObjectKey = path;
          _licenseFileName = file.name;
        } else {
          _registrationObjectKey = path;
          _registrationFileName = file.name;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage =
            'The document could not be uploaded. Check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isAr = _isArabic;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final user = ref.watch(sessionControllerProvider).user;

    if (_submittedResult != null) {
      return _PendingConfirmationView(
        palette: palette,
        isArabic: isAr,
        plateNumber: _submittedResult!.plateNumber,
        onReturnHome: () => context.go('/rider/home'),
        onRefreshSession: () async {
          await ref.read(sessionControllerProvider.notifier).refreshSession();
        },
      );
    }

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(
                children: [
                  Transform.translate(
                    offset: Offset(isRtl ? 8 : -8, 0),
                    child: Semantics(
                      button: true,
                      label: isAr ? 'رجوع' : 'Back',
                      child: InkWell(
                        key: const ValueKey('become-driver-back-button'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: _submitting ? null : _previousStep,
                        child: SizedBox(
                          width: 38,
                          height: 38,
                          child: Center(
                            child: HeritageHistoryIcon.backArrow(
                              size: 22,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      isAr ? 'كن سائقاً' : 'Become a driver',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: isAr ? 0 : -0.5,
                        color: palette.ink,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: palette.soft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      isAr
                          ? 'الخطوة ${_step + 1} من 3'
                          : 'STEP ${_step + 1} OF 3',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: isAr ? 0 : 0.4,
                        color: palette.iris,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _StepProgressBar(step: _step, palette: palette),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                key: const ValueKey('become-driver-form'),
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                children: [
                  if (_step == 0)
                    _buildStep1(palette: palette, isAr: isAr, user: user),
                  if (_step == 1) _buildStep2(palette: palette, isAr: isAr),
                  if (_step == 2)
                    _buildStep3(palette: palette, isAr: isAr, user: user),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      key: const ValueKey('become-driver-error'),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: palette.coral.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: palette.coral.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: palette.coral,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                height: 1.4,
                                color: palette.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Row(
                children: [
                  if (_step > 0) ...[
                    Expanded(
                      flex: 2,
                      child: OutlinedButton(
                        key: const ValueKey('become-driver-prev-button'),
                        onPressed: _submitting ? null : _previousStep,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 52),
                          side: BorderSide(color: palette.line),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: Text(
                          isAr ? 'السابق' : 'Back',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 3,
                    child: FilledButton(
                      key: ValueKey(
                        _step == 2
                            ? 'become-driver-submit-button'
                            : 'become-driver-next-button',
                      ),
                      onPressed: _submitting
                          ? null
                          : (_step == 2 ? _submit : _nextStep),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                        backgroundColor: HeritageHomePalette.light.iris,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: _submitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              _step == 2
                                  ? (isAr
                                      ? 'إرسال الطلب'
                                      : 'Submit application')
                                  : (isAr ? 'متابعة' : 'Continue'),
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1({
    required HeritageHomePalette palette,
    required bool isAr,
    required dynamic user,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isAr ? 'المعلومات الشخصية والرخصة' : 'Personal & license details',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          isAr
              ? 'أكد بيانات حسابك الحالية وأدخل رقم الهوية ورخصة القيادة.'
              : 'Confirm your existing account details and provide your license.',
          style:
              TextStyle(fontSize: 13.5, height: 1.4, color: palette.secondary),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _vehicleType,
          decoration: InputDecoration(
              labelText: isAr ? 'فئة المركبة' : 'Vehicle category'),
          items: const [
            DropdownMenuItem(value: 'economy', child: Text('Economy')),
            DropdownMenuItem(value: 'comfort', child: Text('Comfort')),
            DropdownMenuItem(value: 'xl', child: Text('XL')),
          ],
          onChanged: _submitting
              ? null
              : (value) {
                  if (value != null) setState(() => _vehicleType = value);
                },
        ),
        const SizedBox(height: 12),
        if (user != null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  user.email,
                  style: TextStyle(fontSize: 13, color: palette.secondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        _HeritageTextField(
          fieldKey: const ValueKey('become-driver-national-id'),
          controller: _nationalIdController,
          label: isAr ? 'الرقم الوطني' : 'National ID number',
          hint: isAr ? 'مثال: 9981023456' : 'e.g. 9981023456',
          palette: palette,
          enabled: !_submitting,
        ),
        const SizedBox(height: 12),
        _HeritageTextField(
          fieldKey: const ValueKey('become-driver-license'),
          controller: _licenseController,
          label: isAr ? 'رقم رخصة القيادة' : 'Driver license number',
          hint: isAr ? 'مثال: DL-2026-8841' : 'e.g. DL-2026-8841',
          palette: palette,
          enabled: !_submitting,
        ),
        const SizedBox(height: 12),
        _HeritageTextField(
          fieldKey: const ValueKey('become-driver-city'),
          controller: _cityController,
          label: isAr ? 'المدينة' : 'City',
          hint: isAr ? 'عمّان' : 'Amman',
          palette: palette,
          enabled: !_submitting,
        ),
      ],
    );
  }

  Widget _buildStep2({
    required HeritageHomePalette palette,
    required bool isAr,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isAr ? 'بيانات سيارتك' : 'Your vehicle',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          isAr
              ? 'أخبرنا عن السيارة التي ستقودها.'
              : "Tell us about the car you'll be driving.",
          style:
              TextStyle(fontSize: 13.5, height: 1.4, color: palette.secondary),
        ),
        const SizedBox(height: 16),
        _HeritageTextField(
          fieldKey: const ValueKey('become-driver-make'),
          controller: _makeController,
          label: isAr ? 'الشركة المصنعة' : 'Vehicle make',
          hint: isAr ? 'مثال: Toyota' : 'e.g. Toyota',
          palette: palette,
          enabled: !_submitting,
        ),
        const SizedBox(height: 12),
        _HeritageTextField(
          fieldKey: const ValueKey('become-driver-model'),
          controller: _modelController,
          label: isAr ? 'طراز السيارة' : 'Vehicle model',
          hint: isAr ? 'مثال: Prius' : 'e.g. Prius',
          palette: palette,
          enabled: !_submitting,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _HeritageTextField(
                fieldKey: const ValueKey('become-driver-year'),
                controller: _yearController,
                label: isAr ? 'سنة الصنع' : 'Manufacturing year',
                hint: '2022',
                keyboardType: TextInputType.number,
                palette: palette,
                enabled: !_submitting,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _HeritageTextField(
                fieldKey: const ValueKey('become-driver-color'),
                controller: _colorController,
                label: isAr ? 'لون السيارة' : 'Vehicle colour',
                hint: isAr ? 'فضي' : 'Silver',
                palette: palette,
                enabled: !_submitting,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _HeritageTextField(
          fieldKey: const ValueKey('become-driver-plate'),
          controller: _plateController,
          label: isAr ? 'رقم اللوحة' : 'Plate number',
          hint: '18-44210',
          textCapitalization: TextCapitalization.characters,
          palette: palette,
          enabled: !_submitting,
        ),
        const SizedBox(height: 12),
        _HeritageTextField(
          fieldKey: const ValueKey('become-driver-seat-capacity'),
          controller: _seatsController,
          label: isAr ? 'سعة المقاعد' : 'Seat capacity',
          hint: '4',
          keyboardType: TextInputType.number,
          palette: palette,
          enabled: !_submitting,
        ),
        const SizedBox(height: 12),
        Text(isAr ? 'المستندات المطلوبة' : 'Required private documents',
            style: TextStyle(color: palette.ink, fontWeight: FontWeight.w700)),
        OutlinedButton.icon(
          key: const ValueKey('become-driver-upload-license'),
          onPressed: _submitting ? null : () => _pickAndUpload(license: true),
          icon: const Icon(Icons.upload_file_outlined),
          label: Text(_licenseFileName ??
              (isAr ? 'تحميل رخصة القيادة' : 'Upload driver license')),
        ),
        OutlinedButton.icon(
          key: const ValueKey('become-driver-upload-registration'),
          onPressed: _submitting ? null : () => _pickAndUpload(license: false),
          icon: const Icon(Icons.upload_file_outlined),
          label: Text(_registrationFileName ??
              (isAr ? 'تحميل رخصة المركبة' : 'Upload vehicle registration')),
        ),
      ],
    );
  }

  Widget _buildStep3({
    required HeritageHomePalette palette,
    required bool isAr,
    required dynamic user,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isAr ? 'مراجعة الطلب وإرساله' : 'Review & submit',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          isAr
              ? 'راجع بياناتك قبل إرسال طلب الانضمام كسائق للمراجعة الإدارية.'
              : 'Review your details before sending your application for admin approval.',
          style:
              TextStyle(fontSize: 13.5, height: 1.4, color: palette.secondary),
        ),
        const SizedBox(height: 16),
        _SummaryCard(
          palette: palette,
          title: isAr ? 'الشخصية والرخصة' : 'Personal & license',
          rows: [
            if (user != null) (isAr ? 'الاسم' : 'Name', user.name as String),
            if (user != null)
              (isAr ? 'البريد الإلكتروني' : 'Email', user.email as String),
            (
              isAr ? 'الرقم الوطني' : 'National ID',
              _nationalIdController.text.trim(),
            ),
            (
              isAr ? 'رقم الرخصة' : 'License number',
              _licenseController.text.trim(),
            ),
            (isAr ? 'المدينة' : 'City', _cityController.text.trim()),
          ],
        ),
        const SizedBox(height: 12),
        _SummaryCard(
          palette: palette,
          title: isAr ? 'المركبة' : 'Vehicle',
          rows: [
            (
              isAr ? 'الشركة والطراز' : 'Vehicle',
              '${_makeController.text.trim()} ${_modelController.text.trim()}',
            ),
            (isAr ? 'السنة' : 'Year', _yearController.text.trim()),
            (isAr ? 'اللون' : 'Colour', _colorController.text.trim()),
            (isAr ? 'الفئة' : 'Category', _vehicleType),
            (isAr ? 'المقاعد' : 'Seats', _seatsController.text.trim()),
            (
              isAr ? 'رقم اللوحة' : 'Plate number',
              _plateController.text.trim().toUpperCase(),
            ),
          ],
        ),
      ],
    );
  }
}

class _StepProgressBar extends StatelessWidget {
  const _StepProgressBar({required this.step, required this.palette});

  final int step;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(3, (index) {
        final active = index <= step;
        return Expanded(
          child: Container(
            height: 4,
            margin: EdgeInsetsDirectional.only(end: index == 2 ? 0 : 6),
            decoration: BoxDecoration(
              color: active ? palette.iris : palette.line,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        );
      }),
    );
  }
}

class _HeritageTextField extends StatelessWidget {
  const _HeritageTextField({
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.hint,
    required this.palette,
    required this.enabled,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String label;
  final String hint;
  final HeritageHomePalette palette;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      enabled: enabled,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      style: TextStyle(color: palette.ink, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: TextStyle(color: palette.secondary),
        hintStyle: TextStyle(color: palette.secondary.withValues(alpha: 0.65)),
        filled: true,
        fillColor: palette.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.iris, width: 1.5),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.palette,
    required this.title,
    required this.rows,
  });

  final HeritageHomePalette palette;
  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 16, color: palette.line),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  rows[i].$1,
                  style: TextStyle(fontSize: 13, color: palette.secondary),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    rows[i].$2,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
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
}

class _PendingConfirmationView extends StatelessWidget {
  const _PendingConfirmationView({
    required this.palette,
    required this.isArabic,
    required this.plateNumber,
    required this.onReturnHome,
    required this.onRefreshSession,
  });

  final HeritageHomePalette palette;
  final bool isArabic;
  final String plateNumber;
  final VoidCallback onReturnHome;
  final Future<void> Function() onRefreshSession;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            key: const ValueKey('become-driver-pending-view'),
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: palette.soft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.hourglass_top_rounded,
                    size: 36,
                    color: palette.iris,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                isArabic ? 'طلبك قيد المراجعة' : 'Application submitted',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isArabic
                    ? 'تم إرسال طلبك للانضمام كسائق بنجاح للمركبة ($plateNumber). سيقوم فريق الإدارة بمراجعته قريباً.'
                    : 'Your driver application for plate $plateNumber is pending admin review.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: palette.secondary,
                ),
              ),
              const SizedBox(height: 28),
              FilledButton(
                key: const ValueKey('become-driver-return-home'),
                onPressed: onReturnHome,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 52),
                  backgroundColor: HeritageHomePalette.light.iris,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: Text(
                  isArabic ? 'العودة للرئيسية' : 'Return to home',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                key: const ValueKey('become-driver-refresh-session'),
                onPressed: onRefreshSession,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  side: BorderSide(color: palette.line),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: Text(
                  isArabic ? 'تحديث حالة الحساب' : 'Refresh account status',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
