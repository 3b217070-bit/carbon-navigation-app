import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/vehicle.dart';
import '../services/vehicle_comparison_service.dart';

const _slotColors = [
  Colors.blue,
  Colors.orange,
  Colors.purple,
  Colors.red,
  Colors.teal,
  Colors.brown,
];
const _slotLabels = ['A', 'B', 'C', 'D', 'E', 'F'];
const _maxSlots = 6;
const _minSlots = 2;

class _VehicleEntry {
  VehicleOption category;
  String? brand;
  List<String> brands;
  Map<String, dynamic>? modelData;
  List<Map<String, dynamic>> models;

  _VehicleEntry({
    required this.category,
    this.brand,
    this.brands = const [],
    this.modelData,
    this.models = const [],
  });
}

class ComparePage extends StatefulWidget {
  const ComparePage({super.key});

  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  List<dynamic> _allVehicles = [];
  bool _isLoading = true;

  final _dailyKmCtrl = TextEditingController(text: '20');
  final _annualDaysCtrl = TextEditingController(text: '250');
  final _scrollCtrl = ScrollController();

  late List<_VehicleEntry> _entries;
  List<VehicleResult>? _results;

  @override
  void initState() {
    super.initState();
    _entries = [
      _VehicleEntry(category: vehicleOptions.first),
      _VehicleEntry(category: vehicleOptions.first),
    ];
    _loadData();
  }

  @override
  void dispose() {
    _dailyKmCtrl.dispose();
    _annualDaysCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  // ── 資料載入 ──────────────────────────────────────────────────────────────

  Future<void> _loadData() async {
    try {
      final motoStr = await rootBundle.loadString('assets/motorcycle.json');
      final carStr = await rootBundle.loadString('assets/car.json');
      final all = [
        ...json.decode(motoStr) as List,
        ...json.decode(carStr) as List,
      ];
      setState(() {
        _allVehicles = all;
        for (final e in _entries) {
          e.brands = _brandsForCategory(e.category);
        }
        _isLoading = false;
      });
    } catch (_) {
      setState(() => _isLoading = false);
    }
  }

  // ── 車輛過濾邏輯 ──────────────────────────────────────────────────────────

  static String _cc(Map<String, dynamic> v) {
    if (v['Fuel Type']?.toString() == '電動') return '電動';
    final key = v.keys.firstWhere(
      (k) =>
          k.toString().toLowerCase().contains('exhaust volume') ||
          k.toString().contains('排氣量'),
      orElse: () => '',
    );
    return key.isNotEmpty ? (v[key]?.toString() ?? '未知') : '未知';
  }

  bool _matches(Map<String, dynamic> v, VehicleOption cat) {
    try {
      final name = cat.name;
      if (name.contains('大眾') || name.contains('步行') || name.contains('腳踏')) {
        return false;
      }
      final typeKey = v.keys.firstWhere(
        (k) => k.toString().toLowerCase() == 'type' || k.toString() == '類別',
        orElse: () => '',
      );
      final type = typeKey.isNotEmpty ? (v[typeKey] ?? '').toString().toUpperCase() : '';
      final isCarRow = type.contains('CAR') || type.contains('汽車');
      final fuelType = v['Fuel Type']?.toString() ?? '';
      final rawCc = _cc(v);
      double cc = 0;
      if (rawCc != '未知' && rawCc != '電動') {
        cc = double.tryParse(rawCc.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
      }
      if (name.contains('汽車')) {
        if (!isCarRow) return false;
        if (name.contains('純電動') || name.contains('EV')) return fuelType == '電動';
        return fuelType == '汽油' || fuelType.isEmpty;
      }
      if (name.contains('電動機車')) return !isCarRow && fuelType == '電動';
      if (name.contains('機車') && !name.contains('重機') && !name.contains('黃') && !name.contains('紅')) {
        return !isCarRow && cc <= 250;
      }
      if (name.contains('重機') || name.contains('黃') || name.contains('紅')) {
        return !isCarRow && cc >= 251;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  List<String> _brandsForCategory(VehicleOption cat) {
    if (cat.name.contains('大眾') || cat.name.contains('步行') || cat.name.contains('腳踏')) {
      return [];
    }
    return _allVehicles
        .where((v) => _matches(v as Map<String, dynamic>, cat))
        .map((v) => v['Brand']?.toString() ?? '')
        .where((b) => b.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
  }

  List<Map<String, dynamic>> _modelsForBrandAndCategory(String brand, VehicleOption cat) {
    final raw = _allVehicles
        .where((v) {
          final m = v as Map<String, dynamic>;
          return m['Brand']?.toString() == brand && _matches(m, cat);
        })
        .cast<Map<String, dynamic>>()
        .toList();

    final seen = <String>{};
    final clean = <Map<String, dynamic>>[];
    for (final v in raw) {
      final parts = (v['Model Name']?.toString() ?? '').split(' ');
      String base = v['Model Name']?.toString() ?? '';
      if (parts.length > 1) {
        final last = parts.last;
        if (last.contains(RegExp(r'[A-Za-z]')) &&
            last.contains(RegExp(r'[0-9]')) &&
            last.length >= 4) {
          base = parts.sublist(0, parts.length - 1).join(' ');
        }
      }
      if (seen.add(base)) clean.add({...v, 'Display Name': base});
    }
    return clean;
  }

  // ── 插槽管理 ──────────────────────────────────────────────────────────────

  void _addEntry() {
    if (_entries.length >= _maxSlots) return;
    setState(() {
      final entry = _VehicleEntry(category: vehicleOptions.first);
      entry.brands = _brandsForCategory(entry.category);
      _entries.add(entry);
      _results = null;
    });
  }

  void _removeEntry(int index) {
    if (_entries.length <= _minSlots) return;
    setState(() {
      _entries.removeAt(index);
      _results = null;
    });
  }

  void _onCatChanged(int index, VehicleOption? cat) {
    if (cat == null) return;
    setState(() {
      _entries[index]
        ..category = cat
        ..brand = null
        ..modelData = null
        ..models = []
        ..brands = _brandsForCategory(cat);
      _results = null;
    });
  }

  void _onBrandChanged(int index, String? brand) {
    if (brand == null) return;
    final cat = _entries[index].category;
    setState(() {
      _entries[index]
        ..brand = brand
        ..modelData = null
        ..models = _modelsForBrandAndCategory(brand, cat);
      _results = null;
    });
  }

  // ── 比較 ──────────────────────────────────────────────────────────────────

  void _compare() {
    FocusScope.of(context).unfocus();
    final dailyKm = double.tryParse(_dailyKmCtrl.text) ?? 20;
    final annualDays = int.tryParse(_annualDaysCtrl.text) ?? 250;
    if (dailyKm <= 0 || annualDays <= 0) return;

    for (int i = 0; i < _entries.length; i++) {
      if (_entries[i].brands.isNotEmpty && _entries[i].modelData == null) {
        _showHint('請選擇車輛 ${_slotLabels[i]} 的具體車款');
        return;
      }
    }

    final inputs = _entries.asMap().entries.map((e) {
      final entry = e.value;
      final name = entry.modelData != null
          ? (entry.modelData!['Display Name'] ?? entry.modelData!['Model Name'] ?? entry.category.name).toString()
          : entry.category.name;
      return VehicleInput(
        slot: e.key,
        name: name,
        data: entry.modelData,
        category: entry.category,
      );
    }).toList();

    setState(() {
      _results = VehicleComparisonService.compareAll(
        vehicles: inputs,
        dailyKm: dailyKm,
        annualDays: annualDays,
      );
    });

    Future.delayed(const Duration(milliseconds: 150), () {
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
      );
    });
  }

  void _showHint(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('購車碳排比較'), centerTitle: true),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildDistanceCard(),
                  const SizedBox(height: 16),
                  ..._entries.asMap().entries.map(
                        (e) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _buildVehicleCard(e.key),
                        ),
                      ),
                  if (_entries.length < _maxSlots)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.add),
                      label: Text('新增車輛（${_entries.length}/$_maxSlots）'),
                      onPressed: _addEntry,
                    ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.compare_arrows),
                    label: const Text('開始比較',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    onPressed: _compare,
                  ),
                  if (_results != null) ...[
                    const SizedBox(height: 24),
                    _buildResultCard(_results!),
                  ],
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  // ── 通勤距離卡 ────────────────────────────────────────────────────────────

  Widget _buildDistanceCard() {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('通勤距離設定',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _dailyKmCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: '每日單程距離',
                      suffixText: 'km',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() => _results = null),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _annualDaysCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '每年通勤天數',
                      suffixText: '天',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() => _results = null),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── 單一車輛卡 ────────────────────────────────────────────────────────────

  Widget _buildVehicleCard(int index) {
    final entry = _entries[index];
    final color = _slotColors[index % _slotColors.length];
    final label = _slotLabels[index % _slotLabels.length];

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: color.withOpacity(0.4), width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: color,
                  child: Text(label,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 8),
                Text('車輛 $label',
                    style: TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold, color: color)),
                const Spacer(),
                if (_entries.length > _minSlots)
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    color: Colors.grey,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: '移除此車輛',
                    onPressed: () => _removeEntry(index),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // 類型
            DropdownButtonFormField<VehicleOption>(
              value: entry.category,
              decoration: const InputDecoration(
                  labelText: '交通工具類型',
                  border: OutlineInputBorder(),
                  isDense: true),
              items: vehicleOptions
                  .map((v) => DropdownMenuItem(value: v, child: Text(v.name)))
                  .toList(),
              onChanged: (v) => _onCatChanged(index, v),
            ),

            if (entry.brands.isNotEmpty) ...[
              const SizedBox(height: 10),
              // 廠牌
              DropdownButtonFormField<String>(
                value: entry.brand,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: '廠牌',
                    border: OutlineInputBorder(),
                    isDense: true),
                hint: const Text('請選擇廠牌'),
                items: entry.brands
                    .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                    .toList(),
                onChanged: (v) => _onBrandChanged(index, v),
              ),

              if (entry.brand != null) ...[
                const SizedBox(height: 10),
                // 車款
                DropdownButtonFormField<Map<String, dynamic>>(
                  value: entry.modelData,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: '車款',
                      border: OutlineInputBorder(),
                      isDense: true),
                  hint: const Text('請選擇車款'),
                  items: entry.models
                      .map((m) => DropdownMenuItem(
                            value: m,
                            child: Text(
                              m['Display Name'] ?? m['Model Name'] ?? '',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (v) {
                    setState(() {
                      _entries[index].modelData = v;
                      _results = null;
                    });
                    FocusScope.of(context).unfocus();
                  },
                ),
              ],
            ] else ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(children: [
                  Icon(Icons.info_outline, size: 16, color: Colors.grey.shade600),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '使用該類型系統預設碳排係數（${(entry.category.carbonFactor * 1000).toStringAsFixed(1)} g CO₂/km）',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                    ),
                  ),
                ]),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ── 結果卡 ────────────────────────────────────────────────────────────────

  Widget _buildResultCard(List<VehicleResult> results) {
    final maxCarbon = results.map((r) => r.annualCarbon).reduce((a, b) => a > b ? a : b);
    final dailyKm = double.tryParse(_dailyKmCtrl.text) ?? 20;
    final annualDays = int.tryParse(_annualDaysCtrl.text) ?? 250;
    final saving = results.last.annualCarbon - results.first.annualCarbon;

    return Card(
      elevation: 3,
      color: Colors.green.shade50,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(children: [
              Icon(Icons.eco, color: Colors.green),
              SizedBox(width: 8),
              Text('比較結果',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.green)),
            ]),
            const Divider(height: 20),
            Text(
              '每日 ${dailyKm.toStringAsFixed(0)} km × $annualDays 天 = 全年 ${(dailyKm * annualDays).toStringAsFixed(0)} km',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ...results.asMap().entries.map((e) => _buildRankedRow(e.key, e.value, maxCarbon)),
            const Divider(height: 24),
            _buildMultiSummary(results, saving),
          ],
        ),
      ),
    );
  }

  Widget _buildRankedRow(int rank, VehicleResult r, double maxCarbon) {
    final fraction = maxCarbon > 0 ? (r.annualCarbon / maxCarbon).clamp(0.0, 1.0) : 0.0;
    final color = _slotColors[r.slot % _slotColors.length];
    final label = _slotLabels[r.slot % _slotLabels.length];
    final isFirst = rank == 0;
    final rankEmoji = rank == 0 ? '🥇' : rank == 1 ? '🥈' : rank == 2 ? '🥉' : '#${rank + 1}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 36,
            child: Text(rankEmoji,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  CircleAvatar(
                    radius: 10,
                    backgroundColor: color,
                    child: Text(label,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      r.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: isFirst ? FontWeight.bold : FontWeight.normal),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${(r.carbonPerKm * 1000).toStringAsFixed(1)} g/km',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isFirst ? Colors.green.shade700 : Colors.grey.shade700,
                    ),
                  ),
                ]),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Stack(children: [
                    Container(height: 14, color: Colors.grey.shade200),
                    FractionallySizedBox(
                      widthFactor: fraction,
                      child: Container(height: 14, color: color.withOpacity(0.7)),
                    ),
                  ]),
                ),
                const SizedBox(height: 2),
                Text(
                  '年碳排 ${r.annualCarbon.toStringAsFixed(1)} kg CO₂',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMultiSummary(List<VehicleResult> results, double saving) {
    if (saving < 0.01 || results.length < 2) {
      return const Text('各車輛碳排放量相近，差異極小。',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 14));
    }

    final trees = VehicleComparisonService.equivalentTrees(saving);
    final perKmDiff = (results.last.carbonPerKm - results.first.carbonPerKm) * 1000;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.green.shade100,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '選擇「${results.first.name}」取代最高排放車款\n每年可減少 ${saving.toStringAsFixed(1)} kg CO₂',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            _buildMetricChip(Icons.park, '相當於種 $trees 棵樹', Colors.green),
            _buildMetricChip(
                Icons.route, '每公里差 ${perKmDiff.toStringAsFixed(1)} g', Colors.teal),
          ],
        ),
      ],
    );
  }

  Widget _buildMetricChip(IconData icon, String text, Color color) {
    return Chip(
      avatar: Icon(icon, size: 16, color: color),
      label: Text(text, style: TextStyle(fontSize: 12, color: color)),
      backgroundColor: color.withOpacity(0.08),
      side: BorderSide(color: color.withOpacity(0.3)),
    );
  }
}
