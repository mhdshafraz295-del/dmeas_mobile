class GisZone {
  const GisZone({
    required this.id,
    required this.name,
    required this.zoneType,
    required this.shapeType,
    required this.district,
    this.centerLatitude,
    this.centerLongitude,
    this.radiusMeters,
    this.polygonCoordinates = const <(double, double)>[],
    this.description,
  });

  final int id;
  final String name;
  final String zoneType;
  final String shapeType;
  final String district;
  final double? centerLatitude;
  final double? centerLongitude;
  final double? radiusMeters;
  final List<(double, double)> polygonCoordinates;
  final String? description;

  factory GisZone.fromJson(Map<String, Object?> json) {
    double? number(Object? value) =>
        value is num ? value.toDouble() : double.tryParse('$value');
    final Object? raw = json['polygonCoordinates'];
    final List<(double, double)> coordinates = <(double, double)>[];
    if (raw is List<Object?>) {
      for (final Object? point in raw) {
        if (point is List<Object?> && point.length >= 2) {
          final double? lat = number(point[0]);
          final double? lng = number(point[1]);
          if (lat != null && lng != null) coordinates.add((lat, lng));
        }
      }
    }
    return GisZone(
      id: int.tryParse('${json['id'] ?? ''}') ?? 0,
      name: '${json['name'] ?? 'Zone'}',
      zoneType: '${json['zoneType'] ?? 'emergency'}',
      shapeType: '${json['shapeType'] ?? 'circle'}',
      district: '${json['district'] ?? ''}',
      centerLatitude: number(json['centerLatitude']),
      centerLongitude: number(json['centerLongitude']),
      radiusMeters: number(json['radiusMeters']),
      polygonCoordinates: coordinates,
      description: json['description'] as String?,
    );
  }
}

class GisPlace {
  const GisPlace({
    required this.id,
    required this.name,
    required this.placeType,
    required this.district,
    required this.latitude,
    required this.longitude,
    this.address,
    this.contactName,
    this.contactPhone,
    this.contactEmail,
    this.notes,
  });

  final int id;
  final String name;
  final String placeType;
  final String district;
  final double latitude;
  final double longitude;
  final String? address;
  final String? contactName;
  final String? contactPhone;
  final String? contactEmail;
  final String? notes;

  factory GisPlace.fromJson(Map<String, Object?> json) {
    double number(Object? value) =>
        value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
    return GisPlace(
      id: int.tryParse('${json['id'] ?? ''}') ?? 0,
      name: '${json['name'] ?? 'Safe location'}',
      placeType: '${json['placeType'] ?? 'safe_point'}',
      district: '${json['district'] ?? ''}',
      latitude: number(json['latitude']),
      longitude: number(json['longitude']),
      address: json['address'] as String?,
      contactName: json['contactName'] as String?,
      contactPhone: json['contactPhone'] as String?,
      contactEmail: json['contactEmail'] as String?,
      notes: json['notes'] as String?,
    );
  }
}

class GisLocationUpdate {
  const GisLocationUpdate({
    required this.id,
    required this.userName,
    required this.latitude,
    required this.longitude,
    required this.recordedAt,
    this.userId,
    this.responseTeamId,
    this.teamName,
    this.district,
  });

  final int id;
  final String userName;
  final String? teamName;
  final String? district;
  final double latitude;
  final double longitude;
  final DateTime recordedAt;
  final int? userId;
  final int? responseTeamId;

  factory GisLocationUpdate.fromJson(Map<String, Object?> json) =>
      GisLocationUpdate(
        id: int.tryParse('${json['id'] ?? ''}') ?? 0,
        userName: '${json['userName'] ?? 'Officer'}',
        teamName: json['teamName'] as String?,
        userId: int.tryParse('${json['userId'] ?? ''}'),
        responseTeamId: int.tryParse('${json['responseTeamId'] ?? ''}'),
        district: json['district'] as String?,
        latitude: json['latitude'] is num
            ? (json['latitude'] as num).toDouble()
            : double.tryParse('${json['latitude']}') ?? 0,
        longitude: json['longitude'] is num
            ? (json['longitude'] as num).toDouble()
            : double.tryParse('${json['longitude']}') ?? 0,
        recordedAt:
            DateTime.tryParse('${json['recordedAt'] ?? ''}') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

class GisZoneEvent {
  const GisZoneEvent({
    required this.id,
    required this.zoneName,
    required this.userName,
    required this.eventType,
    required this.occurredAt,
    this.teamName,
  });
  final int id;
  final String zoneName;
  final String userName;
  final String? teamName;
  final String eventType;
  final DateTime occurredAt;

  factory GisZoneEvent.fromJson(Map<String, Object?> json) => GisZoneEvent(
    id: int.tryParse('${json['id'] ?? ''}') ?? 0,
    zoneName: '${json['zoneName'] ?? 'Emergency zone'}',
    userName: '${json['userName'] ?? 'Officer'}',
    teamName: json['teamName'] as String?,
    eventType: '${json['eventType'] ?? ''}',
    occurredAt:
        DateTime.tryParse('${json['occurredAt'] ?? ''}') ??
        DateTime.fromMillisecondsSinceEpoch(0),
  );
}
