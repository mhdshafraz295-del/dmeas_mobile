/// Supported display languages for tri-lingual emergency alerts.
enum AlertLanguage {
  en('EN'),
  si('සිං'),
  ta('தமிழ்');

  const AlertLanguage(this.label);
  final String label;
}

/// Live Emergency Alert model aligned with `GET /api/alerts`.
class EmergencyAlert {
  const EmergencyAlert({
    required this.id,
    required this.title,
    required this.message,
    this.titleSi,
    this.messageSi,
    this.titleTa,
    this.messageTa,
    required this.disasterType,
    required this.severity,
    required this.targetDistricts,
    required this.status,
    required this.createdAt,
    this.resolvedAt,
    this.createdByName,
  });

  final int id;
  final String title;
  final String message;
  final String? titleSi;
  final String? messageSi;
  final String? titleTa;
  final String? messageTa;
  final String disasterType;
  final String severity;
  final List<String> targetDistricts;
  final String status;
  final DateTime createdAt;
  final DateTime? resolvedAt;
  final String? createdByName;

  /// Returns the title in [language], falling back to English if unavailable.
  String localizedTitle(AlertLanguage language) {
    final String? candidate = switch (language) {
      AlertLanguage.en => title,
      AlertLanguage.si => titleSi,
      AlertLanguage.ta => titleTa,
    };
    if (candidate != null && candidate.trim().isNotEmpty) {
      return candidate.trim();
    }
    return title;
  }

  /// Returns the message in [language], falling back to English if unavailable.
  String localizedMessage(AlertLanguage language) {
    final String? candidate = switch (language) {
      AlertLanguage.en => message,
      AlertLanguage.si => messageSi,
      AlertLanguage.ta => messageTa,
    };
    if (candidate != null && candidate.trim().isNotEmpty) {
      return candidate.trim();
    }
    return message;
  }

  bool hasTranslation(AlertLanguage language) {
    return switch (language) {
      AlertLanguage.en => true,
      AlertLanguage.si =>
        (titleSi?.trim().isNotEmpty ?? false) ||
            (messageSi?.trim().isNotEmpty ?? false),
      AlertLanguage.ta =>
        (titleTa?.trim().isNotEmpty ?? false) ||
            (messageTa?.trim().isNotEmpty ?? false),
    };
  }

  bool get isNational => targetDistricts.contains('ALL');

  factory EmergencyAlert.fromJson(Map<String, Object?> json) {
    final List<String> districts = <String>[];
    final Object? rawDistricts = json['targetDistricts'];
    if (rawDistricts is List<Object?>) {
      for (final Object? item in rawDistricts) {
        if (item != null && item.toString().trim().isNotEmpty) {
          districts.add(item.toString().trim());
        }
      }
    }

    final int parsedId = switch (json['id']) {
      final int v => v,
      final num v => v.toInt(),
      final String v => int.tryParse(v) ?? 0,
      _ => 0,
    };

    return EmergencyAlert(
      id: parsedId,
      title: (json['title'] as String?)?.trim() ?? '',
      message: (json['message'] as String?)?.trim() ?? '',
      titleSi: _nullableTrimmed(json['title_si']),
      messageSi: _nullableTrimmed(json['message_si']),
      titleTa: _nullableTrimmed(json['title_ta']),
      messageTa: _nullableTrimmed(json['message_ta']),
      disasterType:
          ((json['disasterType'] ?? json['disaster_type']) as String?)
              ?.trim()
              .toLowerCase() ??
          'other',
      severity:
          (json['severity'] as String?)?.trim().toLowerCase() ?? 'moderate',
      targetDistricts: districts,
      status: (json['status'] as String?)?.trim().toLowerCase() ?? 'active',
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now().toUtc(),
      resolvedAt: json['resolvedAt'] is String
          ? DateTime.tryParse(json['resolvedAt'] as String)
          : null,
      createdByName: _nullableTrimmed(json['createdByName']),
    );
  }

  static String? _nullableTrimmed(Object? raw) {
    if (raw is! String) return null;
    final String trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Paginated response wrapper for `GET /api/alerts`.
class AlertListResponse {
  const AlertListResponse({
    required this.items,
    required this.total,
    required this.page,
    required this.totalPages,
  });

  final List<EmergencyAlert> items;
  final int total;
  final int page;
  final int totalPages;
}

/// Request payload aligned with `POST /api/alerts`.
class CreateAlertRequest {
  const CreateAlertRequest({
    required this.title,
    required this.message,
    required this.disasterType,
    required this.severity,
    required this.targetDistricts,
    this.titleSi,
    this.messageSi,
    this.titleTa,
    this.messageTa,
  });

  final String title;
  final String message;
  final String disasterType;
  final String severity;
  final List<String> targetDistricts;
  final String? titleSi;
  final String? messageSi;
  final String? titleTa;
  final String? messageTa;

  Map<String, Object?> toJson() {
    String? cleanOptional(String? v) {
      if (v == null) return null;
      final String t = v.trim();
      return t.isEmpty ? null : t;
    }

    return <String, Object?>{
      'title': title.trim(),
      'message': message.trim(),
      'disaster_type': disasterType,
      'severity': severity,
      'target_districts': targetDistricts,
      if (cleanOptional(titleSi) != null) 'title_si': cleanOptional(titleSi),
      if (cleanOptional(messageSi) != null)
        'message_si': cleanOptional(messageSi),
      if (cleanOptional(titleTa) != null) 'title_ta': cleanOptional(titleTa),
      if (cleanOptional(messageTa) != null)
        'message_ta': cleanOptional(messageTa),
    };
  }
}
