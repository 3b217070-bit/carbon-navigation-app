import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/vehicle.dart';

// ── ④ 圖表平均線虛線繪製器 ──────────────────────────────────────────────────────

class _DashedLinePainter extends CustomPainter {
  final Color color;
  const _DashedLinePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    const dashW = 5.0, gapW = 4.0;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, 0),
        Offset((x + dashW).clamp(0.0, size.width), 0),
        paint,
      );
      x += dashW + gapW;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ── 統計資料模型 ───────────────────────────────────────────────────────────────

class _PeriodStats {
  final double totalCarbon;
  final double totalDistance;
  final int tripCount;
  final Map<String, double> carbonByVehicle;

  const _PeriodStats({
    required this.totalCarbon,
    required this.totalDistance,
    required this.tripCount,
    required this.carbonByVehicle,
  });

  static const _PeriodStats empty = _PeriodStats(
    totalCarbon: 0, totalDistance: 0, tripCount: 0, carbonByVehicle: {},
  );

  double get avgCarbonPerTrip => tripCount > 0 ? totalCarbon / tripCount : 0;

  // 相較於平均燃油轎車（0.184 kg CO₂/km）的節省量
  double get savedVsAvgCar =>
      (totalDistance * 0.184 - totalCarbon).clamp(0, double.infinity);
}

// ── 主頁面 ────────────────────────────────────────────────────────────────────

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  int _weekOffset = 0;
  int _monthOffset = 0;

  static String _vehicleEmoji(String category) {
    if (category.contains('機車') || category.contains('電動機車')) return '🛵';
    if (category.contains('公車')) return '🚌';
    if (category.contains('捷運')) return '🚇';
    if (category.contains('台鐵')) return '🚆';
    if (category.contains('高鐵')) return '🚅';
    if (category.contains('腳踏車')) return '🚲';
    return '🚗';
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  // ── 週期計算工具 ──────────────────────────────────────────────────────────

  DateTime _weekStart(int offset) {
    final now = DateTime.now();
    final monday = now.subtract(Duration(days: now.weekday - 1));
    final base = DateTime(monday.year, monday.month, monday.day);
    return base.add(Duration(days: offset * 7));
  }

  DateTime _monthStart(int offset) {
    final now = DateTime.now();
    return DateTime(now.year, now.month + offset, 1);
  }

  DateTime _monthEnd(int offset) {
    final start = _monthStart(offset);
    return DateTime(start.year, start.month + 1, 1)
        .subtract(const Duration(seconds: 1));
  }

  // ── 統計計算 ──────────────────────────────────────────────────────────────

  _PeriodStats _computeStats(
      List<Map<String, dynamic>> all, DateTime start, DateTime end) {
    double totalCarbon = 0, totalDistance = 0;
    int trips = 0;
    final Map<String, double> byVehicle = {};

    for (final doc in all) {
      final ts = doc['timestamp'];
      if (ts == null) continue;
      final date = (ts as Timestamp).toDate();
      if (date.isBefore(start) || date.isAfter(end)) continue;

      final carbon = (doc['carbon_kg'] ?? 0.0).toDouble();
      final dist = (doc['distance_km'] ?? 0.0).toDouble();
      final vehicle = doc['vehicle']?.toString() ?? '未知';

      totalCarbon += carbon;
      totalDistance += dist;
      trips++;
      byVehicle[vehicle] = (byVehicle[vehicle] ?? 0) + carbon;
    }

    return _PeriodStats(
      totalCarbon: totalCarbon,
      totalDistance: totalDistance,
      tripCount: trips,
      carbonByVehicle: byVehicle,
    );
  }

  // 週：返回 {週一~週日 label → 當天碳排}
  Map<String, double> _weeklyChartData(
      List<Map<String, dynamic>> all, DateTime weekStart) {
    const labels = ['一', '二', '三', '四', '五', '六', '日'];
    final result = {for (var l in labels) l: 0.0};
    for (final doc in all) {
      final ts = doc['timestamp'];
      if (ts == null) continue;
      final d = (ts as Timestamp).toDate();
      final diff = d.difference(weekStart).inDays;
      if (diff < 0 || diff > 6) continue;
      result[labels[diff]] =
          (result[labels[diff]] ?? 0) + (doc['carbon_kg'] ?? 0.0).toDouble();
    }
    return result;
  }

  // 月：返回 {第 1~N 週 label → 該週碳排}
  Map<String, double> _monthlyChartData(
      List<Map<String, dynamic>> all, DateTime monthStart) {
    final daysInMonth =
        DateTime(monthStart.year, monthStart.month + 1, 0).day;
    final weekCount = ((daysInMonth - 1) ~/ 7) + 1;
    final result = {for (var i = 1; i <= weekCount; i++) '第$i週': 0.0};
    for (final doc in all) {
      final ts = doc['timestamp'];
      if (ts == null) continue;
      final d = (ts as Timestamp).toDate();
      if (d.year != monthStart.year || d.month != monthStart.month) continue;
      final week = '第${((d.day - 1) ~/ 7) + 1}週';
      result[week] = (result[week] ?? 0) + (doc['carbon_kg'] ?? 0.0).toDouble();
    }
    return result;
  }

  // ── ② 交通工具顏色 ────────────────────────────────────────────────────────

  Color _vehicleBarColor(String vehicleName) {
    if (vehicleName.contains('腳踏') || vehicleName.contains('步行')) {
      return Colors.green.shade500;
    }
    if (vehicleName.contains('捷運') || vehicleName.contains('台鐵') ||
        vehicleName.contains('高鐵') || vehicleName.contains('公車') ||
        vehicleName.contains('客運')) {
      return Colors.blue.shade400;
    }
    if (vehicleName.contains('機車') || vehicleName.contains('Gogoro') ||
        vehicleName.contains('gogoro') || vehicleName.contains('電動機')) {
      return Colors.orange.shade400;
    }
    if (vehicleName.contains('汽車')) return Colors.red.shade400;
    return Colors.green.shade400;
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Scaffold(body: Center(child: Text('請先登入')));
    }

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text('個人減碳存摺',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.green,
        foregroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.list_alt, size: 18), text: '紀錄'),
            Tab(icon: Icon(Icons.bar_chart, size: 18), text: '週報'),
            Tab(icon: Icon(Icons.calendar_month, size: 18), text: '月報'),
          ],
        ),
      ),
      floatingActionButton: _tabController.index == 0
          ? FloatingActionButton.extended(
              backgroundColor: Colors.green,
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text('手動記錄',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
              onPressed: () => _showManualEntrySheet(user.uid),
            )
          : null,
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('navigation_history')
            .orderBy('timestamp', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(color: Colors.green));
          }
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return _buildEmpty();
          }
          final all = snapshot.data!.docs
              .map((d) => {...d.data() as Map<String, dynamic>, 'docId': d.id})
              .toList();
          return TabBarView(
            controller: _tabController,
            children: [
              _buildRecordList(all),
              _buildWeekReport(all),
              _buildMonthReport(all),
            ],
          );
        },
      ),
    );
  }

  // ── Tab 1：紀錄列表 ────────────────────────────────────────────────────────

  Widget _buildRecordList(List<Map<String, dynamic>> all) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
      itemCount: all.length,
      itemBuilder: (context, index) {
        final data = all[index];
        final isManual = data['source'] == 'manual';
        final ts = data['timestamp'] as Timestamp?;
        final date = ts?.toDate() ?? DateTime.now();
        final formatted =
            '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')} '
            '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

        final titleText = isManual
            ? (data['destination']?.toString() ?? '手動記錄')
            : '${data['origin']} ➔ ${data['destination']}';
        final accentColor = isManual ? Colors.orange : Colors.green;

        return Dismissible(
          key: Key(data['docId'] as String),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            margin: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: Colors.red,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.delete_outline, color: Colors.white, size: 28),
                SizedBox(height: 4),
                Text('刪除', style: TextStyle(color: Colors.white, fontSize: 12)),
              ],
            ),
          ),
          confirmDismiss: (_) async {
            return await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('刪除紀錄'),
                content: Text('確定要刪除「$titleText」這筆紀錄嗎？\n此動作無法復原。'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('取消'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: TextButton.styleFrom(foregroundColor: Colors.red),
                    child: const Text('刪除'),
                  ),
                ],
              ),
            );
          },
          onDismissed: (_) async {
            final uid = FirebaseAuth.instance.currentUser?.uid;
            if (uid == null) return;
            await FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .collection('navigation_history')
                .doc(data['docId'] as String)
                .delete();
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('已刪除「$titleText」'),
                  backgroundColor: Colors.red[700],
                  behavior: SnackBarBehavior.floating,
                  duration: const Duration(seconds: 3),
                ),
              );
            }
          },
          child: Card(
            elevation: 2,
            margin: const EdgeInsets.symmetric(vertical: 6),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              leading: CircleAvatar(
                backgroundColor: accentColor.withOpacity(0.15),
                child: Icon(
                  isManual ? Icons.edit_note : Icons.eco,
                  color: accentColor,
                ),
              ),
              title: Row(
                children: [
                  if (isManual)
                    Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade100,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text('手動',
                          style: TextStyle(
                              fontSize: 10,
                              color: Colors.orange,
                              fontWeight: FontWeight.bold)),
                    ),
                  Expanded(
                    child: Text(
                      titleText,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 15),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_vehicleEmoji(data['vehicle'] as String? ?? '')} ${data['model_name'] ?? data['vehicle']}'),
                    Text(
                        '📏 ${(data['distance_km'] ?? 0.0).toStringAsFixed(2)} km　🕒 $formatted'),
                  ],
                ),
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${(data['carbon_kg'] ?? 0.0).toStringAsFixed(2)} kg',
                    style: TextStyle(
                        color: accentColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 16),
                  ),
                  const Text('CO₂',
                      style: TextStyle(color: Colors.grey, fontSize: 12)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ── Tab 2：週報 ────────────────────────────────────────────────────────────

  Widget _buildWeekReport(List<Map<String, dynamic>> all) {
    final wStart = _weekStart(_weekOffset);
    final wEnd = wStart.add(const Duration(days: 6, hours: 23, minutes: 59));
    final prevStart = _weekStart(_weekOffset - 1);
    final prevEnd =
        prevStart.add(const Duration(days: 6, hours: 23, minutes: 59));

    final stats = _computeStats(all, wStart, wEnd);
    final prevStats = _computeStats(all, prevStart, prevEnd);
    final chartData = _weeklyChartData(all, wStart);
    final title = '${wStart.month}/${wStart.day} - ${wEnd.month}/${wEnd.day}';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildLifetimeBanner(all),
          const SizedBox(height: 14),
          _buildPeriodNav(
            title: title,
            onPrev: () => setState(() => _weekOffset--),
            onNext:
                _weekOffset < 0 ? () => setState(() => _weekOffset++) : null,
          ),
          const SizedBox(height: 14),
          _buildSummaryRow(stats),
          const SizedBox(height: 12),
          _buildComparison(stats.totalCarbon, prevStats.totalCarbon, '上週'),
          const SizedBox(height: 16),
          _buildChartCard(
              title: '每日碳排（kg CO₂）', chartData: chartData, barWidth: 32),
          const SizedBox(height: 12),
          _buildVehicleBreakdown(stats),
          const SizedBox(height: 12),
          _buildSavedCard(stats),
        ],
      ),
    );
  }

  // ── Tab 3：月報 ────────────────────────────────────────────────────────────

  Widget _buildMonthReport(List<Map<String, dynamic>> all) {
    final mStart = _monthStart(_monthOffset);
    final mEnd = _monthEnd(_monthOffset);
    final prevStart = _monthStart(_monthOffset - 1);
    final prevEnd = _monthEnd(_monthOffset - 1);

    final stats = _computeStats(all, mStart, mEnd);
    final prevStats = _computeStats(all, prevStart, prevEnd);
    final chartData = _monthlyChartData(all, mStart);
    final title = '${mStart.year}年${mStart.month}月';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildLifetimeBanner(all),
          const SizedBox(height: 14),
          _buildPeriodNav(
            title: title,
            onPrev: () => setState(() => _monthOffset--),
            onNext:
                _monthOffset < 0 ? () => setState(() => _monthOffset++) : null,
          ),
          const SizedBox(height: 14),
          _buildSummaryRow(stats),
          const SizedBox(height: 12),
          _buildComparison(stats.totalCarbon, prevStats.totalCarbon, '上月'),
          const SizedBox(height: 16),
          _buildChartCard(
              title: '每週碳排（kg CO₂）', chartData: chartData, barWidth: 48),
          const SizedBox(height: 12),
          _buildVehicleBreakdown(stats),
          const SizedBox(height: 12),
          _buildSavedCard(stats),
        ],
      ),
    );
  }

  // ── ⑤ 終身累計 banner ─────────────────────────────────────────────────────

  Widget _buildLifetimeBanner(List<Map<String, dynamic>> all) {
    double totalCarbon = 0, totalDist = 0;
    for (final doc in all) {
      totalCarbon += (doc['carbon_kg'] ?? 0.0).toDouble();
      totalDist += (doc['distance_km'] ?? 0.0).toDouble();
    }
    final saved =
        (totalDist * 0.184 - totalCarbon).clamp(0.0, double.infinity);
    if (totalDist == 0) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.green.shade700, Colors.green.shade400],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '🌍 累計減碳成就（全部紀錄）',
            style: TextStyle(
                color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                  child: _lifetimeStat(
                      totalCarbon.toStringAsFixed(1), 'kg 總碳排')),
              _verticalDivider(),
              Expanded(
                  child: _lifetimeStat(
                      totalDist.toStringAsFixed(1), 'km 總里程')),
              _verticalDivider(),
              Expanded(
                child: _lifetimeStat(
                  saved > 0 ? '+${saved.toStringAsFixed(1)}' : '0',
                  'kg 已節省',
                  highlight: saved > 0,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _verticalDivider() => Container(
        width: 1, height: 40, color: Colors.white30,
      );

  Widget _lifetimeStat(String value, String label, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: highlight ? Colors.yellow.shade200 : Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
              textAlign: TextAlign.center),
        ],
      ),
    );
  }

  // ── 共用 UI 元件 ───────────────────────────────────────────────────────────

  Widget _buildPeriodNav({
    required String title,
    required VoidCallback onPrev,
    VoidCallback? onNext,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: onPrev,
          color: Colors.green,
        ),
        Text(title,
            style:
                const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          onPressed: onNext,
          color: onNext != null ? Colors.green : Colors.grey.shade300,
        ),
      ],
    );
  }

  Widget _buildSummaryRow(_PeriodStats s) {
    return Row(
      children: [
        Expanded(
          child: _summaryCard('總碳排', s.totalCarbon.toStringAsFixed(2),
              'kg CO₂', Colors.green, Icons.eco),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _summaryCard('總里程', s.totalDistance.toStringAsFixed(1),
              'km', Colors.blue, Icons.route),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _summaryCard(
              '出行次數', '${s.tripCount}', '次', Colors.orange, Icons.directions_car),
        ),
      ],
    );
  }

  Widget _summaryCard(
      String label, String value, String unit, Color color, IconData icon) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Column(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 6),
            Text(value,
                style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.bold, color: color)),
            Text(unit, style: TextStyle(fontSize: 11, color: Colors.grey[600])),
            const SizedBox(height: 2),
            Text(label,
                style: const TextStyle(fontSize: 12, color: Colors.black87)),
          ],
        ),
      ),
    );
  }

  Widget _buildComparison(double current, double prev, String prevLabel) {
    if (prev == 0 && current == 0) return const SizedBox.shrink();

    String label;
    Color color;
    IconData icon;

    if (prev == 0) {
      label = '無$prevLabel資料可比較';
      color = Colors.grey;
      icon = Icons.remove;
    } else {
      final diff = current - prev;
      final pct = (diff / prev * 100).abs();
      if (diff < -0.01) {
        label =
            '比$prevLabel 少排放 ${diff.abs().toStringAsFixed(2)} kg（↓${pct.toStringAsFixed(1)}%）';
        color = Colors.green;
        icon = Icons.trending_down;
      } else if (diff > 0.01) {
        label =
            '比$prevLabel 多排放 ${diff.toStringAsFixed(2)} kg（↑${pct.toStringAsFixed(1)}%）';
        color = Colors.red;
        icon = Icons.trending_up;
      } else {
        label = '與$prevLabel 碳排相近';
        color = Colors.grey;
        icon = Icons.trending_flat;
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Flexible(
              child: Text(label,
                  style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w600,
                      fontSize: 13))),
        ],
      ),
    );
  }

  // ④ 圖表加平均線
  Widget _buildChartCard({
    required String title,
    required Map<String, double> chartData,
    required double barWidth,
  }) {
    final maxVal = chartData.values.fold(0.0, (a, b) => a > b ? a : b);
    final nonZeroVals = chartData.values.where((v) => v > 0).toList();
    final avgVal = nonZeroVals.isEmpty
        ? 0.0
        : nonZeroVals.fold(0.0, (a, b) => a + b) / nonZeroVals.length;
    final avgFrac =
        maxVal > 0 ? (avgVal / maxVal).clamp(0.0, 1.0) : 0.0;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.bold)),
                const Spacer(),
                if (avgVal > 0) ...[
                  Container(
                    width: 16,
                    height: 2,
                    color: Colors.orange.shade400,
                  ),
                  const SizedBox(width: 4),
                  Text('平均 ${avgVal.toStringAsFixed(2)} kg',
                      style: TextStyle(
                          fontSize: 11, color: Colors.orange.shade700)),
                ],
              ],
            ),
            const SizedBox(height: 16),
            maxVal == 0
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text('本期無資料',
                          style: TextStyle(color: Colors.grey[400])),
                    ),
                  )
                : SizedBox(
                    height: 140,
                    child: Stack(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: chartData.entries.map((e) {
                            final frac = maxVal > 0
                                ? (e.value / maxVal).clamp(0.0, 1.0)
                                : 0.0;
                            final barH = (frac * 100).clamp(2.0, 100.0);
                            final isToday = _isTodayBar(e.key, chartData);
                            return Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (e.value > 0)
                                  Text(
                                    e.value.toStringAsFixed(2),
                                    style: const TextStyle(
                                        fontSize: 8, color: Colors.black54),
                                  ),
                                const SizedBox(height: 2),
                                Container(
                                  width: barWidth,
                                  height: barH,
                                  decoration: BoxDecoration(
                                    color: isToday
                                        ? Colors.green
                                        : Colors.green
                                            .withOpacity(0.45 + frac * 0.45),
                                    borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(4)),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(e.key,
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: isToday
                                            ? Colors.green
                                            : Colors.grey[600],
                                        fontWeight: isToday
                                            ? FontWeight.bold
                                            : FontWeight.normal)),
                              ],
                            );
                          }).toList(),
                        ),
                        // 平均線：bottom offset = bar label(~14px) + frac * max bar(100px)
                        if (avgVal > 0)
                          Positioned(
                            bottom: 14.0 + avgFrac * 100.0,
                            left: 0,
                            right: 0,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                SizedBox(
                                  height: 2,
                                  child: CustomPaint(
                                    painter: _DashedLinePainter(
                                        Colors.orange.shade600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  // 週報時標記今天是哪個 bar
  bool _isTodayBar(String label, Map<String, double> chartData) {
    if (_weekOffset != 0) return false;
    final weekday = DateTime.now().weekday;
    const labels = ['一', '二', '三', '四', '五', '六', '日'];
    if (weekday - 1 < labels.length) {
      return label == labels[weekday - 1];
    }
    return false;
  }

  // ③ 交通工具佔比條 — 依工具類型著色
  Widget _buildVehicleBreakdown(_PeriodStats stats) {
    if (stats.carbonByVehicle.isEmpty) return const SizedBox.shrink();

    final sorted = stats.carbonByVehicle.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = stats.totalCarbon;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('交通工具碳排佔比',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            ...sorted.take(5).map((e) {
              final pct = total > 0 ? e.value / total : 0.0;
              final barColor = _vehicleBarColor(e.key);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(e.key,
                              style: const TextStyle(fontSize: 13),
                              overflow: TextOverflow.ellipsis),
                        ),
                        Text(
                          '${e.value.toStringAsFixed(2)} kg  (${(pct * 100).toStringAsFixed(1)}%)',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: pct.toDouble(),
                        minHeight: 8,
                        backgroundColor: Colors.grey.shade200,
                        valueColor: AlwaysStoppedAnimation<Color>(barColor),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  // ① 節省換算卡 — 多種等值換算
  Widget _buildSavedCard(_PeriodStats stats) {
    if (stats.tripCount == 0) return const SizedBox.shrink();
    final saved = stats.savedVsAvgCar;

    return Card(
      elevation: 2,
      color: saved > 0 ? Colors.green.shade50 : Colors.orange.shade50,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  saved > 0 ? Icons.emoji_nature : Icons.warning_amber_rounded,
                  color: saved > 0 ? Colors.green : Colors.orange,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    saved > 0
                        ? '與平均汽油車相比，本期少排了'
                        : '本期碳排高於平均汽油車，可考慮改用大眾運輸或電動車',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: saved > 0
                          ? Colors.black87
                          : Colors.orange.shade800,
                    ),
                  ),
                ),
              ],
            ),
            if (saved > 0) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 30),
                child: Text(
                  '${saved.toStringAsFixed(2)} kg CO₂',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.green.shade700,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _buildEquivalentsWrap(saved),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEquivalentsWrap(double savedKg) {
    // 🌳 樹木年均吸碳 18 kg：林業署，一生吸收 900 kg ÷ 平均樹齡 50 年
    // ✈️ 短程經濟艙 0.255 kg CO₂/km（ICAO 碳排計算器）
    // 🔋 智慧型手機充電 0.006 kg CO₂/次（0.013 kWh × 台電 0.474 kg/kWh）
    // 🧋 珍珠奶茶生命週期碳足跡約 0.5 kg CO₂e/杯（台灣食品碳足跡研究）
    final trees = (savedKg / 18.0).floor();
    final flightKm = savedKg / 0.255;
    final phoneCharges = (savedKg / 0.006).round();
    final bubbleTeas = savedKg / 0.5;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _eqChip('🌳',
            trees > 0 ? '$trees 棵樹年吸碳' : '< 1 棵樹年吸碳'),
        _eqChip('✈️',
            '${flightKm.toStringAsFixed(0)} km 飛行'),
        _eqChip('🔋',
            '$phoneCharges 次手機充電'),
        _eqChip('🧋',
            '${bubbleTeas.toStringAsFixed(1)} 杯珍奶'),
      ],
    );
  }

  Widget _eqChip(String emoji, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.green.shade100,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.green.shade200),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(emoji, style: const TextStyle(fontSize: 14)),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  fontSize: 11,
                  color: Colors.green.shade800,
                  fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  // ── 手動記錄底部表單 ───────────────────────────────────────────────────────

  void _showManualEntrySheet(String uid) {
    VehicleOption selectedVehicle = vehicleOptions.first;
    final distCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final dist = double.tryParse(distCtrl.text) ?? 0.0;
          final previewCarbon = dist * selectedVehicle.carbonFactor;

          return Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('手動記錄行程',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 20),
                DropdownButtonFormField<VehicleOption>(
                  value: selectedVehicle,
                  decoration: const InputDecoration(
                    labelText: '交通工具',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: vehicleOptions
                      .map((v) =>
                          DropdownMenuItem(value: v, child: Text(v.name)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setSheet(() => selectedVehicle = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: distCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: '行駛距離',
                    suffixText: 'km',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setSheet(() {}),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: selectedDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) {
                      setSheet(() => selectedDate = picked);
                    }
                  },
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 14),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade400),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.calendar_today,
                            size: 16, color: Colors.grey.shade600),
                        const SizedBox(width: 8),
                        Text(
                          '${selectedDate.year}/${selectedDate.month.toString().padLeft(2, '0')}/${selectedDate.day.toString().padLeft(2, '0')}',
                          style: const TextStyle(fontSize: 16),
                        ),
                        const Spacer(),
                        Text('點擊修改',
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey.shade500)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: '備註（選填）',
                    hintText: '例如：通勤、去買菜',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 16),
                if (dist > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.green.shade200),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.eco, color: Colors.green, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          '預估碳排：${previewCarbon.toStringAsFixed(3)} kg CO₂',
                          style: const TextStyle(
                              color: Colors.green,
                              fontWeight: FontWeight.w600,
                              fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Colors.grey.shade300,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.check),
                  label: const Text('儲存紀錄',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                  onPressed: dist > 0
                      ? () => _saveManualRecord(
                            uid: uid,
                            vehicle: selectedVehicle,
                            distanceKm: dist,
                            carbonKg: previewCarbon,
                            date: selectedDate,
                            note: noteCtrl.text.trim(),
                            onDone: () => Navigator.pop(ctx),
                          )
                      : null,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _saveManualRecord({
    required String uid,
    required VehicleOption vehicle,
    required double distanceKm,
    required double carbonKg,
    required DateTime date,
    required String note,
    required VoidCallback onDone,
  }) async {
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('navigation_history')
          .add({
        'source': 'manual',
        'vehicle': vehicle.name,
        'model_name': vehicle.name,
        'distance_km': distanceKm,
        'carbon_kg': carbonKg,
        'origin': '',
        'destination': note.isEmpty ? '手動記錄' : note,
        'duration_text': '手動記錄',
        'timestamp': Timestamp.fromDate(date),
      });
      onDone();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('行程已成功記錄！'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      debugPrint('手動記錄失敗: $e');
    }
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.history_toggle_off, size: 80, color: Colors.grey[400]),
          const SizedBox(height: 16),
          Text('目前還沒有行程紀錄喔！',
              style: TextStyle(fontSize: 18, color: Colors.grey[600])),
          const SizedBox(height: 8),
          Text('完成導航後確認抵達，或點擊右下角手動記錄',
              style: TextStyle(fontSize: 14, color: Colors.grey[500])),
        ],
      ),
    );
  }
}
