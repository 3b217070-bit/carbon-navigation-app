import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/vehicle.dart';
import '../models/route_preference.dart';
import '../services/favorite_vehicle_service.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {

  // 💡 安全抓取車型名稱
  String _getModelName(Map<String, dynamic> data) {
    return (data['Model Name'] ?? data['型號'] ?? '未知車型').toString();
  }

  // 🌟 安全抓取能效數值
  String _getEfficiency(Map<String, dynamic> data) {
    final evEff = data['Average fuel consumption (km/kWh)'];
    if (evEff != null) return '$evEff km/kWh';
    return (data['Average fuel consumption (km/L)'] ??
        data['Average fuel consumption'] ??
        data['能效測試值'] ??
        '未提供').toString();
  }

  // 動態抓取排氣量（電動車顯示「電動」）
  String _getCC(Map<String, dynamic> data) {
    if (data['Fuel Type']?.toString() == '電動') return '電動';
    var ccKey = data.keys.firstWhere(
            (k) => k.toString().toLowerCase().contains('exhaust volume') || k.toString().contains('排氣量'),
        orElse: () => ''
    );
    return ccKey.isNotEmpty ? (data[ccKey]?.toString() ?? '未知') : '未知';
  }

  // 基礎設定
  VehicleOption _selectedCategory = vehicleOptions.first;
  RoutePreference _selectedPreference = RoutePreference.fastest;
  bool _argsApplied = false;

  // 🚀 本地 JSON 數據相關
  List<dynamic> _allVehicles = [];
  List<String> _allBrands = [];
  String? _selectedBrand;
  List<Map<String, dynamic>> _models = [];
  Map<String, dynamic>? _selectedModelData;

  bool _isLoading = true;
  String? _savedFavoriteLabel;
  bool _isSavingFavorite = false;

  @override
  void initState() {
    super.initState();
    _loadLocalJsonData();
    _loadSavedFavoriteLabel();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsApplied) return;
    _argsApplied = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      final vehicle = args['vehicle'] as VehicleOption?;
      final preference = args['preference'] as RoutePreference?;
      if (vehicle != null) _selectedCategory = vehicle;
      if (preference != null) _selectedPreference = preference;
    }
  }

  Future<void> _loadSavedFavoriteLabel() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final fav = await FavoriteVehicleService.load(uid);
    if (!mounted || fav == null) return;
    final label = fav.customVehicleData != null
        ? (fav.customVehicleData!['Display Name'] ??
            fav.customVehicleData!['Model Name'] ??
            fav.vehicleOption.name).toString()
        : fav.vehicleOption.name;
    setState(() => _savedFavoriteLabel = label);
  }

  Future<void> _saveAsFavorite() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    setState(() => _isSavingFavorite = true);
    try {
      await FavoriteVehicleService.save(
        uid: uid,
        vehicleOption: _selectedCategory,
        preference: _selectedPreference,
        customVehicleData: _selectedModelData,
      );
      final label = _selectedModelData != null
          ? (_selectedModelData!['Display Name'] ??
              _selectedModelData!['Model Name'] ??
              _selectedCategory.name).toString()
          : _selectedCategory.name;
      setState(() => _savedFavoriteLabel = label);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⭐ 已設為常用車輛！下次開啟 App 將自動套用'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('儲存失敗，請稍後再試'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingFavorite = false);
    }
  }

  Future<void> _loadLocalJsonData() async {
    setState(() => _isLoading = true);
    try {
      final motoStr = await rootBundle.loadString('assets/motorcycle.json');
      final carStr = await rootBundle.loadString('assets/car.json');
      final motoData = json.decode(motoStr) as List<dynamic>;
      final carData = json.decode(carStr) as List<dynamic>;

      setState(() {
        _allVehicles = [...motoData, ...carData];
        _updateBrandsByCategory(_selectedCategory);
        _isLoading = false;
      });
    } catch (e) {
      print("❌ 讀取 JSON 失敗: $e");
      setState(() => _isLoading = false);
    }
  }

  // 🌟 自動容錯的車輛分類判斷
  bool _isVehicleMatchingCategory(Map<String, dynamic> v, VehicleOption category) {
    try {
      String catName = category.name;

      if (catName.contains('大眾') || catName.contains('步行')) return false;

      var typeKey = v.keys.firstWhere(
              (k) => k.toString().toLowerCase() == 'type' || k.toString() == '類別',
          orElse: () => ''
      );
      String type = typeKey.isNotEmpty ? (v[typeKey] ?? '').toString().toUpperCase() : '';

      bool isCarData = type.contains('汽車') || type.contains('CAR');
      bool isMotoData = !isCarData;

      double cc = 0;
      String rawCc = _getCC(v);
      if (rawCc != '未知' && rawCc.toUpperCase() != 'NULL') {
        String ccStr = rawCc.replaceAll(RegExp(r'[^0-9.]'), '');
        cc = double.tryParse(ccStr) ?? 0;
      }

      if (catName.contains('汽車')) {
        if (!isCarData) return false;
        String fuelType = v['Fuel Type']?.toString() ?? '';
        if (catName.contains('純電動') || catName.contains('EV')) return fuelType == '電動';
        return fuelType == '汽油' || fuelType.isEmpty;
      }
      if (catName.contains('機車') && !catName.contains('重機') && !catName.contains('黃') && !catName.contains('紅')) return isMotoData && cc <= 250;
      if (catName.contains('重機') || catName.contains('黃') || catName.contains('紅')) return isMotoData && cc >= 251;

      return false;
    } catch (e) {
      return false;
    }
  }

  void _onCategoryChanged(VehicleOption? category) {
    if (category == null) return;
    setState(() {
      _selectedCategory = category;
      _updateBrandsByCategory(category);
    });
  }

  void _updateBrandsByCategory(VehicleOption category) {
    _selectedBrand = null;
    _selectedModelData = null;
    _models = [];

    if (category.name.contains('大眾') || category.name.contains('步行')) {
      _allBrands = [];
      return;
    }

    _allBrands = _allVehicles.where((v) {
      return _isVehicleMatchingCategory(v as Map<String, dynamic>, category);
    })
        .map((v) => v['Brand']?.toString() ?? '未知廠牌')
        .where((b) => b.isNotEmpty && b != '未知廠牌')
        .toSet()
        .toList();

    _allBrands.sort();
  }

  void _onBrandChanged(String? brand) {
    if (brand == null) return;
    setState(() {
      _selectedBrand = brand;
      _selectedModelData = null;

      // 1. 先篩選出符合該廠牌、排氣量的所有原始車型
      var rawModels = _allVehicles.where((v) {
        Map<String, dynamic> vehicle = v as Map<String, dynamic>;
        bool matchBrand = vehicle['Brand']?.toString() == brand;
        bool matchCategory = _isVehicleMatchingCategory(vehicle, _selectedCategory);
        return matchBrand && matchCategory;
      }).toList();

      // 2. 🌟 核心魔法：智慧過濾相似車款 (去重複)
      Set<String> seenBaseNames = {};
      List<Map<String, dynamic>> cleanModels = [];

      for (var item in rawModels) {
        Map<String, dynamic> vehicle = item as Map<String, dynamic>;
        String rawName = _getModelName(vehicle);

        // 嘗試把名字用空白切開
        List<String> parts = rawName.split(' ');
        String baseName = rawName; // 預設為全名

        if (parts.length > 1) {
          String lastPart = parts.last;
          // 判斷最後一個單字如果長得很像原廠代號 (包含英數字混合且長度大於3)，就把它切掉！
          // 例如："Fighter 150 HZ15V5" -> 判斷 "HZ15V5" 是代號 -> 保留 "Fighter 150"
          if (lastPart.contains(RegExp(r'[A-Za-z]')) &&
              lastPart.contains(RegExp(r'[0-9]')) &&
              lastPart.length >= 4) {
            parts.removeLast();
            baseName = parts.join(' ');
          }
        }

        // 如果這個乾淨的「市售名稱」還沒出現過，就加入選單 (保留第一筆找到的數據當代表)
        if (!seenBaseNames.contains(baseName)) {
          seenBaseNames.add(baseName);

          // 把乾淨的名稱存進一個新的欄位 'Display Name'
          Map<String, dynamic> simplifiedVehicle = Map.from(vehicle);
          simplifiedVehicle['Display Name'] = baseName;
          cleanModels.add(simplifiedVehicle);
        }
      }

      // 將過濾完的乾淨名單交給下拉選單
      _models = cleanModels;
    });
  }

  @override
  Widget build(BuildContext context) {
    bool showVehiclePicker = _selectedCategory.name.contains('汽車') ||
        _selectedCategory.name.contains('機車') ||
        _selectedCategory.name.contains('重機');

    return Scaffold(
      appBar: AppBar(title: const Text('選擇交通工具'), centerTitle: true),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_savedFavoriteLabel != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  border: Border.all(color: Colors.amber.shade300),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.star, color: Colors.amber, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '目前常用：$_savedFavoriteLabel',
                        style: const TextStyle(fontSize: 13, color: Colors.black87),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            const Text('1. 選擇交通大類', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            DropdownButtonFormField<VehicleOption>(
              value: _selectedCategory,
              decoration: const InputDecoration(border: OutlineInputBorder(), labelText: '交通工具類型'),
              items: vehicleOptions.map((v) => DropdownMenuItem(value: v, child: Text(v.name))).toList(),
              onChanged: _onCategoryChanged,
            ),

            const SizedBox(height: 20),

            if (showVehiclePicker) ...[
              const Text('2. 選擇廠牌與具體車型', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),

              // 廠牌選單
              DropdownButtonFormField<String>(
                value: _selectedBrand,
                isExpanded: true,
                hint: Text(_allBrands.isEmpty ? "該類別目前無資料" : "請選擇廠牌"),
                decoration: const InputDecoration(border: OutlineInputBorder()),
                items: _allBrands.isEmpty
                    ? []
                    : _allBrands.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
                onChanged: _allBrands.isEmpty ? null : _onBrandChanged,
              ),

              const SizedBox(height: 12),

              // 🌟 這裡把原本的 Autocomplete 換成了原生的下拉選單 DropdownButtonFormField
              if (_selectedBrand != null)
                DropdownButtonFormField<Map<String, dynamic>>(
                  value: _selectedModelData, // 綁定目前的選擇
                  isExpanded: true, // 確保車款名稱太長時不會超出螢幕
                  hint: const Text("請選擇具體車款"),
                  decoration: const InputDecoration(border: OutlineInputBorder()),
                  items: _models.map((model) {
                    return DropdownMenuItem<Map<String, dynamic>>(
                      value: model,
                      child: Text(
                        model['Display Name'] ?? _getModelName(model),
                        overflow: TextOverflow.ellipsis, // 文字太長會變成 ...
                      ),
                    );
                  }).toList(),
                  onChanged: (selection) {
                    setState(() => _selectedModelData = selection);
                    FocusScope.of(context).unfocus(); // 收起可能存在的鍵盤
                  },
                ),
            ] else ...[
              const Card(
                elevation: 0,
                color: Color(0xFFF0F4F8),
                child: Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Row(
                    children: [
                      Icon(Icons.directions_transit, color: Colors.blueGrey),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '大眾運輸將使用系統預設碳排係數計算，無需選擇具體型號。',
                          style: TextStyle(color: Colors.blueGrey),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 20),

            const Text('3. 選擇路徑偏好', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            DropdownButtonFormField<RoutePreference>(
              value: _selectedPreference,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              items: RoutePreference.values.map((p) => DropdownMenuItem(value: p, child: Text(routePreferenceLabel(p)))).toList(),
              onChanged: (val) => setState(() => _selectedPreference = val!),
            ),

            const SizedBox(height: 24),

            _buildInfoCard(),

            const SizedBox(height: 40),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
                onPressed: () {
                  Navigator.pop(context, {
                    'vehicle': _selectedCategory,
                    'preference': _selectedPreference,
                    'customVehicleData': _selectedModelData,
                  });
                },
                child: const Text('套用設定並返回地圖', style: TextStyle(fontSize: 18)),
              ),
            ),

            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  side: const BorderSide(color: Colors.amber),
                  foregroundColor: Colors.amber.shade800,
                ),
                icon: _isSavingFavorite
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.star_outline),
                label: const Text('設為常用車輛', style: TextStyle(fontSize: 16)),
                onPressed: _isSavingFavorite ? null : _saveAsFavorite,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard() {
    return Card(
      color: Colors.green.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('大類別：${_selectedCategory.name}'),
            if (_selectedModelData != null) ...[
              const Divider(),
              Text('具體車款：${_selectedModelData!['Display Name'] ?? _getModelName(_selectedModelData!)}', style: const TextStyle(fontWeight: FontWeight.bold)),
              if (_selectedModelData!['Fuel Type'] == '電動') ...[
                Text('純電行程：${_selectedModelData!['Electric range (km)'] ?? '未知'} km'),
              ] else ...[
                Text('排氣量：${_getCC(_selectedModelData!)} c.c.'),
              ],
              Text('測試能效：${_getEfficiency(_selectedModelData!)}'),
            ],
            const Divider(),
            Text('路徑偏好：${routePreferenceLabel(_selectedPreference)}'),
          ],
        ),
      ),
    );
  }
}