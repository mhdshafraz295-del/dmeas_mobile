/// Outcome status for asynchronous service operations.
enum ServiceResultStatus {
  success,
  serviceUnavailable,
  unauthorized,
  invalidOrExpiredToken,
  validationError,
  failure,
}

/// Typed wrapper returned by Phase 1 repository and service abstractions.
///
/// In Phase 1 (frontend-only), unconnected backend calls explicitly return
/// [ServiceResult.unavailable] so the UI never fakes success.
class ServiceResult<T> {
  const ServiceResult._({
    required this.status,
    required this.message,
    this.data,
  });

  const ServiceResult.success({required String message, T? data})
    : this._(status: ServiceResultStatus.success, message: message, data: data);

  const ServiceResult.unavailable(String message)
    : this._(status: ServiceResultStatus.serviceUnavailable, message: message);

  const ServiceResult.invalidOrExpired(String message)
    : this._(
        status: ServiceResultStatus.invalidOrExpiredToken,
        message: message,
      );

  const ServiceResult.failure(String message)
    : this._(status: ServiceResultStatus.failure, message: message);

  final ServiceResultStatus status;
  final String message;
  final T? data;

  bool get isSuccess => status == ServiceResultStatus.success;
  bool get isUnavailable => status == ServiceResultStatus.serviceUnavailable;
}
