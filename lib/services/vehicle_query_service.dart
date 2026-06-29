import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/vehicle_data.dart';

class VehicleQueryService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  // 1. 取得所有不重複的廠牌 (用於第一個下拉選單)
  // 注意：因為資料量大，這裡建議用 query 的方式，或是在匯入時另存一個廠牌清單
  Future<List<String>> getBrands() async {
    try {
      // 這裡是一個簡單但可能較耗資源的作法，進階作法是在背景維護一個廠牌 Index
      QuerySnapshot snapshot = await _db.collection('VehicleData')
          .limit(1000) // 限制數量確保效能
          .get();

      final brands = snapshot.docs
          .map((doc) => doc['廠牌']?.toString().trim() ?? '')
          .where((name) => name.isNotEmpty)
          .toSet() // 轉成 Set 自動去重
          .toList();

      brands.sort(); // 字母排序
      return brands;
    } catch (e) {
      print("❌ 取得廠牌失敗: $e");
      return [];
    }
  }

  // 2. 根據廠牌搜尋型號
  Future<List<VehicleInfo>> searchVehiclesByBrand(String brand) async {
    try {
      QuerySnapshot snapshot = await _db.collection('VehicleData')
          .where('廠牌', isEqualTo: brand)
          .get();

      return snapshot.docs
          .map((doc) => VehicleInfo.fromFirestore(doc.data() as Map<String, dynamic>))
          .toList();
    } catch (e) {
      print("❌ 搜尋型號失敗: $e");
      return [];
    }
  }
}