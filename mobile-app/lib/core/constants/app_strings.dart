/// Centralized user-facing English strings structured for future Tamil (`ta`)
/// and Sinhala (`si`) localization.
abstract final class AppStrings {
  // Brand
  static const String appName = 'DMEAS';
  static const String appFullNameLine1 = 'DISASTER MANAGEMENT &';
  static const String appFullNameLine2 = 'EMERGENCY ALERT SYSTEM';
  static const String appFullNameInline =
      'Disaster Management & Emergency Alert System';

  // Splash
  static const String startingDmeas = 'Starting DMEAS...';

  // Welcome
  static const String welcomeHeadline = 'Stay informed.\nStay safe.';
  static const String welcomeSubtitle = 'Real-time local emergency alerts.';
  static const String signIn = 'Sign In';
  static const String createCivilianAccount = 'Create Account';
  static const String applyAsEmergencyOfficer = 'Apply as Officer';
  static const String checkApplicationStatus = 'Check application status';

  // Common labels & actions
  static const String emailLabel = 'Email address';
  static const String emailHint = 'name@example.com';
  static const String passwordLabel = 'Password';
  static const String passwordHint = 'Enter your password';
  static const String newPasswordLabel = 'New password';
  static const String confirmPasswordLabel = 'Confirm password';
  static const String fullNameLabel = 'Full name';
  static const String phoneNumberLabel = 'Phone number';
  static const String phoneNumberHint = '+94 7X XXX XXXX';
  static const String back = 'Back';
  static const String next = 'Next';
  static const String submit = 'Submit';
  static const String returnToSignIn = 'Back to Sign In';
  static const String appearance = 'Appearance';
  static const String showPassword = 'Show password';
  static const String hidePassword = 'Hide password';

  // Honest backend-unavailable messages
  static const String serviceUnavailableTitle = 'Backend service not connected';
  static const String serviceUnavailableDefault =
      'DMEAS authentication and account services are not connected yet. '
      'No request was sent and no data was saved.';
  static const String loginServiceUnavailable =
      'Sign-in is currently unavailable because the DMEAS backend service '
      'is not connected yet. No authentication was performed.';
  static const String registerServiceUnavailable =
      'Account registration is currently unavailable because the DMEAS '
      'backend service is not connected yet. Your account was not created.';
  static const String verificationServiceUnavailable =
      'Email verification is currently unavailable because the DMEAS '
      'backend service is not connected yet. No verification email was sent.';
  static const String forgotPasswordServiceUnavailable =
      'Password reset requests are currently unavailable because the DMEAS '
      'backend service is not connected yet. No reset email was sent.';
  static const String resetPasswordServiceUnavailable =
      'Password reset cannot be completed because the DMEAS backend service '
      'is not connected to validate your reset link.';
  static const String officerApplicationServiceUnavailable =
      'Officer application submission is currently unavailable because the '
      'DMEAS backend service is not connected yet. Your application was not '
      'submitted.';
  static const String officerActivationServiceUnavailable =
      'Officer account activation cannot be completed because the DMEAS '
      'backend service is not connected to validate your activation link.';
  static const String officerStatusServiceUnavailable =
      'Application status cannot be retrieved because the DMEAS backend '
      'service is not connected yet. No application record is available.';

  // Login
  static const String loginTitle = 'Sign In';
  static const String loginSubtitle =
      'Sign in with your Civilian or approved Emergency Officer account.';
  static const String forgotPassword = 'Forgot Password?';
  static const String newToDmeas = 'New to DMEAS?';
  static const String registerAsCivilian = 'Create a Civilian Account';
  static const String emergencyOfficerPrompt = 'Emergency responder?';
  static const String applyForOfficerAccount = 'Apply as an Emergency Officer';
  static const String adminWebNotice =
      'Administrator access is available only through the DMEAS web dashboard.';

  // Civilian Registration
  static const String civilianRegistrationTitle = 'Create Civilian Account';
  static const String civilianRegistrationSubtitle =
      'Public registration for civilians. Email verification is required '
      'before signing in.';
  static const String alreadyHaveAccount = 'Already have an account?';
  static const String viewEmailVerificationInfo =
      'Need to verify an email address?';

  // Email Verification
  static const String emailVerificationTitle = 'Email Verification';
  static const String emailVerificationPendingTitle = 'Check your email';
  static const String emailVerificationPendingBody =
      'Enter your email to resend the link.';
  static const String emailVerificationInvalidTitle =
      'Invalid verification link';
  static const String emailVerificationInvalidBody =
      'This link is invalid. Enter your email to request a new one.';
  static const String emailVerificationExpiredTitle =
      'Verification link expired';
  static const String emailVerificationExpiredBody =
      'This link has expired. Enter your email to request a new one.';
  static const String emailVerificationUnavailableTitle = 'Check your email';
  static const String emailVerificationUnavailableBody =
      'Enter your email to resend the link.';
  static const String resendVerification = 'Resend Email';

  // Officer Application
  static const String officerApplicationTitle = 'Officer Application';
  static const String officerStep1Title = 'Personal Information';
  static const String officerStep2Title = 'Employment Information';
  static const String officerStep3Title = 'Email & Employment Proof';
  static const String officerStep4Title = 'Review & Submit';
  static const String officerIdLabel = 'Officer ID';
  static const String officerIdHint = 'e.g. DMC-2026-0041';
  static const String organizationLabel = 'Organization / Department';
  static const String organizationHint = 'e.g. Disaster Management Centre';
  static const String districtLabel = 'District';
  static const String districtHint = 'Search and select your district';
  static const String officerApprovalNotice =
      'Admin approval required before login.';
  static const String officerEmailVerificationRequiredTitle =
      'Server-confirmed email verification required';
  static const String officerEmailVerificationRequiredBody =
      'You must verify your email address through the DMEAS backend before '
      'selecting or attaching employment proof documents. This prevents '
      'unverified document submissions.';
  static const String sendOfficerVerificationEmail = 'Send Verification Email';
  static const String selectEmploymentProof = 'Select Employment Proof';
  static const String replaceDocument = 'Replace';
  static const String removeDocument = 'Remove';
  static const String supportedDocumentsHint =
      'Accepted formats: PDF, JPG, JPEG, PNG (max 5 MB).';
  static const String documentUploadDisabledNotice =
      'Document files are validated locally only. No file is uploaded until '
      'the backend document-upload service is connected.';
  static const String submitApplication = 'Submit Application';

  // Officer Application Status
  static const String officerStatusTitle = 'Application Status';
  static const String statusPendingTitle = 'Pending Administrator Approval';
  static const String statusPendingBody =
      'Your officer application has been received and is awaiting review by '
      'an authorized administrator. Officer privileges remain disabled until '
      'approval and account activation.';
  static const String statusApprovedTitle = 'Application Approved';
  static const String statusApprovedBody =
      'Your officer application has been approved. Use the secure activation '
      'link sent to your verified email to set your password and activate '
      'your account.';
  static const String statusRejectedTitle = 'Application Not Approved';
  static const String statusRejectedBody =
      'Your previous application was not approved. You may review the '
      'feedback, correct your details, and submit a new application. '
      'Previous application records are preserved by the system.';
  static const String statusCorrectionTitle = 'Correction & Reapplication';
  static const String statusCorrectionBody =
      'Please correct the requested information and submit a new officer '
      'application for administrator review.';
  static const String startNewApplication = 'Start New Application';
  static const String correctAndReapply = 'Correct & Reapply';

  // Officer Account Activation
  static const String officerActivationTitle = 'Activate Officer Account';
  static const String officerActivationSubtitle =
      'Set a strong password to complete your approved officer account '
      'activation.';
  static const String activateAccount = 'Activate Account';
  static const String activationInvalidTitle = 'Invalid activation link';
  static const String activationInvalidBody =
      'A valid server-issued activation token is required before setting a '
      'password. Password creation is disabled without backend verification.';
  static const String activationExpiredTitle = 'Activation link expired';
  static const String activationExpiredBody =
      'This officer account activation link has expired. Contact your '
      'administrator for a new secure activation link.';

  // Forgot Password
  static const String forgotPasswordTitle = 'Forgot Password';
  static const String forgotPasswordSubtitle =
      'Enter your email to receive a password reset link.';
  static const String requestPasswordReset = 'Send Reset Link';

  // Reset Password
  static const String resetPasswordTitle = 'Reset Password';
  static const String resetPasswordSubtitle =
      'Create a new password for your DMEAS account.';
  static const String updatePassword = 'Update Password';
  static const String resetInvalidTitle = 'Invalid reset link';
  static const String resetInvalidBody =
      'A valid single-use reset token verified by the backend is required '
      'before updating your password.';
  static const String resetExpiredTitle = 'Reset link expired';
  static const String resetExpiredBody =
      'This password reset link has expired. Request a new password reset '
      'link to continue.';

  // Appearance Settings
  static const String appearanceTitle = 'Appearance';
  static const String appearanceSubtitle = 'Choose your display theme.';
  static const String themeSystemTitle = 'System';
  static const String themeSystemSubtitle = 'Match device theme';
  static const String themeLightTitle = 'Light';
  static const String themeLightSubtitle = 'Clean bright surfaces';
  static const String themeDarkTitle = 'Dark';
  static const String themeDarkSubtitle = 'Neutral charcoal surfaces';

  // Protected route guards
  static const String authRequiredTitle = 'Authentication Required';
  static const String civilianGuardMessage =
      'You must sign in with a verified Civilian account to access the '
      'Civilian Dashboard.';
  static const String officerGuardMessage =
      'You must sign in with an approved and activated Emergency Officer '
      'account to access the Officer Dashboard.';
}
