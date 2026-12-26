import 'package:flutter/material.dart';
import 'package:dmeas_mobile/core/constants/app_strings.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_buttons.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/features/officer_application/models/officer_application_models.dart';

/// Secure employment proof selection UI for Officer Application Step 3.
///
/// Strictly locked until [isEmailVerifiedByServer] is `true`. Validates file
/// type and size locally without uploading any file during Phase 1.
class DocumentPickerCard extends StatelessWidget {
  const DocumentPickerCard({
    super.key,
    required this.isEmailVerifiedByServer,
    required this.selectedDocument,
    required this.onPickDocument,
    required this.onRemoveDocument,
    this.validationError,
  });

  final bool isEmailVerifiedByServer;
  final SelectedEmploymentDocument? selectedDocument;
  final VoidCallback onPickDocument;
  final VoidCallback onRemoveDocument;
  final String? validationError;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  isEmailVerifiedByServer
                      ? Icons.upload_file_rounded
                      : Icons.lock_outline_rounded,
                  color: isEmailVerifiedByServer
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Employment Proof Document',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              AppStrings.supportedDocumentsHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            if (!isEmailVerifiedByServer) ...<Widget>[
              const DmeasStatusBanner(
                title: 'Document selection locked',
                message:
                    'Complete server-confirmed email verification above to '
                    'unlock employment proof selection.',
                tone: StatusBannerTone.info,
                icon: Icons.lock_outline_rounded,
              ),
              const SizedBox(height: AppSpacing.md),
              const DmeasSecondaryButton(
                label: AppStrings.selectEmploymentProof,
                icon: Icons.attach_file_rounded,
                onPressed: null,
              ),
            ] else ...<Widget>[
              if (validationError != null) ...<Widget>[
                DmeasStatusBanner(
                  message: validationError!,
                  tone: StatusBannerTone.error,
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              if (selectedDocument == null)
                DmeasSecondaryButton(
                  label: AppStrings.selectEmploymentProof,
                  icon: Icons.attach_file_rounded,
                  onPressed: onPickDocument,
                )
              else
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.55,
                    ),
                    borderRadius: AppRadii.inputRadius,
                    border: Border.all(color: colorScheme.outline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            selectedDocument!.extension == 'pdf'
                                ? Icons.picture_as_pdf_outlined
                                : Icons.image_outlined,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  selectedDocument!.fileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                Text(
                                  '${selectedDocument!.extension.toUpperCase()} • ${selectedDocument!.formattedSize}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          TextButton.icon(
                            onPressed: onPickDocument,
                            icon: const Icon(
                              Icons.swap_horiz_rounded,
                              size: 18,
                            ),
                            label: const Text(AppStrings.replaceDocument),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          TextButton.icon(
                            onPressed: onRemoveDocument,
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: colorScheme.error,
                            ),
                            label: Text(
                              AppStrings.removeDocument,
                              style: TextStyle(color: colorScheme.error),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                AppStrings.documentUploadDisabledNotice,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
