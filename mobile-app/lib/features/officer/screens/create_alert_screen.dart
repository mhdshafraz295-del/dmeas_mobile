import 'package:flutter/material.dart';
import 'package:dmeas_mobile/core/constants/app_constants.dart';
import 'package:dmeas_mobile/core/theme/app_colors.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/utils/service_result.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_buttons.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/features/alerts/models/emergency_alert.dart';
import 'package:dmeas_mobile/features/alerts/services/http_alert_service.dart';

/// Mobile Emergency Alert Composer wired strictly to `POST /api/alerts`.
class CreateAlertScreen extends StatefulWidget {
  const CreateAlertScreen({super.key, required this.alertService});

  final AlertService alertService;

  @override
  State<CreateAlertScreen> createState() => _CreateAlertScreenState();
}

class _CreateAlertScreenState extends State<CreateAlertScreen> {
  static const List<(String, String)> _disasterTypes = <(String, String)>[
    ('flood', 'Flood'),
    ('landslide', 'Landslide'),
    ('cyclone', 'Cyclone'),
    ('tsunami', 'Tsunami'),
    ('drought', 'Drought'),
    ('fire', 'Fire'),
    ('other', 'Other'),
  ];

  static const List<(String, String, Color)> _severities =
      <(String, String, Color)>[
        ('critical', 'Critical', Color(0xFFDC2626)),
        ('high', 'High', Color(0xFFEA580C)),
        ('moderate', 'Moderate', Color(0xFFD97706)),
        ('low', 'Low', Color(0xFF0284C7)),
      ];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _titleEnController = TextEditingController();
  final TextEditingController _messageEnController = TextEditingController();
  final TextEditingController _titleSiController = TextEditingController();
  final TextEditingController _messageSiController = TextEditingController();
  final TextEditingController _titleTaController = TextEditingController();
  final TextEditingController _messageTaController = TextEditingController();

  String _disasterType = 'flood';
  String _severity = 'high';
  final Set<String> _selectedDistricts = <String>{};
  AlertLanguage _activeTab = AlertLanguage.en;

  bool _isSubmitting = false;
  String? _errorMessage;
  StatusBannerTone _errorTone = StatusBannerTone.error;
  String? _districtError;

  @override
  void dispose() {
    _titleEnController.dispose();
    _messageEnController.dispose();
    _titleSiController.dispose();
    _messageSiController.dispose();
    _titleTaController.dispose();
    _messageTaController.dispose();
    super.dispose();
  }

  Future<void> _openDistrictMultiPicker() async {
    final Set<String>? picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext _) =>
          _DistrictMultiSelectSheet(initialSelection: _selectedDistricts),
    );

    if (picked != null) {
      setState(() {
        _selectedDistricts
          ..clear()
          ..addAll(picked);
        _districtError = null;
      });
    }
  }

  Future<void> _handleSubmit() async {
    FocusScope.of(context).unfocus();

    // Always validate English required fields even if user is on SI/TA tab.
    final String enTitle = _titleEnController.text.trim();
    final String enMessage = _messageEnController.text.trim();

    if (enTitle.length < 3 || enMessage.length < 10) {
      setState(() => _activeTab = AlertLanguage.en);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _formKey.currentState?.validate();
      });
      return;
    }

    final bool formValid = _formKey.currentState?.validate() ?? false;
    if (_selectedDistricts.isEmpty) {
      setState(() => _districtError = 'Select at least one district');
      return;
    }
    if (!formValid) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _districtError = null;
    });

    final ServiceResult<EmergencyAlert> result = await widget.alertService
        .createAlert(
          CreateAlertRequest(
            title: enTitle,
            message: enMessage,
            titleSi: _titleSiController.text.trim(),
            messageSi: _messageSiController.text.trim(),
            titleTa: _titleTaController.text.trim(),
            messageTa: _messageTaController.text.trim(),
            disasterType: _disasterType,
            severity: _severity,
            targetDistricts: _selectedDistricts.toList(),
          ),
        );

    if (!mounted) return;

    setState(() => _isSubmitting = false);

    if (result.isSuccess) {
      Navigator.of(context).pop(true);
      return;
    }

    setState(() {
      _errorMessage = result.message;
      _errorTone = result.isUnavailable
          ? StatusBannerTone.warning
          : StatusBannerTone.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('New Alert'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: borderColor),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (_errorMessage != null) ...<Widget>[
                      DmeasStatusBanner(
                        message: _errorMessage!,
                        tone: _errorTone,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],

                    // Severity selector
                    _SectionLabel(label: 'Severity'),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: <Widget>[
                        for (final (String val, String label, Color dot)
                            in _severities)
                          _ChoiceChipPill(
                            label: label,
                            selected: _severity == val,
                            dotColor: dot,
                            onTap: _isSubmitting
                                ? null
                                : () => setState(() => _severity = val),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Disaster Type selector
                    _SectionLabel(label: 'Disaster Type'),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: <Widget>[
                        for (final (String val, String label) in _disasterTypes)
                          _ChoiceChipPill(
                            label: label,
                            selected: _disasterType == val,
                            onTap: _isSubmitting
                                ? null
                                : () => setState(() => _disasterType = val),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Target Districts multi-select
                    _SectionLabel(label: 'Target Districts'),
                    const SizedBox(height: AppSpacing.xs),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _isSubmitting ? null : _openDistrictMultiPicker,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkSurfaceVariant
                              : AppColors.lightSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _districtError != null
                                ? colorScheme.error
                                : borderColor,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.location_on_outlined,
                              size: 20,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                _selectedDistricts.isEmpty
                                    ? 'Select districts'
                                    : _selectedDistricts.contains('ALL')
                                    ? 'All Districts (National)'
                                    : '${_selectedDistricts.length} district(s) selected',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: _selectedDistricts.isEmpty
                                      ? colorScheme.onSurfaceVariant
                                      : colorScheme.onSurface,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_districtError != null) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        _districtError!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    ],
                    if (_selectedDistricts.isNotEmpty) ...<Widget>[
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final String d in _selectedDistricts)
                            Chip(
                              label: Text(
                                d == 'ALL' ? 'All Districts' : d,
                                style: theme.textTheme.labelSmall,
                              ),
                              deleteIcon: const Icon(
                                Icons.close_rounded,
                                size: 15,
                              ),
                              onDeleted: _isSubmitting
                                  ? null
                                  : () => setState(
                                      () => _selectedDistricts.remove(d),
                                    ),
                              visualDensity: VisualDensity.compact,
                              backgroundColor:
                                  colorScheme.surfaceContainerHighest,
                              side: BorderSide(color: borderColor),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),

                    // Tri-lingual content card
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              _SectionLabel(label: 'Alert Content'),
                              const Spacer(),
                              Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: borderColor),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    for (final AlertLanguage lang
                                        in AlertLanguage.values)
                                      GestureDetector(
                                        onTap: () =>
                                            setState(() => _activeTab = lang),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _activeTab == lang
                                                ? colorScheme.primary
                                                : Colors.transparent,
                                            borderRadius: BorderRadius.circular(
                                              7,
                                            ),
                                          ),
                                          child: Text(
                                            lang.label,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                  color: _activeTab == lang
                                                      ? colorScheme.onPrimary
                                                      : colorScheme
                                                            .onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            _activeTab == AlertLanguage.en
                                ? 'English (Required)'
                                : _activeTab == AlertLanguage.si
                                ? 'Sinhala (Optional)'
                                : 'Tamil (Optional)',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          if (_activeTab == AlertLanguage.en) ...<Widget>[
                            TextFormField(
                              controller: _titleEnController,
                              enabled: !_isSubmitting,
                              maxLength: 160,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Title',
                                hintText: 'e.g. Flood Warning — Kelani River',
                                counterText: '',
                              ),
                              validator: (String? v) {
                                final String t = (v ?? '').trim();
                                if (t.isEmpty) return 'Title is required';
                                if (t.length < 3) return 'Min 3 characters';
                                return null;
                              },
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            TextFormField(
                              controller: _messageEnController,
                              enabled: !_isSubmitting,
                              minLines: 4,
                              maxLines: 7,
                              maxLength: 5000,
                              decoration: const InputDecoration(
                                labelText: 'Message',
                                hintText: 'Clear safety instructions...',
                                alignLabelWithHint: true,
                                counterText: '',
                              ),
                              validator: (String? v) {
                                final String t = (v ?? '').trim();
                                if (t.isEmpty) return 'Message is required';
                                if (t.length < 10) return 'Min 10 characters';
                                return null;
                              },
                            ),
                          ] else if (_activeTab ==
                              AlertLanguage.si) ...<Widget>[
                            TextFormField(
                              controller: _titleSiController,
                              enabled: !_isSubmitting,
                              maxLength: 160,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Title (සිංහල)',
                                counterText: '',
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            TextFormField(
                              controller: _messageSiController,
                              enabled: !_isSubmitting,
                              minLines: 4,
                              maxLines: 7,
                              maxLength: 5000,
                              decoration: const InputDecoration(
                                labelText: 'Message (සිංහල)',
                                alignLabelWithHint: true,
                                counterText: '',
                              ),
                            ),
                          ] else ...<Widget>[
                            TextFormField(
                              controller: _titleTaController,
                              enabled: !_isSubmitting,
                              maxLength: 160,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Title (தமிழ்)',
                                counterText: '',
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            TextFormField(
                              controller: _messageTaController,
                              enabled: !_isSubmitting,
                              minLines: 4,
                              maxLines: 7,
                              maxLength: 5000,
                              decoration: const InputDecoration(
                                labelText: 'Message (தமிழ்)',
                                alignLabelWithHint: true,
                                counterText: '',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    DmeasPrimaryButton(
                      label: 'Issue Alert',
                      isLoading: _isSubmitting,
                      onPressed: _handleSubmit,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(
        context,
      ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
    );
  }
}

class _ChoiceChipPill extends StatelessWidget {
  const _ChoiceChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;
    final Color borderColor = selected
        ? colorScheme.primary
        : (isDark ? AppColors.darkBorder : AppColors.lightBorder);

    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primary
              : colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (dotColor != null) ...<Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: selected
                    ? colorScheme.onPrimary
                    : colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DistrictMultiSelectSheet extends StatefulWidget {
  const _DistrictMultiSelectSheet({required this.initialSelection});

  final Set<String> initialSelection;

  @override
  State<_DistrictMultiSelectSheet> createState() =>
      _DistrictMultiSelectSheetState();
}

class _DistrictMultiSelectSheetState extends State<_DistrictMultiSelectSheet> {
  late final Set<String> _draft;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _draft = Set<String>.from(widget.initialSelection);
  }

  void _toggle(String value) {
    setState(() {
      if (value == 'ALL') {
        if (_draft.contains('ALL')) {
          _draft.remove('ALL');
        } else {
          _draft
            ..clear()
            ..add('ALL');
        }
      } else {
        _draft.remove('ALL');
        if (_draft.contains(value)) {
          _draft.remove(value);
        } else {
          _draft.add(value);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<String> filtered = AppConstants.sriLankaDistricts
        .where((String d) => d.toLowerCase().contains(_query.toLowerCase()))
        .toList();

    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.xs,
              ),
              child: Row(
                children: <Widget>[
                  Text(
                    'Select Target Districts',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(_draft),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search district...',
                  prefixIcon: Icon(Icons.search_rounded, size: 20),
                ),
                onChanged: (String v) => setState(() => _query = v.trim()),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                children: <Widget>[
                  if (_query.isEmpty)
                    CheckboxListTile(
                      value: _draft.contains('ALL'),
                      title: const Text('All Districts (National)'),
                      onChanged: (_) => _toggle('ALL'),
                    ),
                  for (final String district in filtered)
                    CheckboxListTile(
                      value: _draft.contains(district),
                      title: Text(district),
                      onChanged: (_) => _toggle(district),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
