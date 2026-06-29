import 'dart:convert';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import '../models/vehicle.dart';
import '../constants/emission_factors.dart';
import 'fuel_price_service.dart';

class RouteCompareItem {
  final String name;
  final String emoji;
  final double distanceKm;
  final int durationMin;
  final double carbonKg;
  final String costLabel;
  final bool isAvailable;
  final VehicleOption matchingVehicle;

  const RouteCompareItem({
    required this.name,
    required this.emoji,
    required this.distanceKm,
    required this.durationMin,
    required this.carbonKg,
    required this.costLabel,
    required this.isAvailable,
    required this.matchingVehicle,
  });
}

class RouteComparisonService {
  static Future<List<RouteCompareItem>> compare({
    required LatLng origin,
    required LatLng destination,
    required String apiKey,
  }) async {
    // 五個 API 請求並行：機車單獨查詢以迴避高速公路/快速道路
    final responses = await Future.wait([
      _fetch(origin, destination, 'driving', apiKey),
      _fetch(origin, destination, 'transit', apiKey),
      _fetch(origin, destination, 'bicycling', apiKey),
      _fetch(origin, destination, 'walking', apiKey),
      _fetch(origin, destination, 'driving', apiKey, avoid: 'highways|tolls'),
    ]);

    final driving   = responses[0];
    final transit   = responses[1];
    final cycling   = responses[2];
    final walking   = responses[3];
    final motoRoute = responses[4]; // 避開高速公路的機車路線

    final car  = vehicleOptions.firstWhere((v) => v.name == '汽車 (純燃油)');
    final moto = vehicleOptions.firstWhere((v) => v.name == '機車 (一般白牌)');
    final mrt  = vehicleOptions.firstWhere((v) => v.name == '捷運 (MRT)');
    final bike = vehicleOptions.firstWhere((v) => v.name == '腳踏車 / 步行');

    final items = <RouteCompareItem>[
      _build('大眾運輸', '🚇', transit, mrt, '依票價'),
      _buildFuel('汽車',  '🚗', driving,   car,  EmissionFactors.carGasolineKmPerL),
      _buildFuel('機車',  '🏍', motoRoute, moto, EmissionFactors.motoWhiteKmPerL),
      _build('腳踏車', '🚲', cycling, bike, '免費'),
      _build('步行',   '🚶', walking, bike, '免費'),
    ];

    // 可用的按碳排升序，無法取得的排最後
    items.sort((a, b) {
      if (a.isAvailable == b.isAvailable) {
        return a.carbonKg.compareTo(b.carbonKg);
      }
      return a.isAvailable ? -1 : 1;
    });

    return items;
  }

  static RouteCompareItem _build(
    String name, String emoji,
    Map<String, dynamic>? data,
    VehicleOption vehicle,
    String costLabel,
  ) {
    if (data == null) {
      return RouteCompareItem(
        name: name, emoji: emoji,
        distanceKm: 0, durationMin: 0,
        carbonKg: 0, costLabel: '-',
        isAvailable: false, matchingVehicle: vehicle,
      );
    }
    final dist = data['distanceKm'] as double;
    return RouteCompareItem(
      name: name, emoji: emoji,
      distanceKm: dist,
      durationMin: data['durationMin'] as int,
      carbonKg: dist * vehicle.carbonFactor,
      costLabel: costLabel,
      isAvailable: true,
      matchingVehicle: vehicle,
    );
  }

  static RouteCompareItem _buildFuel(
    String name, String emoji,
    Map<String, dynamic>? data,
    VehicleOption vehicle,
    double efficiencyKmPerL,
  ) {
    if (data == null) {
      return RouteCompareItem(
        name: name, emoji: emoji,
        distanceKm: 0, durationMin: 0,
        carbonKg: 0, costLabel: '-',
        isAvailable: false, matchingVehicle: vehicle,
      );
    }
    final dist = data['distanceKm'] as double;
    final cost = dist / efficiencyKmPerL * FuelPriceService.oilPrice;
    return RouteCompareItem(
      name: name, emoji: emoji,
      distanceKm: dist,
      durationMin: data['durationMin'] as int,
      carbonKg: dist * vehicle.carbonFactor,
      costLabel: 'NT\$${cost.toStringAsFixed(0)}',
      isAvailable: true,
      matchingVehicle: vehicle,
    );
  }

  static Future<Map<String, dynamic>?> _fetch(
    LatLng origin, LatLng destination, String mode, String apiKey, {
    String? avoid,
  }) async {
    final avoidParam = avoid != null ? '&avoid=$avoid' : '';
    try {
      final uri = Uri.parse(
        'https://maps.googleapis.com/maps/api/directions/json'
        '?origin=${origin.latitude},${origin.longitude}'
        '&destination=${destination.latitude},${destination.longitude}'
        '&mode=$mode$avoidParam&key=$apiKey&language=zh-TW',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 12));
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['status'] != 'OK') return null;
      final leg = (json['routes'] as List).first['legs'][0];
      return {
        'distanceKm': (leg['distance']['value'] as int) / 1000.0,
        'durationMin': ((leg['duration']['value'] as int) / 60).round(),
      };
    } catch (_) {
      return null;
    }
  }
}
