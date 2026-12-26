import 'package:flutter_test/flutter_test.dart';
import 'package:dmeas_mobile/core/constants/app_constants.dart';
import 'package:dmeas_mobile/core/utils/validators.dart';

void main() {
  group('Validators', () {
    test('validates email addresses accurately', () {
      expect(Validators.email(''), isNotNull);
      expect(Validators.email('invalid-email'), isNotNull);
      expect(Validators.email('user@domain.lk'), isNull);
    });

    test('validates phone numbers accurately', () {
      expect(Validators.phoneNumber(''), isNotNull);
      expect(Validators.phoneNumber('12345'), isNotNull);
      expect(Validators.phoneNumber('+94 77 123 4567'), isNull);
      expect(Validators.phoneNumber('0771234567'), isNull);
    });

    test('validates password strength and confirmation', () {
      expect(Validators.newPassword('short1'), isNotNull);
      expect(Validators.newPassword('onlyletters'), isNotNull);
      expect(Validators.newPassword('12345678'), isNotNull);
      expect(Validators.newPassword('Secure123'), isNull);

      expect(Validators.confirmPassword('Different1', 'Secure123'), isNotNull);
      expect(Validators.confirmPassword('Secure123', 'Secure123'), isNull);
    });

    test('validates 25 Sri Lankan districts', () {
      expect(AppConstants.sriLankaDistricts.length, 25);
      expect(Validators.district(null), isNotNull);
      expect(Validators.district('UnknownCity'), isNotNull);
      expect(Validators.district('Colombo'), isNull);
      expect(Validators.district('Jaffna'), isNull);
    });

    test('validates employment proof file type and 5 MB limit', () {
      expect(
        Validators.employmentProofFile(
          fileName: 'proof.pdf',
          sizeBytes: 1024 * 500,
        ),
        isNull,
      );
      expect(
        Validators.employmentProofFile(
          fileName: 'badge.JPEG',
          sizeBytes: 2 * 1024 * 1024,
        ),
        isNull,
      );
      expect(
        Validators.employmentProofFile(fileName: 'script.exe', sizeBytes: 1024),
        isNotNull,
      );
      expect(
        Validators.employmentProofFile(
          fileName: 'oversized.pdf',
          sizeBytes: AppConstants.maxDocumentSizeBytes + 1,
        ),
        isNotNull,
      );
      expect(
        Validators.employmentProofFile(fileName: 'empty.png', sizeBytes: 0),
        isNotNull,
      );
    });
  });
}
