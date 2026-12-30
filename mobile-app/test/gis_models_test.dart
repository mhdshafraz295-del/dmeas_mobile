import 'package:flutter_test/flutter_test.dart';
import 'package:dmeas_mobile/features/gis/models/gis_models.dart';

void main() {
  group('GIS response models', () {
    test('decodes circular zone coordinates and metadata', () {
      final GisZone zone = GisZone.fromJson(<String, Object?>{
        'id': 4,
        'name': 'River flood zone',
        'zoneType': 'emergency',
        'shapeType': 'circle',
        'district': 'Colombo',
        'centerLatitude': '6.9271000',
        'centerLongitude': 79.8612,
        'radiusMeters': '850',
      });

      expect(zone.id, 4);
      expect(zone.centerLatitude, 6.9271);
      expect(zone.radiusMeters, 850);
    });

    test('decodes polygon coordinates and safe location contacts', () {
      final GisZone polygon = GisZone.fromJson(<String, Object?>{
        'id': 8,
        'name': 'Coastal restricted area',
        'zoneType': 'restricted',
        'shapeType': 'polygon',
        'district': 'Galle',
        'polygonCoordinates': <List<num>>[
          <num>[6.0, 80.0],
          <num>[6.1, 80.0],
          <num>[6.1, 80.1],
        ],
      });
      final GisPlace place = GisPlace.fromJson(<String, Object?>{
        'id': 19,
        'name': 'Central Hospital',
        'placeType': 'hospital',
        'district': 'Galle',
        'latitude': '6.0329',
        'longitude': 80.2168,
        'contactPhone': '0910000000',
      });

      expect(polygon.polygonCoordinates, <(double, double)>[
        (6, 80),
        (6.1, 80),
        (6.1, 80.1),
      ]);
      expect(place.latitude, 6.0329);
      expect(place.contactPhone, '0910000000');
    });

    test('decodes authorized location and zone event timestamps', () {
      final GisLocationUpdate update =
          GisLocationUpdate.fromJson(<String, Object?>{
            'id': 22,
            'userId': 7,
            'userName': 'Officer One',
            'responseTeamId': 3,
            'teamName': 'Rescue Team A',
            'latitude': 6.9,
            'longitude': 79.8,
            'recordedAt': '2026-12-30T10:00:00.000Z',
          });
      final GisZoneEvent event = GisZoneEvent.fromJson(<String, Object?>{
        'id': 2,
        'zoneName': 'Flood area',
        'userName': 'Officer One',
        'eventType': 'entered',
        'occurredAt': '2026-12-30T10:01:00.000Z',
      });

      expect(update.userId, 7);
      expect(update.responseTeamId, 3);
      expect(update.recordedAt.toUtc().year, 2026);
      expect(event.eventType, 'entered');
      expect(event.occurredAt.toUtc().minute, 1);
    });
  });
}
