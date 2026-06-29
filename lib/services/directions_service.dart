import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

import '../models/vehicle.dart';
import '../models/route_preference.dart';
import 'route_engine.dart';

class DirectionsResult {
  final double distanceKm;
  final String durationText;
  final String distanceText;
  final String selectionNote;
  final List<LatLng> polylinePoints;
  final List<Map<String, dynamic>> transitSteps;
  final LatLngBounds bounds;
  final String mode; // 'driving' | 'transit' | 'walking'

  const DirectionsResult({
    required this.distanceKm,
    required this.durationText,
    required this.distanceText,
    required this.selectionNote,
    required this.polylinePoints,
    required this.transitSteps,
    required this.bounds,
    required this.mode,
  });
}

class DirectionsService {
  final String apiKey;

  const DirectionsService(this.apiKey);

  Future<DirectionsResult?> getDirections({
    required LatLng origin,
    required LatLng destination,
    required VehicleOption vehicle,
    required RoutePreference preference,
    bool avoidFreeways = false,
    bool avoidExpressways = false,
    bool avoidFerries = false,
  }) async {
    final mode = _travelMode(vehicle);
    final avoidList = [
      if (avoidExpressways) 'highways',
      if (avoidFreeways) 'tolls',
      if (avoidFerries) 'ferries',
    ];
    final avoidParam =
        avoidList.isNotEmpty ? '&avoid=${avoidList.join('|')}' : '';
    final needsAlternatives = preference != RoutePreference.fastest;
    final altParam =
        (needsAlternatives && mode != 'transit') ? '&alternatives=true' : '';

    final url =
        'https://maps.googleapis.com/maps/api/directions/json?'
        'origin=${origin.latitude},${origin.longitude}'
        '&destination=${destination.latitude},${destination.longitude}'
        '&mode=$mode$avoidParam$altParam'
        '&key=$apiKey&language=zh-TW';

    try {
      final response = await http.get(Uri.parse(url));
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      if (json['status'] != 'OK') return null;

      final allRoutes = json['routes'] as List;
      final transportMode = _toTransportMode(vehicle);
      final routeMode = _toRouteMode(preference);

      final candidates = allRoutes.asMap().entries.map((e) {
        return GoogleMapsParser.fromDirectionsJson(
          e.value as Map<String, dynamic>,
          transportMode,
          routeId: '${e.key}',
        );
      }).toList();

      final engineResults = RouteEngine.selectBestRoutes(
        candidates: candidates,
        modes: [routeMode],
      );

      final bestResult = engineResults[routeMode]!;
      final selectedRoute =
          allRoutes[int.parse(bestResult.route.routeId)] as Map<String, dynamic>;
      final selectionNote = _buildSelectionNote(bestResult, allRoutes.length);

      final legs = selectedRoute['legs'][0] as Map<String, dynamic>;
      final distanceKm = (legs['distance']['value'] as int) / 1000.0;
      final durationText = legs['duration']['text'] as String;
      final distanceText = legs['distance']['text'] as String;

      final rawBounds = selectedRoute['bounds'] as Map<String, dynamic>;
      final bounds = LatLngBounds(
        southwest: LatLng(
          rawBounds['southwest']['lat'] as double,
          rawBounds['southwest']['lng'] as double,
        ),
        northeast: LatLng(
          rawBounds['northeast']['lat'] as double,
          rawBounds['northeast']['lng'] as double,
        ),
      );

      final transitSteps =
          mode == 'transit' ? _parseTransitSteps(legs) : <Map<String, dynamic>>[];

      final polylinePoints =
          PolylinePoints.decodePolyline(
            selectedRoute['overview_polyline']['points'] as String,
          ).map((p) => LatLng(p.latitude, p.longitude)).toList();

      return DirectionsResult(
        distanceKm: distanceKm,
        durationText: durationText,
        distanceText: distanceText,
        selectionNote: selectionNote,
        polylinePoints: polylinePoints,
        transitSteps: transitSteps,
        bounds: bounds,
        mode: mode,
      );
    } catch (e) {
      debugPrint('路線錯誤: $e');
      return null;
    }
  }

  // Maps VehicleOption to Directions API travel mode
  static String _travelMode(VehicleOption vehicle) {
    final n = vehicle.name;
    if (n.contains('公車') ||
        n.contains('捷運') ||
        n.contains('台鐵') ||
        n.contains('高鐵')) {
      return 'transit';
    }
    if (n.contains('腳踏車') || n.contains('步行')) return 'walking';
    return 'driving';
  }

  static TransportMode _toTransportMode(VehicleOption vehicle) {
    final n = vehicle.name;
    if (n.contains('捷運')) return TransportMode.mrt;
    if (n.contains('台鐵')) return TransportMode.tra;
    if (n.contains('高鐵')) return TransportMode.hsr;
    if (n.contains('公車') || n.contains('大眾')) return TransportMode.transit;
    if (n.contains('步行')) return TransportMode.walking;
    if (n.contains('電動腳踏車')) return TransportMode.eBicycle;
    if (n.contains('腳踏車')) return TransportMode.bicycle;
    if (n.contains('機車')) return TransportMode.motorcycle;
    return TransportMode.car;
  }

  static RouteMode _toRouteMode(RoutePreference pref) {
    switch (pref) {
      case RoutePreference.fastest:
        return RouteMode.fastest;
      case RoutePreference.shortest:
        return RouteMode.shortest;
      case RoutePreference.lowestCarbon:
        return RouteMode.lowCarbon;
    }
  }

  static String _buildSelectionNote(RouteResult result, int routeCount) {
    if (routeCount <= 1 || result.mode == RouteMode.fastest) return '';
    final r = result.route;
    switch (result.mode) {
      case RouteMode.shortest:
        return '從 $routeCount 條路線中選最短（${r.totalDistanceKm.toStringAsFixed(1)} km）';
      case RouteMode.lowCarbon:
        return '從 $routeCount 條路線中選碳排最低（${r.totalDistanceKm.toStringAsFixed(1)} km，含壅塞係數）';
      case RouteMode.fastest:
        return '';
    }
  }

  static List<Map<String, dynamic>> _parseTransitSteps(
      Map<String, dynamic> legs) {
    final steps = <Map<String, dynamic>>[];
    for (final step in legs['steps'] as List) {
      if (step['travel_mode'] == 'WALKING') {
        steps.add({
          'type': 'WALKING',
          'instruction': _stripHtml(step['html_instructions'] as String),
          'distance': step['distance']['text'],
          'duration': step['duration']['text'],
        });
      } else if (step['travel_mode'] == 'TRANSIT') {
        final details = step['transit_details'];
        steps.add({
          'type': 'TRANSIT',
          'line': details['line']['short_name'] ?? details['line']['name'],
          'vehicle': details['line']['vehicle']['type'],
          'departure': details['departure_stop']['name'],
          'arrival': details['arrival_stop']['name'],
          'num_stops': details['num_stops'],
        });
      }
    }
    return steps;
  }

  static String _stripHtml(String text) =>
      text.replaceAll(RegExp(r'<[^>]*>|&[^;]+;'), '');
}
