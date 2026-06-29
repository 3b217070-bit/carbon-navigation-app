import 'package:shared_preferences/shared_preferences.dart';

class FuelPriceService {
  static const _lastUpdatedKey = 'price_last_updated';
  static SharedPreferences? _prefs;

  static Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  static const List<String> oilTypes = ['92', '95', '98', '柴油'];

  static const Map<String, double> _defaults = {
    'price_92': 28.0,
    'price_95': 30.0,
    'price_98': 32.2,
    'price_diesel': 25.5,
    'electric_price': 3.0,
  };

  // 充電情境中間值
  static const Map<String, double> chargingScenarioDefaults = {
    'home': 3.0,   // 在家充電：2–4 元/度的中間值
    'public': 7.0, // 公共充電站：6–8 元/度的中間值
  };

  static String get chargingScenario =>
      _prefs?.getString('charging_scenario') ?? 'home';

  static String get selectedOilType =>
      _prefs?.getString('oil_type') ?? '95';

  static double get oilPrice => getAllOilPrices()[selectedOilType] ?? 30.0;

  static double get electricPrice =>
      _prefs?.getDouble('electric_price') ?? _defaults['electric_price']!;

  static Map<String, double> getAllOilPrices() => {
        '92': _prefs?.getDouble('price_92') ?? _defaults['price_92']!,
        '95': _prefs?.getDouble('price_95') ?? _defaults['price_95']!,
        '98': _prefs?.getDouble('price_98') ?? _defaults['price_98']!,
        '柴油': _prefs?.getDouble('price_diesel') ?? _defaults['price_diesel']!,
      };

  static DateTime? get lastUpdated {
    final ms = _prefs?.getInt(_lastUpdatedKey);
    return ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  static Future<void> save({
    String? oilType,
    Map<String, double>? oilPrices,
    double? electricPrice,
    String? chargingScenario,
    bool updateTimestamp = false,
  }) async {
    if (oilType != null) await _prefs?.setString('oil_type', oilType);
    if (oilPrices != null) {
      final keys = {'92': 'price_92', '95': 'price_95', '98': 'price_98', '柴油': 'price_diesel'};
      for (final entry in keys.entries) {
        final price = oilPrices[entry.key];
        if (price != null && price > 0) await _prefs?.setDouble(entry.value, price);
      }
    }
    if (electricPrice != null && electricPrice > 0) {
      await _prefs?.setDouble('electric_price', electricPrice);
    }
    if (chargingScenario != null) {
      await _prefs?.setString('charging_scenario', chargingScenario);
    }
    if (updateTimestamp) {
      await _prefs?.setInt(_lastUpdatedKey, DateTime.now().millisecondsSinceEpoch);
    }
  }
}
