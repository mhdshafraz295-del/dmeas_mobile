import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:dmeas_mobile/app/routes.dart';
import 'package:dmeas_mobile/core/constants/app_constants.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/core/utils/validators.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_buttons.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_text_field.dart';
import 'package:dmeas_mobile/core/widgets/responsive_form_scaffold.dart';
import 'package:dmeas_mobile/features/officer_application/models/officer_application_models.dart';
import 'package:dmeas_mobile/features/officer_application/services/officer_application_service.dart';
import 'package:dmeas_mobile/features/officer_application/widgets/document_picker_card.dart';
import 'package:dmeas_mobile/features/officer_application/widgets/searchable_district_field.dart';
import 'package:dmeas_mobile/features/officer_application/widgets/step_progress_header.dart';

/// Optional document picker callback so widget tests can supply isolated
/// document fixtures without platform channels.
typedef DocumentPickerCallback = Future<SelectedEmploymentDocument?> Function();

/// Screen 06 — Multi-step Officer Application Wizard.
///
/// Steps:
/// 1. Personal Information
/// 2. Employment Information (with searchable 25-district dropdown)
/// 3. Email Verification & Employment Proof (strictly gated behind server verification)
/// 4. Review & Submit
class OfficerApplicationScreen extends StatefulWidget {
  const OfficerApplicationScreen({
    super.key,
    required this.service,
    this.isEmailVerifiedByServer = false,
    this.verificationToken,
    this.documentPicker,
  });

  final OfficerApplicationService service;

  /// Must only be set from a real backend confirmation (defaults to `false`).
  final bool isEmailVerifiedByServer;
  final String? verificationToken;
  final DocumentPickerCallback? documentPicker;

  @override
  State<OfficerApplicationScreen> createState() =>
      _OfficerApplicationScreenState();
}

class _OfficerApplicationScreenState extends State<OfficerApplicationScreen> {
  static const int _totalSteps = 4;

  final GlobalKey<FormState> _step1FormKey = GlobalKey<FormState>();
  final GlobalKey<FormState> _step2FormKey = GlobalKey<FormState>();

  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _officerIdController = TextEditingController();
  final TextEditingController _organizationController = TextEditingController();

  int _currentStep = 0;
  late bool _isEmailVerifiedByServer;
  String? _selectedDistrict;
  SelectedEmploymentDocument? _selectedDocument;
  String? _documentError;
  bool _isSendingVerification = false;
  bool _isSubmitting = false;
  String? _step3Notice;
  StatusBannerTone _step3NoticeTone = StatusBannerTone.warning;
  String? _submitNotice;
  StatusBannerTone _submitNoticeTone = StatusBannerTone.warning;

  @override
  void initState() {
    super.initState();
    _isEmailVerifiedByServer = widget.isEmailVerifiedByServer;
    final String? token = widget.verificationToken?.trim();
    if (token != null && token.isNotEmpty) {
      _currentStep = 2;
      _verifyEmailToken(token);
    }
  }

  Future<void> _verifyEmailToken(String token) async {
    setState(() {
      _isSendingVerification = true;
      _step3Notice = 'Verifying your application email...';
      _step3NoticeTone = StatusBannerTone.info;
    });

    final ServiceResult<VerifiedOfficerApplicantSession> result = await widget
        .service
        .verifyApplicantEmail(token: token);

    if (!mounted) return;

    setState(() {
      _isSendingVerification = false;
      if (result.isSuccess && result.data != null) {
        final VerifiedOfficerApplicantSession session = result.data!;
        _isEmailVerifiedByServer = true;
        if (session.fullName.isNotEmpty) {
          _fullNameController.text = session.fullName;
        }
        if (session.email.isNotEmpty) {
          _emailController.text = session.email;
        }
        if (session.phone.isNotEmpty) {
          _phoneController.text = session.phone;
        }
        if (session.officerId.isNotEmpty) {
          _officerIdController.text = session.officerId;
        }
        if (session.department.isNotEmpty) {
          _organizationController.text = session.department;
        }
        if (session.district.isNotEmpty) {
          _selectedDistrict = session.district;
        }
        _step3Notice = result.message;
        _step3NoticeTone = StatusBannerTone.success;
      } else {
        _step3Notice = result.message;
        _step3NoticeTone = result.isUnavailable
            ? StatusBannerTone.warning
            : StatusBannerTone.error;
      }
    });
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _officerIdController.dispose();
    _organizationController.dispose();
    super.dispose();
  }

  String get _currentStepTitle {
    return switch (_currentStep) {
      0 => AppStrings.officerStep1Title,
      1 => AppStrings.officerStep2Title,
      2 => AppStrings.officerStep3Title,
      _ => AppStrings.officerStep4Title,
    };
  }

  void _goNext() {
    FocusScope.of(context).unfocus();
    if (_currentStep == 0) {
      if (!(_step1FormKey.currentState?.validate() ?? false)) {
        return;
      }
    } else if (_currentStep == 1) {
      if (!(_step2FormKey.currentState?.validate() ?? false)) {
        return;
      }
    }
    if (_currentStep < _totalSteps - 1) {
      setState(() {
        _currentStep += 1;
        _submitNotice = null;
      });
    }
  }

  void _goBack() {
    FocusScope.of(context).unfocus();
    if (_currentStep > 0) {
      setState(() {
        _currentStep -= 1;
      });
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _requestEmailVerification() async {
    setState(() {
      _isSendingVerification = true;
      _step3Notice = null;
    });

    final ServiceResult<void> result = await widget.service
        .requestApplicantEmailVerification(
          email: _emailController.text.trim(),
          fullName: _fullNameController.text.trim(),
          phone: _phoneController.text.trim(),
          officerId: _officerIdController.text.trim(),
          department: _organizationController.text.trim(),
          district: _selectedDistrict,
        );

    if (!mounted) {
      return;
    }

    setState(() {
      _isSendingVerification = false;
      _step3Notice = result.message;
      _step3NoticeTone = result.isSuccess
          ? StatusBannerTone.info
          : (result.isUnavailable
                ? StatusBannerTone.warning
                : StatusBannerTone.error);
    });
  }

  Future<void> _pickDocument() async {
    if (!_isEmailVerifiedByServer) {
      return;
    }

    setState(() => _documentError = null);

    SelectedEmploymentDocument? picked;
    if (widget.documentPicker != null) {
      picked = await widget.documentPicker!();
    } else {
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: AppConstants.allowedDocumentExtensions,
        withData: true,
      );
      if (result == null || result.files.isEmpty) {
        return;
      }
      final PlatformFile file = result.files.first;
      final String extension = (file.extension ?? '').toLowerCase();
      picked = SelectedEmploymentDocument(
        fileName: file.name,
        sizeBytes: file.size,
        extension: extension,
        bytes: file.bytes,
      );
    }

    if (!mounted || picked == null) {
      return;
    }

    final String? error = Validators.employmentProofFile(
      fileName: picked.fileName,
      sizeBytes: picked.sizeBytes,
    );

    setState(() {
      if (error != null) {
        _documentError = error;
      } else {
        _selectedDocument = picked;
        _documentError = null;
      }
    });
  }

  Future<void> _handleSubmit() async {
    FocusScope.of(context).unfocus();
    if (!_isEmailVerifiedByServer) {
      setState(() {
        _submitNotice =
            'Email verification must be confirmed by the DMEAS backend before '
            'an officer application can be submitted.';
        _submitNoticeTone = StatusBannerTone.warning;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitNotice = null;
    });

    final ServiceResult<void> result = await widget.service.submitApplication(
      OfficerApplicationDraft(
        fullName: _fullNameController.text.trim(),
        email: _emailController.text.trim(),
        phoneNumber: _phoneController.text.trim(),
        officerId: _officerIdController.text.trim(),
        organization: _organizationController.text.trim(),
        district: _selectedDistrict ?? '',
        emailVerifiedByServer: _isEmailVerifiedByServer,
        employmentDocument: _selectedDocument,
      ),
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _isSubmitting = false;
      _submitNotice = result.message;
      _submitNoticeTone = result.isSuccess
          ? StatusBannerTone.success
          : (result.isUnavailable
                ? StatusBannerTone.warning
                : StatusBannerTone.error);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveFormScaffold(
      title: AppStrings.officerApplicationTitle,
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(
            context,
          ).pushNamed(AppRoutes.officerApplicationStatus),
          child: const Text('Status'),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          StepProgressHeader(
            currentStep: _currentStep,
            totalSteps: _totalSteps,
            stepTitle: _currentStepTitle,
          ),
          const SizedBox(height: AppSpacing.lg),
          switch (_currentStep) {
            0 => _buildStep1Personal(),
            1 => _buildStep2Employment(),
            2 => _buildStep3VerificationAndProof(),
            _ => _buildStep4Review(),
          },
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: <Widget>[
              if (_currentStep > 0) ...<Widget>[
                Expanded(
                  child: DmeasSecondaryButton(
                    label: AppStrings.back,
                    onPressed: _isSubmitting ? null : _goBack,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                flex: 2,
                child: _currentStep < _totalSteps - 1
                    ? DmeasPrimaryButton(
                        label: AppStrings.next,
                        onPressed: _goNext,
                      )
                    : DmeasPrimaryButton(
                        label: AppStrings.submitApplication,
                        isLoading: _isSubmitting,
                        onPressed: _handleSubmit,
                      ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],
      ),
    );
  }

  Widget _buildStep1Personal() {
    return Form(
      key: _step1FormKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  AppStrings.officerApprovalNotice,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          DmeasTextField(
            controller: _fullNameController,
            label: AppStrings.fullNameLabel,
            prefixIcon: Icons.person_outline_rounded,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            validator: Validators.fullName,
          ),
          const SizedBox(height: AppSpacing.md),
          DmeasTextField(
            controller: _emailController,
            label: AppStrings.emailLabel,
            hint: AppStrings.emailHint,
            prefixIcon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            validator: Validators.email,
          ),
          const SizedBox(height: AppSpacing.md),
          DmeasTextField(
            controller: _phoneController,
            label: AppStrings.phoneNumberLabel,
            hint: AppStrings.phoneNumberHint,
            prefixIcon: Icons.phone_outlined,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            validator: Validators.phoneNumber,
          ),
        ],
      ),
    );
  }

  Widget _buildStep2Employment() {
    return Form(
      key: _step2FormKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          DmeasTextField(
            controller: _officerIdController,
            label: AppStrings.officerIdLabel,
            hint: AppStrings.officerIdHint,
            prefixIcon: Icons.badge_outlined,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.next,
            validator: Validators.officerId,
          ),
          const SizedBox(height: AppSpacing.md),
          DmeasTextField(
            controller: _organizationController,
            label: AppStrings.organizationLabel,
            hint: AppStrings.organizationHint,
            prefixIcon: Icons.apartment_outlined,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            validator: (String? value) =>
                Validators.requiredField(value, AppStrings.organizationLabel),
          ),
          const SizedBox(height: AppSpacing.md),
          SearchableDistrictField(
            initialValue: _selectedDistrict,
            validator: Validators.district,
            onSelected: (String value) {
              setState(() => _selectedDistrict = value);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildStep3VerificationAndProof() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        DmeasStatusBanner(
          title: _isEmailVerifiedByServer
              ? 'Email verified by server'
              : AppStrings.officerEmailVerificationRequiredTitle,
          message: _isEmailVerifiedByServer
              ? 'Your email address has been verified. You may now select your '
                    'employment proof document.'
              : AppStrings.officerEmailVerificationRequiredBody,
          tone: _isEmailVerifiedByServer
              ? StatusBannerTone.success
              : StatusBannerTone.warning,
        ),
        if (!_isEmailVerifiedByServer) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          DmeasSecondaryButton(
            label: _isSendingVerification
                ? 'Sending...'
                : AppStrings.sendOfficerVerificationEmail,
            icon: Icons.mark_email_read_outlined,
            onPressed: _isSendingVerification
                ? null
                : _requestEmailVerification,
          ),
        ],
        if (_step3Notice != null) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          DmeasStatusBanner(
            title: _step3NoticeTone == StatusBannerTone.warning
                ? AppStrings.serviceUnavailableTitle
                : null,
            message: _step3Notice!,
            tone: _step3NoticeTone,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        DocumentPickerCard(
          isEmailVerifiedByServer: _isEmailVerifiedByServer,
          selectedDocument: _selectedDocument,
          validationError: _documentError,
          onPickDocument: _pickDocument,
          onRemoveDocument: () => setState(() {
            _selectedDocument = null;
            _documentError = null;
          }),
        ),
      ],
    );
  }

  Widget _buildStep4Review() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_submitNotice != null) ...<Widget>[
          DmeasStatusBanner(
            title: _submitNoticeTone == StatusBannerTone.warning
                ? AppStrings.serviceUnavailableTitle
                : null,
            message: _submitNotice!,
            tone: _submitNoticeTone,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        _ReviewSectionCard(
          title: AppStrings.officerStep1Title,
          onEdit: () => setState(() => _currentStep = 0),
          entries: <MapEntry<String, String>>[
            MapEntry<String, String>(
              AppStrings.fullNameLabel,
              _fullNameController.text.trim(),
            ),
            MapEntry<String, String>(
              AppStrings.emailLabel,
              _emailController.text.trim(),
            ),
            MapEntry<String, String>(
              AppStrings.phoneNumberLabel,
              _phoneController.text.trim(),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _ReviewSectionCard(
          title: AppStrings.officerStep2Title,
          onEdit: () => setState(() => _currentStep = 1),
          entries: <MapEntry<String, String>>[
            MapEntry<String, String>(
              AppStrings.officerIdLabel,
              _officerIdController.text.trim(),
            ),
            MapEntry<String, String>(
              AppStrings.organizationLabel,
              _organizationController.text.trim(),
            ),
            MapEntry<String, String>(
              AppStrings.districtLabel,
              _selectedDistrict ?? 'Not selected',
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _ReviewSectionCard(
          title: AppStrings.officerStep3Title,
          onEdit: () => setState(() => _currentStep = 2),
          entries: <MapEntry<String, String>>[
            MapEntry<String, String>(
              'Email Verification',
              _isEmailVerifiedByServer
                  ? 'Verified by server'
                  : 'Pending server verification',
            ),
            MapEntry<String, String>(
              'Employment Proof',
              _selectedDocument != null
                  ? '${_selectedDocument!.fileName} (${_selectedDocument!.formattedSize})'
                  : 'Not attached',
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const DmeasStatusBanner(
          message: AppStrings.officerApprovalNotice,
          tone: StatusBannerTone.info,
        ),
      ],
    );
  }
}

class _ReviewSectionCard extends StatelessWidget {
  const _ReviewSectionCard({
    required this.title,
    required this.entries,
    required this.onEdit,
  });

  final String title;
  final List<MapEntry<String, String>> entries;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton(onPressed: onEdit, child: const Text('Edit')),
              ],
            ),
            const Divider(),
            const SizedBox(height: AppSpacing.xs),
            for (final MapEntry<String, String> entry in entries) ...<Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: 132,
                      child: Text(
                        entry.key,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        entry.value.isEmpty ? '—' : entry.value,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: FontWeight.w500,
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
    );
  }
}
