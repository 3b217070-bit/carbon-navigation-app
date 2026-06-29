import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/fuel_price_service.dart';
import '../services/cpc_price_fetcher.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late String _selectedOilType;
  late Map<String, TextEditingController> _oilControllers;
  late TextEditingController _electricController;
  late String _chargingScenario;
  bool _isFetching = false;
  DateTime? _lastUpdated;

  @override
  void initState() {
    super.initState();
    _selectedOilType = FuelPriceService.selectedOilType;
    _chargingScenario = FuelPriceService.chargingScenario;
    _lastUpdated = FuelPriceService.lastUpdated;
    final prices = FuelPriceService.getAllOilPrices();
    _oilControllers = {
      for (final type in FuelPriceService.oilTypes)
        type: TextEditingController(text: prices[type]!.toStringAsFixed(1)),
    };
    _electricController = TextEditingController(
      text: FuelPriceService.electricPrice.toStringAsFixed(1),
    );
  }

  @override
  void dispose() {
    for (final c in _oilControllers.values) c.dispose();
    _electricController.dispose();
    super.dispose();
  }

  Future<void> _fetchFromCpc() async {
    setState(() => _isFetching = true);
    final prices = await CpcPriceFetcher.fetchLatest();
    if (!mounted) return;

    if (prices != null && prices.isNotEmpty) {
      // 更新 TextField 顯示
      for (final entry in prices.entries) {
        _oilControllers[entry.key]?.text = entry.value.toStringAsFixed(1);
      }
      // 寫入 SharedPreferences 並更新時間戳
      await FuelPriceService.save(oilPrices: prices, updateTimestamp: true);
      setState(() {
        _lastUpdated = FuelPriceService.lastUpdated;
        _isFetching = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已從中油更新 ${prices.length} 個油種價格'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } else {
      setState(() => _isFetching = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('無法取得中油價格，請檢查網路或手動輸入'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _save() async {
    final oilPrices = <String, double>{};
    for (final type in FuelPriceService.oilTypes) {
      final val = double.tryParse(_oilControllers[type]!.text);
      if (val != null && val > 0) oilPrices[type] = val;
    }
    final elec = double.tryParse(_electricController.text);

    await FuelPriceService.save(
      oilType: _selectedOilType,
      oilPrices: oilPrices,
      electricPrice: elec,
      chargingScenario: _chargingScenario,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('設定已儲存'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _formatDateTime(DateTime dt) {
    return '${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('設定'),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text(
              '儲存',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: '登出',
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildOilSection(),
          const SizedBox(height: 16),
          _buildElectricSection(),
        ],
      ),
    );
  }

  Widget _buildOilSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('燃油設定', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('選擇你使用的油種', style: TextStyle(fontSize: 13, color: Colors.grey)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: FuelPriceService.oilTypes.map((type) {
                return ChoiceChip(
                  label: Text(type == '柴油' ? '柴油' : '$type 無鉛'),
                  selected: _selectedOilType == type,
                  onSelected: (_) {
                  setState(() => _selectedOilType = type);
                  FuelPriceService.save(oilType: type);
                },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 8),
            const Text('各油種單價（元/公升）', style: TextStyle(fontSize: 13, color: Colors.grey)),
            const SizedBox(height: 8),
            ...FuelPriceService.oilTypes.map((type) => _buildPriceRow(
                  label: type == '柴油' ? '柴油' : '$type 無鉛',
                  controller: _oilControllers[type]!,
                  isSelected: _selectedOilType == type,
                )),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 8),
            // 中油更新列
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '從中油網站更新油價',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _lastUpdated != null
                            ? '上次更新：${_formatDateTime(_lastUpdated!)}'
                            : '尚未從中油更新過',
                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 36,
                  child: ElevatedButton.icon(
                    onPressed: _isFetching ? null : _fetchFromCpc,
                    icon: _isFetching
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.cloud_download, size: 16),
                    label: Text(_isFetching ? '更新中' : '立即更新',
                        style: const TextStyle(fontSize: 13)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildElectricSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('電費設定', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            const Text('充電情境', style: TextStyle(fontSize: 13, color: Colors.grey)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildScenarioCard(
                    scenario: 'home',
                    icon: Icons.home,
                    title: '在家充電',
                    subtitle: '約 2–4 元/度',
                    suggestedPrice: FuelPriceService.chargingScenarioDefaults['home']!,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildScenarioCard(
                    scenario: 'public',
                    icon: Icons.ev_station,
                    title: '公共充電站',
                    subtitle: '約 6–8 元/度',
                    suggestedPrice: FuelPriceService.chargingScenarioDefaults['public']!,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildPriceRow(
              label: '充電單價',
              controller: _electricController,
              unit: '元/度',
            ),
            const SizedBox(height: 4),
            const Text(
              '選擇情境會帶入建議中間值，你也可以直接手動調整',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScenarioCard({
    required String scenario,
    required IconData icon,
    required String title,
    required String subtitle,
    required double suggestedPrice,
  }) {
    final isSelected = _chargingScenario == scenario;
    return GestureDetector(
      onTap: () {
        setState(() {
          _chargingScenario = scenario;
          _electricController.text = suggestedPrice.toStringAsFixed(1);
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: isSelected ? Colors.blue[50] : Colors.grey[100],
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? Colors.blue : Colors.grey.shade300,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(icon, color: isSelected ? Colors.blue : Colors.grey, size: 28),
            const SizedBox(height: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected ? Colors.blue[800] : Colors.black87,
              ),
            ),
            const SizedBox(height: 2),
            Text(subtitle, style: const TextStyle(fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 4),
            Text(
              '建議 $suggestedPrice 元',
              style: TextStyle(
                fontSize: 11,
                color: isSelected ? Colors.blue[700] : Colors.grey,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPriceRow({
    required String label,
    required TextEditingController controller,
    String unit = '元/公升',
    bool isSelected = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 16,
            child: isSelected
                ? const Icon(Icons.check_circle, size: 16, color: Colors.green)
                : null,
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(fontWeight: isSelected ? FontWeight.bold : FontWeight.normal),
            ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(
                isDense: true,
                suffixText: unit,
                suffixStyle: const TextStyle(fontSize: 12, color: Colors.grey),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
