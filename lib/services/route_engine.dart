// ============================================================
// route_engine.dart
// 碳排地圖 - 路徑選擇演算法核心
// 支援：開車、機車、腳踏車/電動腳踏車、步行、大眾運輸
// 路徑模式：最短路徑、最快路徑、減碳路徑、最省力路徑
// ============================================================

import 'dart:math';
import '../constants/emission_factors.dart';

// 各交通工具碳排係數，係數定義見 lib/constants/emission_factors.dart
const Map<TransportMode, double> kEmissionFactors = {
  TransportMode.car:        EmissionFactors.car,
  TransportMode.motorcycle: EmissionFactors.motoWhite,
  TransportMode.bicycle:    0.0,
  TransportMode.eBicycle:   EmissionFactors.eBicycle,
  TransportMode.walking:    0.0,
  TransportMode.mrt:        EmissionFactors.mrt,
  TransportMode.tra:        EmissionFactors.tra,
  TransportMode.hsr:        EmissionFactors.hsr,
  TransportMode.transit:    EmissionFactors.tra,
};

// 紅綠燈等待時間估算（秒/次）
const double kTrafficLightWaitSec = 45.0;

// ============================================================
// 交通工具類型
// ============================================================
enum TransportMode {
  car,
  motorcycle,
  bicycle,
  eBicycle,
  walking,
  mrt,
  tra,
  hsr,
  transit, // 通用大眾運輸（公車 / 不明）
}

extension TransportModeExt on TransportMode {
  String get displayName {
    switch (this) {
      case TransportMode.car: return '開車';
      case TransportMode.motorcycle: return '機車';
      case TransportMode.bicycle: return '腳踏車';
      case TransportMode.eBicycle: return '電動腳踏車';
      case TransportMode.walking: return '步行';
      case TransportMode.mrt: return '捷運';
      case TransportMode.tra: return '台鐵';
      case TransportMode.hsr: return '高鐵';
      case TransportMode.transit: return '大眾運輸';
    }
  }

  String get googleTravelMode {
    switch (this) {
      case TransportMode.car:
      case TransportMode.motorcycle: return 'DRIVING';
      case TransportMode.bicycle:
      case TransportMode.eBicycle: return 'BICYCLING';
      case TransportMode.walking: return 'WALKING';
      case TransportMode.mrt:
      case TransportMode.tra:
      case TransportMode.hsr:
      case TransportMode.transit: return 'TRANSIT';
    }
  }

  bool get isZeroEmission =>
      this == TransportMode.walking || this == TransportMode.bicycle;
}

// ============================================================
// 路徑模式
// ============================================================
enum RouteMode {
  shortest,
  fastest,
  lowCarbon,
}

extension RouteModeExt on RouteMode {
  String get displayName {
    switch (this) {
      case RouteMode.shortest: return '最短路徑';
      case RouteMode.fastest: return '最快路徑';
      case RouteMode.lowCarbon: return '減碳路徑';
    }
  }

  String get description {
    switch (this) {
      case RouteMode.shortest: return '行駛距離最短';
      case RouteMode.fastest: return '預計到達時間最短';
      case RouteMode.lowCarbon: return '碳排放量最少（含壅塞懲罰）';
    }
  }
}

// ============================================================
// 路段資料（從 Google Maps API 解析）
// ============================================================
class RouteSegment {
  final double distanceKm;
  final double durationSec;
  final double avgSlopePercent;
  final int trafficLightCount;
  final TransportMode mode;
  final String instruction;

  const RouteSegment({
    required this.distanceKm,
    required this.durationSec,
    required this.avgSlopePercent,
    required this.trafficLightCount,
    required this.mode,
    this.instruction = '',
  });

  double get emissionKg => distanceKm * (kEmissionFactors[mode] ?? 0.0);

  double get trafficWaitSec => trafficLightCount * kTrafficLightWaitSec;

  double get totalDurationSec => durationSec + trafficWaitSec;
}

// ============================================================
// 候選路線
// ============================================================
class CandidateRoute {
  final String routeId;
  final List<RouteSegment> segments;
  final TransportMode primaryMode;
  final List<TransportMode> allModes;

  CandidateRoute({
    required this.routeId,
    required this.segments,
    required this.primaryMode,
    List<TransportMode>? allModes,
  }) : allModes = allModes ?? [primaryMode];

  double get totalDistanceKm =>
      segments.fold(0.0, (sum, s) => sum + s.distanceKm);

  double get drivingMinutes =>
      segments.fold(0.0, (sum, s) => sum + s.durationSec) / 60;

  double get trafficWaitMinutes =>
      segments.fold(0.0, (sum, s) => sum + s.trafficWaitSec) / 60;

  double get totalMinutes =>
      segments.fold(0.0, (sum, s) => sum + s.totalDurationSec) / 60;

  double get totalEmissionKg =>
      segments.fold(0.0, (sum, s) => sum + s.emissionKg);

  double get avgSlopePercent {
    if (totalDistanceKm == 0) return 0;
    final weighted = segments.fold(
      0.0,
      (sum, s) => sum + s.avgSlopePercent * s.distanceKm,
    );
    return weighted / totalDistanceKm;
  }

  int get totalTrafficLights =>
      segments.fold(0, (sum, s) => sum + s.trafficLightCount);

}

// ============================================================
// 路徑評分器
// ============================================================
class RouteScorer {
  static double score(CandidateRoute route, RouteMode mode) {
    switch (mode) {
      case RouteMode.shortest:
        return route.totalDistanceKm;

      case RouteMode.fastest:
        return route.totalMinutes;

      case RouteMode.lowCarbon:
        // 零碳排（步行/腳踏車）以時間為次要排序
        if (route.totalEmissionKg == 0) {
          return -1000 + route.totalMinutes * 0.001;
        }
        // 逐路段計算壅塞懲罰：走走停停比定速多耗 15~45% 油
        // 理想速度 80 km/h = 45 秒/km；懲罰上限 1.5 倍、係數 0.3
        double congestionScore = 0.0;
        for (final seg in route.segments) {
          if (seg.distanceKm == 0) continue;
          final secsPerKm = seg.durationSec / seg.distanceKm;
          const idealSecsPerKm = 45.0;
          final penalty =
              ((secsPerKm - idealSecsPerKm) / idealSecsPerKm).clamp(0.0, 1.5) * 0.3;
          congestionScore += seg.distanceKm * (1.0 + penalty);
        }
        return congestionScore;
    }
  }
}

// ============================================================
// 路徑選擇結果
// ============================================================
class RouteResult {
  final RouteMode mode;
  final CandidateRoute route;
  final TransportMode transportMode;
  final double? emissionSavedKg;
  final double? timeSavedMin;

  const RouteResult({
    required this.mode,
    required this.route,
    required this.transportMode,
    this.emissionSavedKg,
    this.timeSavedMin,
  });

  String get summary {
    final dist = route.totalDistanceKm.toStringAsFixed(1);
    final time = route.totalMinutes.toStringAsFixed(0);
    final emission = route.totalEmissionKg.toStringAsFixed(3);
    return '${mode.displayName}｜'
        '${transportMode.displayName} $dist km・'
        '$time 分鐘・'
        '$emission kgCO₂';
  }
}

// ============================================================
// 主路徑引擎
// ============================================================
class RouteEngine {
  static Map<RouteMode, RouteResult> selectBestRoutes({
    required List<CandidateRoute> candidates,
    List<RouteMode> modes = RouteMode.values,
  }) {
    if (candidates.isEmpty) throw ArgumentError('候選路線不能為空');

    final results = <RouteMode, RouteResult>{};

    final maxEmission = candidates.map((r) => r.totalEmissionKg).reduce(max);
    final maxTime = candidates.map((r) => r.totalMinutes).reduce(max);

    for (final mode in modes) {
      final sorted = List<CandidateRoute>.from(candidates)
        ..sort((a, b) =>
            RouteScorer.score(a, mode).compareTo(RouteScorer.score(b, mode)));

      final best = sorted.first;
      results[mode] = RouteResult(
        mode: mode,
        route: best,
        transportMode: best.primaryMode,
        emissionSavedKg: maxEmission - best.totalEmissionKg,
        timeSavedMin: maxTime - best.totalMinutes,
      );
    }

    return results;
  }
}

// ============================================================
// Google Maps API 解析器
// ============================================================
class GoogleMapsParser {
  static CandidateRoute fromDirectionsJson(
    Map<String, dynamic> json,
    TransportMode mode, {
    String routeId = '',
  }) {
    final legs = json['legs'] as List<dynamic>;
    final segments = <RouteSegment>[];

    for (final leg in legs) {
      final steps = leg['steps'] as List<dynamic>;
      for (final step in steps) {
        final distanceM = (step['distance']['value'] as num).toDouble();
        final durationSec = (step['duration']['value'] as num).toDouble();

        segments.add(RouteSegment(
          distanceKm: distanceM / 1000,
          durationSec: durationSec,
          avgSlopePercent: 0.0, // 串接 Elevation API 後填入
          trafficLightCount: _estimateTrafficLights(distanceM / 1000),
          mode: mode,
          instruction: step['html_instructions']?.toString() ?? '',
        ));
      }
    }

    return CandidateRoute(
      routeId: routeId,
      segments: segments,
      primaryMode: mode,
    );
  }

  static int _estimateTrafficLights(double distanceKm) =>
      (distanceKm / 0.5).floor();
}

// ============================================================
// 坡度資料串接（Google Elevation API 預留介面）
// ============================================================
class ElevationService {
  static double calcSlopePercent(List<double> elevations, double distanceM) {
    if (elevations.length < 2 || distanceM <= 0) return 0;
    final rise = elevations.last - elevations.first;
    return (rise / distanceM) * 100;
  }
}
