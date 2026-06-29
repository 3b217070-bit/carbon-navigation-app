// API 金鑰集中管理
//
// 在 lib/config/secrets.dart 定義 kGoogleApiKey（已加入 .gitignore，不會被 commit）
// 參考 secrets.dart.example 建立

import 'secrets.dart';

class AppConfig {
  // Google Maps Platform（Places API、Directions API、Geocoding API）
  static const String googleMapsKey = kGoogleApiKey;
}
