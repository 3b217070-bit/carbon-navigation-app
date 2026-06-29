import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../models/vehicle.dart';
import '../services/route_comparison_service.dart';

class RouteComparisonSheet extends StatefulWidget {
  final LatLng origin;
  final LatLng destination;
  final String apiKey;
  final VehicleOption currentVehicle;
  final void Function(VehicleOption) onVehicleSelected;

  const RouteComparisonSheet({
    super.key,
    required this.origin,
    required this.destination,
    required this.apiKey,
    required this.currentVehicle,
    required this.onVehicleSelected,
  });

  @override
  State<RouteComparisonSheet> createState() => _RouteComparisonSheetState();
}

class _RouteComparisonSheetState extends State<RouteComparisonSheet> {
  List<RouteCompareItem>? _items;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final items = await RouteComparisonService.compare(
        origin: widget.origin,
        destination: widget.destination,
        apiKey: widget.apiKey,
      );
      if (mounted) setState(() { _items = items; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = '查詢失敗，請稍後再試'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.65,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 拖曳把手
          Container(
            margin: const EdgeInsets.only(top: 10),
            width: 40, height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // 標題列
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
            child: Row(
              children: [
                const Icon(Icons.compare_arrows, size: 20, color: Colors.blueGrey),
                const SizedBox(width: 8),
                const Text('路線比較',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.pop(context),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          // 內容
          Flexible(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('正在查詢各路線資料…', style: TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Text(_error!, style: const TextStyle(color: Colors.red)),
      );
    }

    final items = _items!;
    // 最低碳（排除零碳）的 index
    final nonZeroCarbon = items.where((i) => i.isAvailable && i.carbonKg > 0);
    final minCarbon = nonZeroCarbon.isEmpty
        ? 0.0
        : nonZeroCarbon.map((i) => i.carbonKg).reduce((a, b) => a < b ? a : b);
    final maxCarbon = items.where((i) => i.isAvailable)
        .fold(0.0, (m, i) => i.carbonKg > m ? i.carbonKg : m);

    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: items.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (context, index) => _buildItem(items[index], minCarbon, maxCarbon),
    );
  }

  Widget _buildItem(RouteCompareItem item, double minCarbon, double maxCarbon) {
    final isCurrent = item.matchingVehicle.name == widget.currentVehicle.name;
    final isLowestCarbon = item.isAvailable &&
        item.carbonKg > 0 &&
        (item.carbonKg - minCarbon).abs() < 0.001;

    return InkWell(
      onTap: item.isAvailable ? () => widget.onVehicleSelected(item.matchingVehicle) : null,
      child: Container(
        color: isCurrent ? Colors.blue.shade50 : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            // Emoji icon
            Text(item.emoji, style: const TextStyle(fontSize: 26)),
            const SizedBox(width: 12),
            // 中間：名稱 + 碳排條
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        item.name,
                        style: TextStyle(
                          fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                          fontSize: 14,
                          color: item.isAvailable ? Colors.black87 : Colors.grey,
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (isLowestCarbon)
                        _badge('最低碳', Colors.green),
                      if (isCurrent)
                        _badge('目前', Colors.blue),
                    ],
                  ),
                  const SizedBox(height: 5),
                  if (item.isAvailable) ...[
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: maxCarbon > 0 ? item.carbonKg / maxCarbon : 0,
                              minHeight: 5,
                              backgroundColor: Colors.grey.shade200,
                              valueColor: AlwaysStoppedAnimation(
                                _carbonColor(item.carbonKg, maxCarbon),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatCarbon(item.carbonKg),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _carbonColor(item.carbonKg, maxCarbon),
                          ),
                        ),
                      ],
                    ),
                  ] else
                    const Text('無法取得路線', style: TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // 右邊：時間 + 費用
            if (item.isAvailable)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _formatDuration(item.durationMin),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.costLabel,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(label, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.bold)),
    );
  }

  String _formatCarbon(double kg) {
    if (kg == 0) return '0 g';
    if (kg < 1.0) return '${(kg * 1000).toStringAsFixed(0)} g';
    return '${kg.toStringAsFixed(2)} kg';
  }

  String _formatDuration(int minutes) {
    if (minutes < 60) return '$minutes 分';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? '$h 時' : '$h 時 $m 分';
  }

  Color _carbonColor(double carbon, double maxCarbon) {
    if (maxCarbon == 0 || carbon == 0) return Colors.green;
    final ratio = carbon / maxCarbon;
    if (ratio < 0.35) return Colors.green;
    if (ratio < 0.70) return Colors.orange;
    return Colors.red;
  }
}
