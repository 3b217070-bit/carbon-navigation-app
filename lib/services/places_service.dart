import 'dart:convert';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

class PlaceDetails {
  final LatLng location;
  final String name;
  const PlaceDetails({required this.location, required this.name});
}

class PlacesService {
  final String apiKey;

  const PlacesService(this.apiKey);

  // Returns predictions list; empty list on ZERO_RESULTS; throws on API error
  Future<List<dynamic>> getSuggestions(String input) async {
    final url =
        'https://maps.googleapis.com/maps/api/place/autocomplete/json'
        '?input=$input&key=$apiKey&language=zh-TW';
    final response = await http.get(Uri.parse(url));
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final status = json['status'] as String? ?? '';
    if (status == 'OK') return json['predictions'] as List<dynamic>;
    if (status == 'ZERO_RESULTS') return [];
    throw Exception('Places API ($status): ${json['error_message'] ?? ''}');
  }

  // Returns null if place not found or API error
  Future<PlaceDetails?> getDetails(String placeId) async {
    final url =
        'https://maps.googleapis.com/maps/api/place/details/json'
        '?place_id=$placeId&key=$apiKey&language=zh-TW';
    final response = await http.get(Uri.parse(url));
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (json['status'] != 'OK') return null;
    final result = json['result'] as Map<String, dynamic>;
    final loc = result['geometry']['location'] as Map<String, dynamic>;
    return PlaceDetails(
      location: LatLng(loc['lat'] as double, loc['lng'] as double),
      name: result['name'] as String? ?? '',
    );
  }

  // Tries Nearby Places (50 m radius) first for POI name, falls back to Geocoding address
  Future<String> getLocationName(LatLng pos) async {
    final nearbyUrl =
        'https://maps.googleapis.com/maps/api/place/nearbysearch/json'
        '?location=${pos.latitude},${pos.longitude}'
        '&radius=50&key=$apiKey&language=zh-TW';
    try {
      final response = await http.get(Uri.parse(nearbyUrl));
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      if (json['status'] == 'OK' && (json['results'] as List).isNotEmpty) {
        final name = (json['results'] as List)[0]['name'] as String?;
        if (name != null && name.isNotEmpty) return name;
      }
    } catch (_) {}

    final geocodeUrl =
        'https://maps.googleapis.com/maps/api/geocode/json'
        '?latlng=${pos.latitude},${pos.longitude}&key=$apiKey&language=zh-TW';
    try {
      final response = await http.get(Uri.parse(geocodeUrl));
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      if (json['status'] == 'OK' && (json['results'] as List).isNotEmpty) {
        return (json['results'] as List)[0]['formatted_address'] as String? ??
            '地圖選定位置';
      }
    } catch (_) {}
    return '地圖選定位置';
  }
}
