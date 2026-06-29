import '../models/vehicle.dart';
import '../constants/emission_factors.dart';

// 樹木年均吸碳量（換算值）
// 來源：林業署碳匯資料；一棵樹一生約吸收 900 kg CO₂，
// 以平均樹齡 50 年換算年均吸收量（900 ÷ 50 = 18.0 kg/year）
const double _treeCO2PerYear = 18.0; // kg CO₂/year

class VehicleInput {
  final String name;
  final Map<String, dynamic>? data;
  final VehicleOption category;
  final int slot; // original index before sorting

  const VehicleInput({
    required this.name,
    required this.category,
    required this.slot,
    this.data,
  });
}

class VehicleResult {
  final int slot;
  final String name;
  final double carbonPerKm;
  final double annualCarbon;
  final double dailyKm;
  final int annualDays;

  const VehicleResult({
    required this.slot,
    required this.name,
    required this.carbonPerKm,
    required this.annualCarbon,
    required this.dailyKm,
    required this.annualDays,
  });

  double get totalKm => dailyKm * annualDays;
}

class VehicleComparisonService {
  static double carbonPerKm(Map<String, dynamic>? vehicleData, VehicleOption category) {
    if (vehicleData != null) {
      final evStr = vehicleData['Average fuel consumption (km/kWh)']?.toString() ?? '';
      final evEff = double.tryParse(evStr);
      if (evEff != null && evEff > 0) return EmissionFactors.gridKgPerKwh / evEff;

      final fuelStr = (vehicleData['Average fuel consumption (km/L)'] ??
              vehicleData['Average fuel consumption'] ?? '').toString();
      final fuelEff = double.tryParse(fuelStr);
      if (fuelEff != null && fuelEff > 0) return EmissionFactors.gasolineKgPerLiter / fuelEff;
    }
    return category.carbonFactor;
  }

  static List<VehicleResult> compareAll({
    required List<VehicleInput> vehicles,
    required double dailyKm,
    required int annualDays,
  }) {
    final totalKm = dailyKm * annualDays;
    final results = vehicles.map((v) {
      final factor = carbonPerKm(v.data, v.category);
      return VehicleResult(
        slot: v.slot,
        name: v.name,
        carbonPerKm: factor,
        annualCarbon: totalKm * factor,
        dailyKm: dailyKm,
        annualDays: annualDays,
      );
    }).toList();

    results.sort((a, b) => a.carbonPerKm.compareTo(b.carbonPerKm));
    return results;
  }

  static int equivalentTrees(double savingKg) => (savingKg / _treeCO2PerYear).round();
}
