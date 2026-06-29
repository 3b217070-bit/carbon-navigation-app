class VehicleInfo {
  final String brand;         // 廠牌
  final String model;         // 型號
  final String displacement;  // 排氣量/排檔
  final double efficiency;    // 測試值 (公里/公升 或 公里/度)
  final String fuelType;      // 能源種類

  VehicleInfo({
    required this.brand,
    required this.model,
    required this.displacement,
    required this.efficiency,
    required this.fuelType,
  });

  // 從 Firestore 的 Map 轉換回來
  factory VehicleInfo.fromFirestore(Map<String, dynamic> data) {
    return VehicleInfo(
      brand: data['廠牌']?.toString() ?? '未知',
      model: data['型號']?.toString() ?? '未知',
      displacement: data['排氣量']?.toString() ?? '',
      // 將字串或數字安全轉為 double，政府資料有時會是字串
      efficiency: double.tryParse(data['測試值']?.toString() ?? '0') ?? 0.0,
      fuelType: data['能源種類']?.toString() ?? '汽油',
    );
  }
}