import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:dmeas_mobile/core/constants/app_constants.dart';

/// Result of a safe GPS + reverse-geocoding lookup.
class ResolvedLocation {
  const ResolvedLocation({
    required this.latitude,
    required this.longitude,
    this.matchedDistrict,
    this.suggestedLandmark,
  });

  final double latitude;
  final double longitude;
  final String? matchedDistrict;
  final String? suggestedLandmark;

  String get formattedCoordinates =>
      LocationHelper.formatCoordinates(latitude, longitude);
}

/// Real place suggestion returned by OpenStreetMap Nominatim (Sri Lanka).
class PlaceSuggestion {
  const PlaceSuggestion({
    required this.displayName,
    required this.shortLabel,
    required this.latitude,
    required this.longitude,
    required this.district,
  });

  final String displayName;
  final String shortLabel;
  final double latitude;
  final double longitude;
  final String district;
}

/// Safe cross-platform GPS, 25-district Sri Lanka nearest-centroid fallback,
/// and OpenStreetMap Nominatim autocomplete helper.
class LocationHelper {
  const LocationHelper();

  /// Reference centroids for all 25 Sri Lankan districts so GPS never falls back
  /// to "Unknown" when offline or on an emulator.
  static const Map<String, (double, double)> sriLankaDistrictCoordinates =
      <String, (double, double)>{
        'Ampara': (7.2975, 81.6820),
        'Anuradhapura': (8.3114, 80.4037),
        'Badulla': (6.9934, 81.0550),
        'Batticaloa': (7.7310, 81.6747),
        'Colombo': (6.9271, 79.8612),
        'Galle': (6.0535, 80.2210),
        'Gampaha': (7.0873, 80.0144),
        'Hambantota': (6.1429, 81.1212),
        'Jaffna': (9.6615, 80.0255),
        'Kalutara': (6.5854, 79.9607),
        'Kandy': (7.2906, 80.6337),
        'Kegalle': (7.2513, 80.3464),
        'Kilinochchi': (9.3961, 80.3982),
        'Kurunegala': (7.4863, 80.3647),
        'Mannar': (8.9810, 79.9044),
        'Matale': (7.4675, 80.6234),
        'Matara': (5.9549, 80.5550),
        'Monaragala': (6.8728, 81.3507),
        'Mullaitivu': (9.2671, 80.8142),
        'Nuwara Eliya': (6.9497, 80.7891),
        'Polonnaruwa': (7.9403, 81.0188),
        'Puttalam': (8.0362, 79.8283),
        'Ratnapura': (6.6828, 80.3992),
        'Trincomalee': (8.5874, 81.2152),
        'Vavuniya': (8.7542, 80.4982),
      };

  static String formatCoordinates(double latitude, double longitude) {
    final String latDir = latitude >= 0 ? 'N' : 'S';
    final String lngDir = longitude >= 0 ? 'E' : 'W';
    return '${latitude.abs().toStringAsFixed(4)}° $latDir, '
        '${longitude.abs().toStringAsFixed(4)}° $lngDir';
  }

  static double haversineDistanceKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const double earthRadiusKm = 6371.0;
    final double dLat = _toRadians(lat2 - lat1);
    final double dLng = _toRadians(lng2 - lng1);
    final double a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusKm * c;
  }

  static double _toRadians(double deg) => deg * (math.pi / 180.0);

  /// Finds the nearest Sri Lankan district from the 25-district centroid table.
  static String nearestSriLankaDistrict(double latitude, double longitude) {
    String closest = 'Colombo';
    double bestDist = double.infinity;
    for (final MapEntry<String, (double, double)> entry
        in sriLankaDistrictCoordinates.entries) {
      final (double dLat, double dLng) = entry.value;
      final double dist = haversineDistanceKm(latitude, longitude, dLat, dLng);
      if (dist < bestDist) {
        bestDist = dist;
        closest = entry.key;
      }
    }
    return closest;
  }

  /// Returns a valid Sri Lankan district name, never `"Unknown"` or empty.
  static String safeDistrictName(
    String? rawDistrict, {
    double? latitude,
    double? longitude,
  }) {
    final String trimmed = (rawDistrict ?? '').trim();
    if (trimmed.isNotEmpty && trimmed.toLowerCase() != 'unknown') {
      final String? matched = matchSriLankaDistrict(<String?>[trimmed]);
      if (matched != null) return matched;
      return trimmed;
    }
    if (latitude != null && longitude != null) {
      return nearestSriLankaDistrict(latitude, longitude);
    }
    return 'Colombo';
  }

  /// Returns reference `(lat, lng)` coordinates for a Sri Lankan district,
  /// falling back to Colombo `(6.9271, 79.8612)` so maps always render.
  static (double, double) districtCoordinates(String? district) {
    final String? matched = matchSriLankaDistrict(<String?>[district]);
    if (matched != null && sriLankaDistrictCoordinates.containsKey(matched)) {
      return sriLankaDistrictCoordinates[matched]!;
    }
    return sriLankaDistrictCoordinates['Colombo']!;
  }

  Future<ResolvedLocation?> fetchCurrentLocation({
    bool reverseGeocode = true,
  }) async {
    try {
      final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return null;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      final Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );

      String? matchedDistrict;
      String? landmark;

      // `geocoding` plugin does not support Web; skip cleanly on kIsWeb.
      if (reverseGeocode && !kIsWeb) {
        try {
          final List<geo.Placemark> placemarks = await geo.Geocoding()
              .placemarkFromCoordinates(position.latitude, position.longitude);
          if (placemarks.isNotEmpty) {
            final geo.Placemark p = placemarks.first;
            matchedDistrict = matchSriLankaDistrict(<String?>[
              p.subAdministrativeArea,
              p.administrativeArea,
              p.locality,
              p.subLocality,
            ]);
            final List<String> parts = <String>[
              if ((p.street ?? '').trim().isNotEmpty) p.street!.trim(),
              if ((p.subLocality ?? '').trim().isNotEmpty)
                p.subLocality!.trim(),
              if ((p.locality ?? '').trim().isNotEmpty) p.locality!.trim(),
            ];
            if (parts.isNotEmpty) {
              landmark = parts.toSet().take(2).join(', ');
            }
          }
        } catch (_) {
          // Offline or geocoder unavailable; fall back to nearest district below.
        }
      }

      // Never fall back to "Unknown" — always resolve nearest Sri Lanka district.
      matchedDistrict ??= nearestSriLankaDistrict(
        position.latitude,
        position.longitude,
      );

      // Clean coordinate label fallback when no street/locality is returned.
      landmark ??= formatCoordinates(position.latitude, position.longitude);

      return ResolvedLocation(
        latitude: position.latitude,
        longitude: position.longitude,
        matchedDistrict: matchedDistrict,
        suggestedLandmark: landmark,
      );
    } catch (_) {
      return null;
    }
  }

  /// Searches real Sri Lankan places via OpenStreetMap Nominatim.
  Future<List<PlaceSuggestion>> searchSriLankaPlaces(
    String query, {
    http.Client? client,
  }) async {
    final String trimmed = query.trim();
    if (trimmed.length < 3) return const <PlaceSuggestion>[];

    final Uri uri = Uri.https('nominatim.openstreetmap.org', '/search', <String, String>{
      'format': 'json',
      'addressdetails': '1',
      'countrycodes': 'lk',
      'limit': '5',
      'q': trimmed,
    });

    final http.Client httpClient = client ?? http.Client();
    final bool shouldClose = client == null;
    try {
      final http.Response res = await httpClient
          .get(
            uri,
            headers: const <String, String>{
              'Accept': 'application/json',
              'User-Agent': 'DMEAS-Mobile/1.0 (Disaster Management Sri Lanka)',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (res.statusCode < 200 || res.statusCode >= 300) {
        return const <PlaceSuggestion>[];
      }

      final Object? decoded = jsonDecode(res.body);
      if (decoded is! List<Object?>) return const <PlaceSuggestion>[];

      final List<PlaceSuggestion> results = <PlaceSuggestion>[];
      for (final Object? item in decoded) {
        if (item is! Map<String, Object?>) continue;
        final double? lat = double.tryParse('${item['lat'] ?? ''}');
        final double? lng = double.tryParse('${item['lon'] ?? ''}');
        final String display = (item['display_name'] as String?)?.trim() ?? '';
        if (lat == null || lng == null || display.isEmpty) continue;

        final Map<String, Object?>? addr =
            item['address'] is Map<String, Object?>
            ? item['address'] as Map<String, Object?>
            : null;
        final String district =
            matchSriLankaDistrict(<String?>[
              addr?['state_district'] as String?,
              addr?['county'] as String?,
              addr?['city'] as String?,
              addr?['town'] as String?,
              display,
            ]) ??
            nearestSriLankaDistrict(lat, lng);

        final List<String> parts = display
            .split(',')
            .map((String s) => s.trim())
            .where((String s) => s.isNotEmpty)
            .toList();
        final String shortLabel = parts.take(2).join(', ');

        results.add(
          PlaceSuggestion(
            displayName: display,
            shortLabel: shortLabel.isNotEmpty ? shortLabel : display,
            latitude: lat,
            longitude: lng,
            district: district,
          ),
        );
      }
      return results;
    } catch (_) {
      return const <PlaceSuggestion>[];
    } finally {
      if (shouldClose) {
        httpClient.close();
      }
    }
  }

  /// Fuzzy-matches geocoder region names against Sri Lanka's 25 districts.
  static String? matchSriLankaDistrict(List<String?> candidates) {
    for (final String? raw in candidates) {
      if (raw == null || raw.trim().isEmpty) continue;
      final String normalized = raw
          .toLowerCase()
          .replaceAll('district', '')
          .trim();
      for (final String district in AppConstants.sriLankaDistricts) {
        final String dLower = district.toLowerCase();
        if (normalized == dLower ||
            normalized.contains(dLower) ||
            dLower.contains(normalized)) {
          return district;
        }
      }
    }
    return null;
  }
}
