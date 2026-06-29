// 全專題碳排相關係數的單一來源。
// 修改此檔會同步影響 vehicle.dart、route_engine.dart、
// vehicle_comparison_service.dart、route_comparison_service.dart。

class EmissionFactors {
  // ── 基礎排放係數 ────────────────────────────────────────────────────────────
  // 來源：行政院環境部溫室氣體排放係數管理表（2024）
  static const double gasolineKgPerLiter = 2.2631; // kg CO₂/L（車用無鉛汽油）

  // 來源：台灣電力公司 113 年度電力排碳係數（2024）
  static const double gridKgPerKwh = 0.474; // kg CO₂e/kWh

  // ── 各車種預設效率（台灣實際道路條件） ─────────────────────────────────────
  static const double carGasolineKmPerL    = 12.3; // 燃油轎車（台灣平均）
  static const double carHybridKmPerL      = 21.6; // 油電混合
  static const double carEvKmPerKwh        =  9.3; // 純電轎車
  static const double motoWhiteKmPerL      = 34.0; // 白牌機車 125cc（實際道路）
  static const double motoHeavyKmPerL      = 21.3; // 黃/紅牌重機
  static const double motoElectricKmPerKwh = 23.5; // 電動機車（如 Gogoro）

  // ── 各車種碳排係數（kg CO₂/km） ────────────────────────────────────────────
  static const double car          = gasolineKgPerLiter / carGasolineKmPerL;    // ≈ 0.184
  static const double carHybrid    = gasolineKgPerLiter / carHybridKmPerL;      // ≈ 0.105
  static const double carEv        = gridKgPerKwh       / carEvKmPerKwh;        // ≈ 0.051
  static const double motoWhite    = gasolineKgPerLiter / motoWhiteKmPerL;      // ≈ 0.066
  static const double motoHeavy    = gasolineKgPerLiter / motoHeavyKmPerL;      // ≈ 0.106
  static const double motoElectric = gridKgPerKwh       / motoElectricKmPerKwh; // ≈ 0.020

  // ── 大眾運輸碳排係數（kg CO₂e/人公里） ─────────────────────────────────────
  // 來源：台北捷運公司 113 年碳足跡盤查（官方）
  static const double mrt = 0.075;
  // 來源：環境部運具排放統計推估（電氣化+柴電混合路網加權平均）
  static const double tra = 0.041;
  // 來源：台灣高鐵年報能耗統計推估（純電、高載客率）
  static const double hsr = 0.027;
  // 來源：低碳運輸統計推估，20–50 g/人公里取中間值
  static const double bus = 0.035;
  // 電動腳踏車（電網碳排）
  static const double eBicycle = 0.003;
}
