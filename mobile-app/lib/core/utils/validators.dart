import 'package:dmeas_mobile/core/constants/app_constants.dart';

/// Client-side form and document validators.
///
/// These provide immediate user feedback only; authoritative validation and
/// security checks are enforced by the future backend.
abstract final class Validators {
  static final RegExp _emailRegex = RegExp(
    r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
  );

  static final RegExp _phoneRegex = RegExp(r'^\+?[0-9\s\-()]{9,18}$');

  static String? requiredField(String? value, String fieldName) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName is required.';
    }
    return null;
  }

  static String? fullName(String? value) {
    final String trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Full name is required';
    }
    if (trimmed.length < 2) {
      return 'Min 2 characters';
    }
    return null;
  }

  static String? email(String? value) {
    final String trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Email is required';
    }
    if (!_emailRegex.hasMatch(trimmed)) {
      return 'Enter a valid email';
    }
    return null;
  }

  static String? phoneNumber(String? value) {
    final String trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Phone is required';
    }
    final String digitsOnly = trimmed.replaceAll(RegExp(r'\D'), '');
    if (!_phoneRegex.hasMatch(trimmed) ||
        digitsOnly.length < 9 ||
        digitsOnly.length > 15) {
      return 'Enter a valid phone number';
    }
    return null;
  }

  static String? loginPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }
    return null;
  }

  static String? newPassword(String? value) {
    final String raw = value ?? '';
    if (raw.isEmpty) {
      return 'Password is required';
    }
    if (raw.length < AppConstants.minPasswordLength) {
      return 'Min ${AppConstants.minPasswordLength} characters';
    }
    final bool hasLetter = RegExp(r'[A-Za-z]').hasMatch(raw);
    final bool hasDigit = RegExp(r'[0-9]').hasMatch(raw);
    if (!hasLetter || !hasDigit) {
      return 'Include a letter and number';
    }
    return null;
  }

  static String? confirmPassword(String? value, String originalPassword) {
    if (value == null || value.isEmpty) {
      return 'Confirm your password';
    }
    if (value != originalPassword) {
      return "Passwords don't match";
    }
    return null;
  }

  static String? officerId(String? value) {
    final String trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Officer ID is required.';
    }
    if (trimmed.length < 3) {
      return 'Enter a valid Officer ID (at least 3 characters).';
    }
    return null;
  }

  static String? district(String? value) {
    final String trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please select your district.';
    }
    if (!AppConstants.sriLankaDistricts.contains(trimmed)) {
      return 'Select a valid Sri Lankan district from the list.';
    }
    return null;
  }

  /// Validates selected employment proof document extension and size.
  static String? employmentProofFile({
    required String fileName,
    required int sizeBytes,
    int maxBytes = AppConstants.maxDocumentSizeBytes,
  }) {
    final int dotIndex = fileName.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex == fileName.length - 1) {
      return 'Unsupported file type. Select a PDF, JPG, JPEG, or PNG file.';
    }
    final String extension = fileName.substring(dotIndex + 1).toLowerCase();
    if (!AppConstants.allowedDocumentExtensions.contains(extension)) {
      return 'Unsupported file format (.$extension). Allowed: PDF, JPG, JPEG, PNG.';
    }
    if (sizeBytes <= 0) {
      return 'The selected file is empty.';
    }
    if (sizeBytes > maxBytes) {
      return 'File exceeds the ${AppConstants.maxDocumentSizeLabel} size limit.';
    }
    return null;
  }
}
