import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_projects/services/vehicle_comparison_service.dart';
import 'package:flutter_projects/constants/emission_factors.dart';
import 'package:flutter_projects/models/vehicle.dart';

// 測試用的固定 VehicleOption
const _car = VehicleOption(
  name: '汽車(測試)',
  carbonFactor: EmissionFactors.car,
  fuelType: FuelType.gasoline,
  effortFactor: 0.1,
  costFactor: 0.8,
  supportsNavigation: true,
);

const _ev = VehicleOption(
  name: '電動車(測試)',
  carbonFactor: EmissionFactors.carEv,
  fuelType: FuelType.electric,
  effortFactor: 0.1,
  costFactor: 0.4,
  supportsNavigation: true,
);

const _mrt = VehicleOption(
  name: '捷運(測試)',
  carbonFactor: EmissionFactors.mrt,
  fuelType: FuelType.none,
  effortFactor: 0.2,
  costFactor: 0.3,
  supportsNavigation: true,
);

void main() {
  group('VehicleComparisonService.carbonPerKm', () {
    test('無自訂資料 → 回傳 category.carbonFactor', () {
      expect(
        VehicleComparisonService.carbonPerKm(null, _car),
        EmissionFactors.car,
      );
    });

    test('電動車自訂效率 (km/kWh) → gridKgPerKwh / 效率', () {
      final data = {'Average fuel consumption (km/kWh)': '9.3'};
      final expected = EmissionFactors.gridKgPerKwh / 9.3;
      expect(
        VehicleComparisonService.carbonPerKm(data, _ev),
        closeTo(expected, 1e-9),
      );
    });

    test('燃油車自訂效率 (km/L) → gasolineKgPerLiter / 效率', () {
      final data = {'Average fuel consumption (km/L)': '15.0'};
      final expected = EmissionFactors.gasolineKgPerLiter / 15.0;
      expect(
        VehicleComparisonService.carbonPerKm(data, _car),
        closeTo(expected, 1e-9),
      );
    });

    test('燃油車使用備用欄位 "Average fuel consumption"', () {
      final data = {'Average fuel consumption': '12.0'};
      final expected = EmissionFactors.gasolineKgPerLiter / 12.0;
      expect(
        VehicleComparisonService.carbonPerKm(data, _car),
        closeTo(expected, 1e-9),
      );
    });

    test('效率為零 → fallback 到 category.carbonFactor', () {
      final data = {'Average fuel consumption (km/L)': '0'};
      expect(
        VehicleComparisonService.carbonPerKm(data, _car),
        EmissionFactors.car,
      );
    });

    test('效率為無效字串 → fallback 到 category.carbonFactor', () {
      final data = {'Average fuel consumption (km/L)': 'N/A'};
      expect(
        VehicleComparisonService.carbonPerKm(data, _car),
        EmissionFactors.car,
      );
    });

    test('EV 欄位優先於燃油欄位', () {
      final data = {
        'Average fuel consumption (km/kWh)': '10.0',
        'Average fuel consumption (km/L)': '15.0',
      };
      final expected = EmissionFactors.gridKgPerKwh / 10.0;
      expect(
        VehicleComparisonService.carbonPerKm(data, _ev),
        closeTo(expected, 1e-9),
      );
    });
  });

  group('VehicleComparisonService.compareAll', () {
    test('結果依 carbonPerKm 升冪排列', () {
      final vehicles = [
        const VehicleInput(name: '汽車', category: _car, slot: 0),
        const VehicleInput(name: '捷運', category: _mrt, slot: 1),
        const VehicleInput(name: '電動車', category: _ev, slot: 2),
      ];
      final results = VehicleComparisonService.compareAll(
        vehicles: vehicles,
        dailyKm: 10.0,
        annualDays: 200,
      );
      for (int i = 0; i < results.length - 1; i++) {
        expect(results[i].carbonPerKm, lessThanOrEqualTo(results[i + 1].carbonPerKm));
      }
    });

    test('annualCarbon = dailyKm × annualDays × factor', () {
      final vehicles = [
        const VehicleInput(name: '汽車', category: _car, slot: 0),
      ];
      final results = VehicleComparisonService.compareAll(
        vehicles: vehicles,
        dailyKm: 20.0,
        annualDays: 250,
      );
      final expected = 20.0 * 250 * EmissionFactors.car;
      expect(results.first.annualCarbon, closeTo(expected, 1e-9));
    });

    test('slot 欄位保留原始索引', () {
      final vehicles = [
        const VehicleInput(name: '汽車', category: _car, slot: 5),
      ];
      final results = VehicleComparisonService.compareAll(
        vehicles: vehicles,
        dailyKm: 10.0,
        annualDays: 100,
      );
      expect(results.first.slot, 5);
    });

    test('totalKm getter = dailyKm × annualDays', () {
      final vehicles = [
        const VehicleInput(name: '汽車', category: _car, slot: 0),
      ];
      final results = VehicleComparisonService.compareAll(
        vehicles: vehicles,
        dailyKm: 15.0,
        annualDays: 300,
      );
      expect(results.first.totalKm, closeTo(4500.0, 1e-9));
    });
  });

  group('VehicleComparisonService.equivalentTrees', () {
    test('18 kg 省碳 = 1 棵樹', () {
      expect(VehicleComparisonService.equivalentTrees(18.0), 1);
    });

    test('900 kg 省碳 = 50 棵樹（一棵樹一生吸碳量）', () {
      expect(VehicleComparisonService.equivalentTrees(900.0), 50);
    });

    test('零省碳 = 0 棵樹', () {
      expect(VehicleComparisonService.equivalentTrees(0.0), 0);
    });

    test('四捨五入：27 kg ≈ 1.5 棵 → 2 棵', () {
      expect(VehicleComparisonService.equivalentTrees(27.0), 2);
    });
  });
}
