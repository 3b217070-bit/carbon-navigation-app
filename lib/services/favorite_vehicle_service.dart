import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/vehicle.dart';
import '../models/route_preference.dart';

class FavoriteVehicle {
  final VehicleOption vehicleOption;
  final RoutePreference preference;
  final Map<String, dynamic>? customVehicleData;

  const FavoriteVehicle({
    required this.vehicleOption,
    required this.preference,
    this.customVehicleData,
  });
}

class FavoriteVehicleService {
  static const _favDoc = 'favorite_vehicle';

  static Future<void> save({
    required String uid,
    required VehicleOption vehicleOption,
    required RoutePreference preference,
    Map<String, dynamic>? customVehicleData,
  }) async {
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('settings')
        .doc(_favDoc)
        .set({
      'categoryName': vehicleOption.name,
      'routePreference': preference.name,
      'customVehicleData': customVehicleData,
    });
  }

  static Future<FavoriteVehicle?> load(String uid) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('settings')
          .doc(_favDoc)
          .get();

      if (!doc.exists) return null;

      final data = doc.data()!;
      final categoryName = data['categoryName'] as String?;
      final preferenceName = data['routePreference'] as String?;
      final rawCustomData = data['customVehicleData'];

      Map<String, dynamic>? customData;
      if (rawCustomData != null) {
        customData = Map<String, dynamic>.from(rawCustomData as Map);
      }

      final vehicle = vehicleOptions.firstWhere(
        (v) => v.name == categoryName,
        orElse: () => vehicleOptions.first,
      );

      final preference = RoutePreference.values.firstWhere(
        (p) => p.name == preferenceName,
        orElse: () => RoutePreference.fastest,
      );

      return FavoriteVehicle(
        vehicleOption: vehicle,
        preference: preference,
        customVehicleData: customData,
      );
    } catch (_) {
      return null;
    }
  }
}
