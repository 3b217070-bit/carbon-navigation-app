import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_projects/services/carbon_calculator.dart';
import 'package:flutter_projects/constants/emission_factors.dart';

void main() {
  group('calculateCarbon', () {
    test('距離乘以係數', () {
      expect(calculateCarbon(10.0, 0.184), closeTo(1.84, 1e-9));
    });

    test('距離為零時回傳零', () {
      expect(calculateCarbon(0.0, EmissionFactors.car), 0.0);
    });

    test('係數為零時回傳零（腳踏車/步行）', () {
      expect(calculateCarbon(10.0, 0.0), 0.0);
    });

    test('使用真實汽車係數：10 km 行程', () {
      final carbon = calculateCarbon(10.0, EmissionFactors.car);
      // car ≈ 0.184 kg/km → 10 km ≈ 1.84 kg
      expect(carbon, closeTo(EmissionFactors.car * 10.0, 1e-9));
      expect(carbon, greaterThan(1.0)); // 汽車 10 km > 1 kg CO₂
    });

    test('使用捷運係數：10 km 行程明顯少於汽車', () {
      final carCarbon = calculateCarbon(10.0, EmissionFactors.car);
      final mrtCarbon = calculateCarbon(10.0, EmissionFactors.mrt);
      expect(mrtCarbon, lessThan(carCarbon));
    });
  });
}
