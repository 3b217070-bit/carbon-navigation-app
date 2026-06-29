import '../constants/emission_factors.dart';

enum FuelType { gasoline, electric, none }

class VehicleOption {
  final String name;
  final double carbonFactor; // kg CO₂/km
  final FuelType fuelType;
  final double effortFactor;
  final double costFactor;
  final bool supportsNavigation;

  const VehicleOption({
    required this.name,
    required this.carbonFactor,
    required this.fuelType,
    required this.effortFactor,
    required this.costFactor,
    required this.supportsNavigation,
  });
}

// 所有係數定義見 lib/constants/emission_factors.dart
const List<VehicleOption> vehicleOptions = [
  // --- 汽車類 ---
  VehicleOption(
    name: '汽車 (純燃油)',
    carbonFactor: EmissionFactors.car,
    fuelType: FuelType.gasoline,
    effortFactor: 0.1,
    costFactor: 0.8,
    supportsNavigation: true,
  ),
  VehicleOption(
    name: '汽車 (油電混合 Hybrid)',
    carbonFactor: EmissionFactors.carHybrid,
    fuelType: FuelType.gasoline,
    effortFactor: 0.1,
    costFactor: 0.6,
    supportsNavigation: true,
  ),
  VehicleOption(
    name: '汽車 (純電動 EV)',
    carbonFactor: EmissionFactors.carEv,
    fuelType: FuelType.electric,
    effortFactor: 0.1,
    costFactor: 0.4,
    supportsNavigation: true,
  ),

  // --- 機車類 ---
  VehicleOption(
    name: '機車 (一般白牌)',
    carbonFactor: EmissionFactors.motoWhite,
    fuelType: FuelType.gasoline,
    effortFactor: 0.3,
    costFactor: 0.4,
    supportsNavigation: true,
  ),
  VehicleOption(
    name: '機車 (黃/紅牌重機)',
    carbonFactor: EmissionFactors.motoHeavy,
    fuelType: FuelType.gasoline,
    effortFactor: 0.3,
    costFactor: 0.6,
    supportsNavigation: true,
  ),
  VehicleOption(
    name: '電動機車 (如 Gogoro)',
    carbonFactor: EmissionFactors.motoElectric,
    fuelType: FuelType.electric,
    effortFactor: 0.3,
    costFactor: 0.3,
    supportsNavigation: true,
  ),

  // --- 大眾運輸與其他 ---
  VehicleOption(
    name: '公車 / 客運',
    carbonFactor: EmissionFactors.bus,
    fuelType: FuelType.none,
    effortFactor: 0.2,
    costFactor: 0.2,
    supportsNavigation: true,
  ),
  VehicleOption(
    name: '捷運 (MRT)',
    carbonFactor: EmissionFactors.mrt,
    fuelType: FuelType.none,
    effortFactor: 0.2,
    costFactor: 0.3,
    supportsNavigation: true,
  ),
  VehicleOption(
    name: '台鐵',
    carbonFactor: EmissionFactors.tra,
    fuelType: FuelType.none,
    effortFactor: 0.2,
    costFactor: 0.3,
    supportsNavigation: true,
  ),
  VehicleOption(
    name: '高鐵',
    carbonFactor: EmissionFactors.hsr,
    fuelType: FuelType.none,
    effortFactor: 0.1,
    costFactor: 0.6,
    supportsNavigation: true,
  ),
  VehicleOption(
    name: '腳踏車 / 步行',
    carbonFactor: 0.0,
    fuelType: FuelType.none,
    effortFactor: 0.9,
    costFactor: 0.0,
    supportsNavigation: true,
  ),
];
