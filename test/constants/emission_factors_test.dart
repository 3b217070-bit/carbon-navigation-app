import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_projects/constants/emission_factors.dart';

void main() {
  group('EmissionFactors — 基礎常數', () {
    test('gasolineKgPerLiter 符合環境部 2024 公告值', () {
      expect(EmissionFactors.gasolineKgPerLiter, 2.2631);
    });

    test('gridKgPerKwh 符合台電 113 年排碳係數', () {
      expect(EmissionFactors.gridKgPerKwh, 0.474);
    });
  });

  group('EmissionFactors — 衍生係數與基礎係數一致', () {
    test('car = gasolineKgPerLiter / carGasolineKmPerL', () {
      expect(
        EmissionFactors.car,
        closeTo(EmissionFactors.gasolineKgPerLiter / EmissionFactors.carGasolineKmPerL, 1e-9),
      );
    });

    test('carHybrid = gasolineKgPerLiter / carHybridKmPerL', () {
      expect(
        EmissionFactors.carHybrid,
        closeTo(EmissionFactors.gasolineKgPerLiter / EmissionFactors.carHybridKmPerL, 1e-9),
      );
    });

    test('carEv = gridKgPerKwh / carEvKmPerKwh', () {
      expect(
        EmissionFactors.carEv,
        closeTo(EmissionFactors.gridKgPerKwh / EmissionFactors.carEvKmPerKwh, 1e-9),
      );
    });

    test('motoWhite = gasolineKgPerLiter / motoWhiteKmPerL', () {
      expect(
        EmissionFactors.motoWhite,
        closeTo(EmissionFactors.gasolineKgPerLiter / EmissionFactors.motoWhiteKmPerL, 1e-9),
      );
    });

    test('motoElectric = gridKgPerKwh / motoElectricKmPerKwh', () {
      expect(
        EmissionFactors.motoElectric,
        closeTo(EmissionFactors.gridKgPerKwh / EmissionFactors.motoElectricKmPerKwh, 1e-9),
      );
    });
  });

  group('EmissionFactors — 大小關係合理性', () {
    test('純電汽車 < 油電混合 < 純燃油汽車（每公里碳排）', () {
      expect(EmissionFactors.carEv, lessThan(EmissionFactors.carHybrid));
      expect(EmissionFactors.carHybrid, lessThan(EmissionFactors.car));
    });

    test('機車碳排 < 汽車碳排', () {
      expect(EmissionFactors.motoWhite, lessThan(EmissionFactors.car));
    });

    test('高鐵、台鐵、公車碳排 < 機車碳排', () {
      // mrt(0.075) > motoWhite(≈0.066)：捷運官方係數略高於機車，符合台北捷運公司公告值
      expect(EmissionFactors.hsr, lessThan(EmissionFactors.motoWhite));
      expect(EmissionFactors.tra, lessThan(EmissionFactors.motoWhite));
      expect(EmissionFactors.bus, lessThan(EmissionFactors.motoWhite));
    });

    test('捷運係數略高於機車（官方數據：0.075 vs ≈0.066）', () {
      // 捷運含基礎設施能耗分攤，與 125cc 機車實際油耗相近
      expect(EmissionFactors.mrt, greaterThan(EmissionFactors.motoWhite));
      expect(EmissionFactors.mrt, lessThan(EmissionFactors.car)); // 仍遠低於汽車
    });

    test('所有係數皆大於零', () {
      const all = [
        EmissionFactors.car,
        EmissionFactors.carHybrid,
        EmissionFactors.carEv,
        EmissionFactors.motoWhite,
        EmissionFactors.motoHeavy,
        EmissionFactors.motoElectric,
        EmissionFactors.mrt,
        EmissionFactors.tra,
        EmissionFactors.hsr,
        EmissionFactors.bus,
        EmissionFactors.eBicycle,
      ];
      for (final f in all) {
        expect(f, greaterThan(0.0), reason: 'factor $f should be > 0');
      }
    });
  });
}
