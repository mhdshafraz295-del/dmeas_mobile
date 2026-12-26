import 'dart:typed_data';

/// Live Civilian Incident Report model aligned with Step 1 `/api/incidents`.
class IncidentReport {
  const IncidentReport({
    required this.id,
    required this.reporterUserId,
    this.reporterName,
    this.reporterPhone,
    required this.disasterType,
    this.targetService = 'dmc',
    required this.severity,
    this.isSos = false,
    required this.district,
    required this.locationText,
    required this.description,
    this.photoUrl,
    this.latitude,
    this.longitude,
    this.liveTrackingActive = false,
    this.reporterLocationUpdatedAt,
    this.helpRadiusKm = 1.0,
    this.routeAlertRadiusKm = 5.0,
    this.roadBlocked = false,
    this.suggestedRouteNote,
    this.responderLat,
    this.responderLng,
    this.responderUpdatedAt,
    required this.status,
    this.reviewedByName,
    this.reviewedAt,
    this.reviewNotes,
    required this.createdAt,
    this.relation,
    this.distanceKm,
  });

  final int id;
  final int reporterUserId;
  final String? reporterName;
  final String? reporterPhone;
  final String disasterType;
  final String targetService;
  final String severity;
  final bool isSos;
  final String district;
  final String locationText;
  final String description;
  final String? photoUrl;
  final double? latitude;
  final double? longitude;
  final bool liveTrackingActive;
  final DateTime? reporterLocationUpdatedAt;
  final double helpRadiusKm;
  final double routeAlertRadiusKm;
  final bool roadBlocked;
  final String? suggestedRouteNote;
  final double? responderLat;
  final double? responderLng;
  final DateTime? responderUpdatedAt;
  final String status;
  final String? reviewedByName;
  final DateTime? reviewedAt;
  final String? reviewNotes;
  final DateTime createdAt;
  final String? relation;
  final double? distanceKm;

  bool get isActive =>
      status == 'pending' || status == 'verified' || status == 'dispatched';

  bool get hasResponderLocation => responderLat != null && responderLng != null;

  factory IncidentReport.fromJson(Map<String, Object?> json) {
    int readInt(Object? raw) {
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      if (raw is String) return int.tryParse(raw) ?? 0;
      return 0;
    }

    double? readDouble(Object? raw) {
      if (raw is double) return raw;
      if (raw is num) return raw.toDouble();
      if (raw is String) return double.tryParse(raw);
      return null;
    }

    bool readBool(Object? raw) {
      if (raw is bool) return raw;
      if (raw is num) return raw != 0;
      if (raw is String) return raw.toLowerCase() == 'true' || raw == '1';
      return false;
    }

    String? readOpt(Object? raw) {
      if (raw is! String) return null;
      final String t = raw.trim();
      return t.isEmpty ? null : t;
    }

    DateTime? readDate(Object? raw) {
      if (raw is! String || raw.trim().isEmpty) return null;
      return DateTime.tryParse(raw.trim());
    }

    return IncidentReport(
      id: readInt(json['id']),
      reporterUserId: readInt(json['reporterUserId']),
      reporterName: readOpt(json['reporterName']),
      reporterPhone: readOpt(json['reporterPhone']),
      disasterType:
          (json['disasterType'] as String?)?.trim().toLowerCase() ?? 'other',
      targetService:
          (json['targetService'] as String?)?.trim().toLowerCase() ?? 'dmc',
      severity:
          (json['severity'] as String?)?.trim().toLowerCase() ?? 'moderate',
      isSos: readBool(json['isSos']),
      district: (json['district'] as String?)?.trim() ?? '',
      locationText: (json['locationText'] as String?)?.trim() ?? '',
      description: (json['description'] as String?)?.trim() ?? '',
      photoUrl: readOpt(json['photoUrl']),
      latitude: readDouble(json['latitude']),
      longitude: readDouble(json['longitude']),
      liveTrackingActive: readBool(json['liveTrackingActive']),
      reporterLocationUpdatedAt: readDate(json['reporterLocationUpdatedAt']),
      helpRadiusKm: readDouble(json['helpRadiusKm']) ?? 1.0,
      routeAlertRadiusKm: readDouble(json['routeAlertRadiusKm']) ?? 5.0,
      roadBlocked: readBool(json['roadBlocked']),
      suggestedRouteNote: readOpt(json['suggestedRouteNote']),
      responderLat: readDouble(json['responderLat']),
      responderLng: readDouble(json['responderLng']),
      responderUpdatedAt: readDate(json['responderUpdatedAt']),
      status: (json['status'] as String?)?.trim().toLowerCase() ?? 'pending',
      reviewedByName: readOpt(json['reviewedByName']),
      reviewedAt: readDate(json['reviewedAt']),
      reviewNotes: readOpt(json['reviewNotes']),
      createdAt: readDate(json['createdAt']) ?? DateTime.now().toUtc(),
      relation: readOpt(json['relation']),
      distanceKm: readDouble(json['distanceKm']),
    );
  }
}

/// Request payload aligned with `POST /api/incidents` (JSON or multipart photo).
class CreateIncidentRequest {
  const CreateIncidentRequest({
    required this.disasterType,
    this.severity,
    this.isSos = false,
    this.district,
    this.locationText,
    this.description,
    this.latitude,
    this.longitude,
    this.roadBlocked = false,
    this.suggestedRouteNote,
    this.photoBytes,
    this.photoFilename,
    this.photoMimeType,
  });

  final String disasterType;
  final String? severity;
  final bool isSos;
  final String? district;
  final String? locationText;
  final String? description;
  final double? latitude;
  final double? longitude;
  final bool roadBlocked;
  final String? suggestedRouteNote;
  final Uint8List? photoBytes;
  final String? photoFilename;
  final String? photoMimeType;

  bool get hasPhoto => photoBytes != null && photoBytes!.isNotEmpty;

  Map<String, Object?> toJson() {
    String? clean(String? v) {
      if (v == null) return null;
      final String t = v.trim();
      return t.isEmpty ? null : t;
    }

    return <String, Object?>{
      'disaster_type': disasterType,
      if (severity != null) 'severity': severity,
      'is_sos': isSos,
      if (clean(district) != null) 'district': clean(district),
      if (clean(locationText) != null) 'location_text': clean(locationText),
      if (clean(description) != null) 'description': clean(description),
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      'road_blocked': roadBlocked,
      if (roadBlocked && clean(suggestedRouteNote) != null)
        'suggested_route_note': clean(suggestedRouteNote),
    };
  }

  Map<String, String> toMultipartFields() {
    final Map<String, Object?> raw = toJson();
    return raw.map(
      (String key, Object? value) => MapEntry<String, String>(
        key,
        value is bool ? (value ? 'true' : 'false') : value.toString(),
      ),
    );
  }
}

/// Structured response from `POST /api/incidents`.
class CreateIncidentResponse {
  const CreateIncidentResponse({
    required this.incident,
    required this.matchedService,
    required this.helpNearbyCount,
    required this.routeAlertNearbyCount,
    required this.message,
  });

  final IncidentReport incident;
  final String matchedService;
  final int helpNearbyCount;
  final int routeAlertNearbyCount;
  final String message;
}

/// Paginated wrapper for `GET /api/incidents`.
class IncidentListResponse {
  const IncidentListResponse({
    required this.items,
    required this.total,
    required this.page,
    required this.totalPages,
  });

  final List<IncidentReport> items;
  final int total;
  final int page;
  final int totalPages;
}
