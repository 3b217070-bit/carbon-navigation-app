import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/vehicle.dart';
import '../models/route_preference.dart';
import '../services/carbon_calculator.dart';
import '../services/favorite_vehicle_service.dart';
import '../services/places_service.dart';
import '../services/directions_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/fuel_price_service.dart';
import '../widgets/route_comparison_sheet.dart';
import '../constants/emission_factors.dart';
import '../config/app_config.dart';
import '../providers/map_state_provider.dart';

class MapPage extends ConsumerStatefulWidget {
  final VehicleOption selectedVehicle;
  final RoutePreference selectedPreference;
  final Map<String, dynamic>? customVehicleData;
  final bool loadFavoriteOnStart;

  const MapPage({
    super.key,
    required this.selectedVehicle,
    required this.selectedPreference,
    this.customVehicleData,
    this.loadFavoriteOnStart = false,
  });

  @override
  ConsumerState<MapPage> createState() => _MapPageState();
}

class _MapPageState extends ConsumerState<MapPage> {
  GoogleMapController? _mapController;

  final LatLng _initialPosition = const LatLng(25.0330, 121.5654);
  final Set<Marker> _markers = {};
  final Set<Polyline> _polylines = {};

  LatLng? _selectedDestination;
  LatLng? _currentLocation;
  double? _drivingDistance;

  String? _routeDuration;
  String? _routeDistanceText;
  String? _routeSelectionNote;

  late VehicleOption _currentVehicle;
  late RoutePreference _currentPreference;

  Map<String, dynamic>? _activeCustomVehicleData;

  final TextEditingController _originController = TextEditingController();
  final TextEditingController _destinationController = TextEditingController();
  List<dynamic> _placeSuggestions = [];
  bool _isSearchingOrigin = false;
  Timer? _debounceTimer;
  bool _isSearchLoading = false;
  String? _searchError;

  bool _avoidFreeways = false;
  bool _avoidExpressways = false;
  bool _avoidFerries = false;

  List<Map<String, dynamic>> _transitSteps = [];

  static const String googleAPIKey = AppConfig.googleMapsKey;

  final _placesService = const PlacesService(AppConfig.googleMapsKey);
  final _directionsService = const DirectionsService(AppConfig.googleMapsKey);

  bool _mapInitialized = false;
  bool _showCurrentLocationHint = false;

  @override
  void initState() {
    super.initState();
    _currentVehicle = widget.selectedVehicle;
    _currentPreference = widget.selectedPreference;
    _activeCustomVehicleData = widget.customVehicleData;

    if (_currentVehicle.name.contains('機車')) {
      _avoidFreeways = true;
      _avoidExpressways = true;
    }
  }

  // Provider access must happen in didChangeDependencies, not initState,
  // because InheritedWidget lookup (_inheritedElements) is only guaranteed
  // to be available after the element is fully inserted into the tree.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_mapInitialized) return;
    _mapInitialized = true;

    final saved = ref.read(mapStateProvider);
    _currentLocation = saved.currentLocation;
    _selectedDestination = saved.selectedDestination;
    _originController.text = saved.originText;
    _destinationController.text = saved.destText;

    if (_currentLocation == null) {
      _getCurrentLocation();
    } else {
      _updateMarker(const MarkerId("current"), _currentLocation!, "出發地", BitmapDescriptor.hueAzure);
      if (_selectedDestination != null) {
        _updateMarker(const MarkerId("destination"), _selectedDestination!, "目的地", BitmapDescriptor.hueRed);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _getDirections(_currentLocation!, _selectedDestination!);
        });
      }
    }

    if (widget.loadFavoriteOnStart) {
      _loadFavoriteVehicle();
    }
  }

  Future<void> _loadFavoriteVehicle() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final fav = await FavoriteVehicleService.load(uid);
    if (!mounted || fav == null) return;
    setState(() {
      _currentVehicle = fav.vehicleOption;
      _currentPreference = fav.preference;
      _activeCustomVehicleData = fav.customVehicleData;
      if (_currentVehicle.name.contains('機車')) {
        _avoidFreeways = true;
        _avoidExpressways = true;
      } else {
        _avoidFreeways = false;
        _avoidExpressways = false;
      }
    });
  }

  double _getDynamicCarbonFactor() {
    if (_activeCustomVehicleData != null) {
      // 電動車：使用 km/kWh × 台灣電網係數
      // 來源：台灣電力公司 113 年度電力排碳係數（2024）= 0.474 kg CO₂e/kWh
      String evEffStr = (_activeCustomVehicleData!['Average fuel consumption (km/kWh)'] ?? '').toString();
      double? evEff = double.tryParse(evEffStr);
      if (evEff != null && evEff > 0) return EmissionFactors.gridKgPerKwh / evEff;

      String effStr = (_activeCustomVehicleData!['Average fuel consumption (km/L)'] ??
          _activeCustomVehicleData!['Average fuel consumption'] ??
          _activeCustomVehicleData!['能效測試值'] ?? '').toString();
      double? efficiency = double.tryParse(effStr);
      if (efficiency != null && efficiency > 0) return EmissionFactors.gasolineKgPerLiter / efficiency;
    }
    return _currentVehicle.carbonFactor;
  }

  Map<String, dynamic> _calculateTripFuelCost(double distanceKm) {
    if (_currentVehicle.fuelType == FuelType.none) {
      return {'cost': 0.0, 'type': 'none', 'label': ''};
    }

    // 有指定車款資料時，優先使用實際效率
    if (_activeCustomVehicleData != null) {
      final evEffStr = (_activeCustomVehicleData!['Average fuel consumption (km/kWh)'] ?? '').toString();
      final evEff = double.tryParse(evEffStr);
      if (evEff != null && evEff > 0) {
        final cost = distanceKm / evEff * FuelPriceService.electricPrice;
        return {'cost': cost, 'type': 'electric', 'label': '約 NT\$${cost.toStringAsFixed(1)} 電費'};
      }

      final effStr = (_activeCustomVehicleData!['Average fuel consumption (km/L)'] ??
          _activeCustomVehicleData!['Average fuel consumption'] ??
          _activeCustomVehicleData!['能效測試值'] ?? '').toString();
      final efficiency = double.tryParse(effStr);
      if (efficiency != null && efficiency > 0) {
        final cost = distanceKm / efficiency * FuelPriceService.oilPrice;
        return {'cost': cost, 'type': 'oil', 'label': '約 NT\$${cost.toStringAsFixed(1)} 油費'};
      }
    }

    // 無指定車款時，從 carbonFactor 反推效率（與 EmissionFactors 定義自動一致）
    switch (_currentVehicle.fuelType) {
      case FuelType.gasoline:
        final kmPerL = EmissionFactors.gasolineKgPerLiter / _currentVehicle.carbonFactor;
        final cost = distanceKm / kmPerL * FuelPriceService.oilPrice;
        return {'cost': cost, 'type': 'oil', 'label': '約 NT\$${cost.toStringAsFixed(1)} 油費'};
      case FuelType.electric:
        final kmPerKwh = EmissionFactors.gridKgPerKwh / _currentVehicle.carbonFactor;
        final cost = distanceKm / kmPerKwh * FuelPriceService.electricPrice;
        return {'cost': cost, 'type': 'electric', 'label': '約 NT\$${cost.toStringAsFixed(1)} 電費'};
      case FuelType.none:
        return {'cost': 0.0, 'type': 'none', 'label': ''};
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _originController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  Future<void> _setCurrentLocationAsDestination() async {
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return;
    }
    if (mounted) setState(() => _destinationController.text = '正在定位...');
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
    if (!mounted) return;
    final loc = LatLng(position.latitude, position.longitude);
    setState(() {
      _selectedDestination = loc;
      _updateMarker(const MarkerId("destination"), loc, "目的地", BitmapDescriptor.hueRed);
    });
    if (_currentLocation != null) _getDirections(_currentLocation!, loc);
    final locationName = await _placesService.getLocationName(loc);
    if (!mounted) return;
    setState(() => _destinationController.text = locationName);
    ref.read(mapStateProvider.notifier).setDestination(loc, locationName);
  }

  Future<void> _getCurrentLocation() async {
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return;
    }

    if (mounted) setState(() => _originController.text = '正在定位...');

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );

    if (!mounted) return;
    final loc = LatLng(position.latitude, position.longitude);
    setState(() {
      _currentLocation = loc;
      _updateMarker(const MarkerId("current"), loc, "出發地", BitmapDescriptor.hueAzure);
    });

    if (_mapController != null) {
      _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(CameraPosition(target: loc, zoom: 15)),
      );
    }

    final locationName = await _placesService.getLocationName(loc);
    if (!mounted) return;
    setState(() => _originController.text = locationName);
    ref.read(mapStateProvider.notifier).setOrigin(loc, locationName);
  }

  void _updateMarker(MarkerId id, LatLng position, String title, double hue) {
    _markers.removeWhere((marker) => marker.markerId == id);
    _markers.add(
      Marker(
        markerId: id,
        position: position,
        icon: BitmapDescriptor.defaultMarkerWithHue(hue),
        infoWindow: InfoWindow(title: title),
      ),
    );
  }

  void _onFieldTapped(bool isOrigin) {
    _isSearchingOrigin = isOrigin;
    final text = isOrigin ? _originController.text : _destinationController.text;
    if (text.trim().length < 2) {
      setState(() {
        _showCurrentLocationHint = true;
        _placeSuggestions = [];
        _searchError = null;
      });
    }
  }

  void _onSearchChanged(String val, bool isOrigin) {
    _isSearchingOrigin = isOrigin;
    _debounceTimer?.cancel();
    if (val.length < 2) {
      setState(() {
        _placeSuggestions = [];
        _searchError = null;
        _isSearchLoading = false;
        _showCurrentLocationHint = true;
      });
      return;
    }
    setState(() {
      _isSearchLoading = true;
      _searchError = null;
      _showCurrentLocationHint = false;
    });
    _debounceTimer = Timer(
      const Duration(milliseconds: 450),
      () => _getPlaceSuggestions(val),
    );
  }

  Future<void> _getPlaceSuggestions(String input) async {
    if (!mounted) return;
    try {
      final predictions = await _placesService.getSuggestions(input);
      if (!mounted) return;
      setState(() {
        _placeSuggestions = predictions;
        _isSearchLoading = false;
        _searchError = predictions.isEmpty ? '找不到相符地點' : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _placeSuggestions = [];
        _isSearchLoading = false;
        _searchError = '搜尋服務暫時無法使用';
      });
      debugPrint('🔍 $e');
    }
  }

  Future<void> _getPlaceDetails(String placeId, String fallbackName) async {
    try {
      final details = await _placesService.getDetails(placeId);
      if (details == null || !mounted) return;
      final name = details.name.isNotEmpty ? details.name : fallbackName;
      setState(() {
        _placeSuggestions = [];
        _showCurrentLocationHint = false;
        if (_isSearchingOrigin) {
          _currentLocation = details.location;
          _originController.text = name;
          _updateMarker(const MarkerId("current"), details.location, "出發地", BitmapDescriptor.hueAzure);
        } else {
          _selectedDestination = details.location;
          _destinationController.text = name;
          _updateMarker(const MarkerId("destination"), details.location, "目的地", BitmapDescriptor.hueRed);
        }
      });
      if (_isSearchingOrigin) {
        ref.read(mapStateProvider.notifier).setOrigin(details.location, name);
      } else {
        ref.read(mapStateProvider.notifier).setDestination(details.location, name);
      }
      if (_currentLocation != null && _selectedDestination != null) {
        _getDirections(_currentLocation!, _selectedDestination!);
      } else {
        _mapController?.animateCamera(CameraUpdate.newLatLng(details.location));
      }
    } catch (e) {
      debugPrint('取得地點細節錯誤: $e');
    }
  }


  void _setLocationFromMap(LatLng pos, String name, {required bool isOrigin}) {
    setState(() {
      _polylines.clear();
      _drivingDistance = null;
      _routeDuration = null;
      _routeDistanceText = null;
      _placeSuggestions = [];
      _searchError = null;
      _isSearchLoading = false;
      _showCurrentLocationHint = false;
      if (isOrigin) {
        _currentLocation = pos;
        _originController.text = name;
        _updateMarker(const MarkerId("current"), pos, "出發地", BitmapDescriptor.hueAzure);
      } else {
        _selectedDestination = pos;
        _destinationController.text = name;
        _updateMarker(const MarkerId("destination"), pos, "目的地", BitmapDescriptor.hueRed);
      }
    });
    if (isOrigin) {
      ref.read(mapStateProvider.notifier).setOrigin(pos, name);
    } else {
      ref.read(mapStateProvider.notifier).setDestination(pos, name);
    }
    if (_currentLocation != null && _selectedDestination != null) {
      _getDirections(_currentLocation!, _selectedDestination!);
    }
  }

  void _showMapTapOptions(LatLng pos) {
    bool fetched = false;
    String name = '正在取得地址…';

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSheetState) {
          if (!fetched) {
            fetched = true;
            _placesService.getLocationName(pos).then((n) {
              try {
                setSheetState(() => name = n);
              } catch (_) {}
            });
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.place, color: Colors.grey),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        name,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.my_location, color: Colors.blue),
                        label: const Text('設為起點'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _setLocationFromMap(pos, name, isOrigin: true);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.location_on),
                        label: const Text('設為終點'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _setLocationFromMap(pos, name, isOrigin: false);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ── 主路線查詢 ─────────────────────────────────────────────────────────────

  Future<void> _getDirections(LatLng origin, LatLng destination) async {
    final result = await _directionsService.getDirections(
      origin: origin,
      destination: destination,
      vehicle: _currentVehicle,
      preference: _currentPreference,
      avoidFreeways: _avoidFreeways,
      avoidExpressways: _avoidExpressways,
      avoidFerries: _avoidFerries,
    );
    if (result == null || !mounted) return;
    setState(() {
      _drivingDistance = result.distanceKm;
      _routeDuration = result.durationText;
      _routeDistanceText = result.distanceText;
      _routeSelectionNote = result.selectionNote;
      _transitSteps = result.transitSteps;
      _polylines
        ..clear()
        ..add(Polyline(
          polylineId: const PolylineId("route"),
          color: _currentVehicle.name.contains('機車')
              ? Colors.green
              : (result.mode == 'transit' ? Colors.purple : Colors.blue),
          width: 5,
          points: result.polylinePoints,
        ));
    });
    Future.delayed(const Duration(milliseconds: 300), () {
      _mapController?.animateCamera(
          CameraUpdate.newLatLngBounds(result.bounds, 60.0));
    });
  }

  void _recalculateRoute() {
    setState(() {
      _transitSteps = [];
      _routeDuration = null;
      _routeDistanceText = null;
      _routeSelectionNote = null;
    });
    if (_currentLocation != null && _selectedDestination != null) {
      _getDirections(_currentLocation!, _selectedDestination!);
    }
  }

  void _clearDestination() {
    ref.read(mapStateProvider.notifier).clearDestination();
    setState(() {
      _selectedDestination = null;
      _destinationController.clear();
      _markers.removeWhere((m) => m.markerId == const MarkerId("destination"));
      _polylines.clear();
      _drivingDistance = null;
      _routeDuration = null;
      _routeDistanceText = null;
      _routeSelectionNote = null;
      _transitSteps = [];
    });
  }

  double _calculateDistance() {
    if (_currentLocation == null || _selectedDestination == null) return 0;
    return Geolocator.distanceBetween(
      _currentLocation!.latitude, _currentLocation!.longitude,
      _selectedDestination!.latitude, _selectedDestination!.longitude,
    ) / 1000;
  }

  void _showRouteComparison() {
    if (_currentLocation == null || _selectedDestination == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => RouteComparisonSheet(
        origin: _currentLocation!,
        destination: _selectedDestination!,
        apiKey: googleAPIKey,
        currentVehicle: _currentVehicle,
        onVehicleSelected: (vehicle) {
          Navigator.pop(ctx);
          setState(() {
            _currentVehicle = vehicle;
            _activeCustomVehicleData = null;
          });
          _getDirections(_currentLocation!, _selectedDestination!);
        },
      ),
    );
  }

  // 「返回確認機制」的導航啟動器
  Future<void> _launchNavigation() async {
    if (_currentLocation == null || _selectedDestination == null) return;

    // 先決定導航模式與網址
    String travelMode = 'driving';
    if (_currentVehicle.name.contains('公車') ||
        _currentVehicle.name.contains('捷運') ||
        _currentVehicle.name.contains('台鐵') ||
        _currentVehicle.name.contains('高鐵')) {
      travelMode = 'transit';
    } else if (_currentVehicle.name.contains('腳踏車')) {
      travelMode = 'bicycling';
    } else if (_currentVehicle.name.contains('步行')) {
      travelMode = 'walking';
    }

    final String url = 'https://www.google.com/maps/dir/?api=1&origin=${_currentLocation!.latitude},${_currentLocation!.longitude}&destination=${_selectedDestination!.latitude},${_selectedDestination!.longitude}&travelmode=$travelMode';
    final Uri uri = Uri.parse(url);

    // 1. 嘗試開啟外部 Google Maps
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);

      // 2. 🌟 導航開啟後，在我們的 App 彈出「抵達確認」視窗等待使用者回來
      if (!mounted) return;
      showDialog(
        context: context,
        barrierDismissible: false, // 設定為 false，強迫使用者一定要點擊按鈕回應
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.emoji_events, color: Colors.amber, size: 28),
                SizedBox(width: 8),
                Text("導航進行中..."),
              ],
            ),
            content: const Text(
              "當您順利抵達目的地後，請按下「確認抵達」將此次減碳紀錄存入您的個人存摺！\n\n(若是誤觸或取消行程，請按取消)",
              style: TextStyle(fontSize: 15, height: 1.5),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop(); // 關閉視窗，不存資料
                },
                child: const Text("取消 / 未完成", style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () async {
                  Navigator.of(dialogContext).pop(); // 先關閉視窗

                  // 3. 🌟 使用者按下確認後，才正式執行寫入 Firebase 的動作！
                  double distance = _drivingDistance ?? _calculateDistance();
                  double selectedCarbon = calculateCarbon(distance, _getDynamicCarbonFactor());
                  final user = FirebaseAuth.instance.currentUser;

                  if (user != null) {
                    try {
                      String savedModelName = _currentVehicle.name;
                      if (_activeCustomVehicleData != null) {
                        savedModelName = (_activeCustomVehicleData!['Display Name'] ??
                            _activeCustomVehicleData!['Model Name'] ??
                            _currentVehicle.name).toString();
                      }

                      await FirebaseFirestore.instance
                          .collection('users')
                          .doc(user.uid)
                          .collection('navigation_history')
                          .add({
                        'origin': _originController.text,
                        'destination': _destinationController.text,
                        'distance_km': distance,
                        'duration_text': _routeDuration ?? '未知',
                        'vehicle': _currentVehicle.name,
                        'model_name': savedModelName,
                        'carbon_kg': selectedCarbon,
                        'timestamp': FieldValue.serverTimestamp(),
                      });

                      // 顯示成功提示浮水標籤 (SnackBar)
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text("🎉 恭喜抵達！減碳紀錄已成功存入存摺。"),
                            backgroundColor: Colors.green,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    } catch (e) {
                      debugPrint("❌ 儲存紀錄失敗: $e");
                    }
                  }
                },
                child: const Text("確認抵達", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      );
    } else {
      debugPrint("無法開啟導航");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("無法開啟 Google Maps"), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('碳足跡導航'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: '選擇交通工具',
            onPressed: () async {
              final result = await Navigator.pushNamed(
                context,
                '/vehicle',
                arguments: {
                  'vehicle': _currentVehicle,
                  'preference': _currentPreference,
                },
              );
              if (result is Map && mounted) {
                final newVehicle = result['vehicle'] as VehicleOption;
                setState(() {
                  _currentVehicle = newVehicle;
                  _currentPreference = result['preference'] as RoutePreference;
                  _activeCustomVehicleData = result['customVehicleData'] as Map<String, dynamic>?;
                  // 依新車種同步重設避路旗標
                  if (newVehicle.name.contains('機車')) {
                    _avoidFreeways = true;
                    _avoidExpressways = true;
                  } else {
                    _avoidFreeways = false;
                    _avoidExpressways = false;
                  }
                });
                if (_currentLocation != null && _selectedDestination != null) {
                  _getDirections(_currentLocation!, _selectedDestination!);
                }
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                GoogleMap(
                  initialCameraPosition: CameraPosition(target: _initialPosition, zoom: 14),
                  markers: _markers,
                  polylines: _polylines,
                  onTap: (LatLng position) => _showMapTapOptions(position),
                  onMapCreated: (controller) {
                    _mapController = controller;
                    if (_currentLocation != null && _selectedDestination == null) {
                      _mapController!.animateCamera(CameraUpdate.newLatLngZoom(_currentLocation!, 15));
                    }
                  },
                ),
                Positioned(
                  top: 10, left: 15, right: 15,
                  child: Column(
                    children: [
                      Card(
                        elevation: 4,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          child: Column(
                            children: [
                              TextField(
                                controller: _originController,
                                decoration: InputDecoration(
                                  icon: const Icon(Icons.my_location, color: Colors.blue),
                                  hintText: "出發地",
                                  border: InputBorder.none,
                                  suffix: _isSearchLoading && _isSearchingOrigin
                                      ? const SizedBox(
                                          width: 14, height: 14,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : null,
                                ),
                                onTap: () => _onFieldTapped(true),
                                onChanged: (val) => _onSearchChanged(val, true),
                              ),
                              const Divider(height: 1),
                              TextField(
                                controller: _destinationController,
                                decoration: InputDecoration(
                                  icon: const Icon(Icons.location_on, color: Colors.red),
                                  hintText: "目的地",
                                  border: InputBorder.none,
                                  suffix: _isSearchLoading && !_isSearchingOrigin
                                      ? const SizedBox(
                                          width: 14, height: 14,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : null,
                                ),
                                onTap: () => _onFieldTapped(false),
                                onChanged: (val) => _onSearchChanged(val, false),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_showCurrentLocationHint && _placeSuggestions.isEmpty && _searchError == null)
                        Card(
                          elevation: 4,
                          margin: const EdgeInsets.only(top: 8),
                          child: ListTile(
                            leading: const Icon(Icons.my_location, color: Colors.blue),
                            title: const Text('使用目前位置'),
                            onTap: () async {
                              FocusScope.of(context).unfocus();
                              setState(() => _showCurrentLocationHint = false);
                              if (_isSearchingOrigin) {
                                await _getCurrentLocation();
                              } else {
                                await _setCurrentLocationAsDestination();
                              }
                            },
                          ),
                        )
                      else if (_searchError != null)
                        Card(
                          elevation: 4,
                          margin: const EdgeInsets.only(top: 8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            child: Row(
                              children: [
                                Icon(Icons.info_outline,
                                    size: 16, color: Colors.grey[500]),
                                const SizedBox(width: 8),
                                Text(_searchError!,
                                    style: TextStyle(
                                        color: Colors.grey[600], fontSize: 14)),
                              ],
                            ),
                          ),
                        )
                      else if (_placeSuggestions.isNotEmpty)
                        Card(
                          elevation: 4, margin: const EdgeInsets.only(top: 8),
                          child: ListView.builder(
                            shrinkWrap: true, padding: EdgeInsets.zero,
                            itemCount: _placeSuggestions.length,
                            itemBuilder: (context, index) {
                              var place = _placeSuggestions[index];
                              var mainText = place['structured_formatting'] != null
                                  ? place['structured_formatting']['main_text']
                                  : place['description'];
                              var secondaryText = place['structured_formatting'] != null
                                  ? place['structured_formatting']['secondary_text'] ?? ''
                                  : '';

                              return ListTile(
                                leading: const Icon(Icons.place, color: Colors.grey),
                                title: Text(mainText,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                subtitle: secondaryText.toString().isNotEmpty
                                    ? Text(secondaryText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis)
                                    : null,
                                onTap: () {
                                  _getPlaceDetails(place['place_id'], mainText);
                                  FocusScope.of(context).unfocus();
                                },
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _buildBottomInfoCard(),
        ],
      ),
    );
  }

  Widget _buildBottomInfoCard() {
    if (_selectedDestination == null) {
      return Container(
        width: double.infinity, padding: const EdgeInsets.all(16),
        color: Colors.grey.shade200,
        child: const Text("請選擇目的地", style: TextStyle(fontSize: 16)),
      );
    }

    double distance = _drivingDistance ?? _calculateDistance();
    double selectedCarbon = calculateCarbon(distance, _getDynamicCarbonFactor());
    final fuelCost = _calculateTripFuelCost(distance);

    return Container(
      width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Colors.grey.shade300))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_routeDuration != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12.0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              _routeDuration!,
                              style: TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.bold,
                                  color: _currentVehicle.name.contains('機車') ? Colors.green[700] : Colors.blue[700]
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                "($_routeDistanceText)",
                                style: TextStyle(fontSize: 14, color: Colors.grey[700]),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(Icons.eco, color: Colors.green, size: 20),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                "預估碳排：${selectedCarbon.toStringAsFixed(3)} kg CO₂",
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.green),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        if (fuelCost['type'] != 'none') ...[
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Icon(
                                fuelCost['type'] == 'electric' ? Icons.bolt : Icons.local_gas_station,
                                size: 16,
                                color: fuelCost['type'] == 'electric' ? Colors.blue : Colors.orange,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                fuelCost['label'] as String,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: fuelCost['type'] == 'electric' ? Colors.blue[700] : Colors.orange[700],
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (_routeSelectionNote != null && _routeSelectionNote!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(Icons.auto_awesome, size: 13, color: Colors.blue.shade400),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _routeSelectionNote!,
                                  style: TextStyle(fontSize: 11, color: Colors.blue.shade600),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: _clearDestination,
                            icon: const Icon(Icons.close),
                            tooltip: '取消選擇',
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.grey.shade200,
                              foregroundColor: Colors.grey.shade700,
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: _launchNavigation,
                            icon: const Icon(Icons.navigation, color: Colors.white),
                            label: const Text("開始導航", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blueAccent,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      OutlinedButton.icon(
                        onPressed: _showRouteComparison,
                        icon: const Icon(Icons.compare_arrows, size: 15),
                        label: const Text("比較路線", style: TextStyle(fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          side: BorderSide(color: Colors.blue.shade300),
                          foregroundColor: Colors.blue.shade700,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

          Row(
            children: [
              const Text("交通工具：", style: TextStyle(fontSize: 14)),
              Expanded(
                child: Text(
                  _activeCustomVehicleData != null
                      ? (_activeCustomVehicleData!['Display Name'] ?? _activeCustomVehicleData!['Model Name'] ?? _currentVehicle.name).toString()
                      : _currentVehicle.name,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.blueGrey),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Text("偏好：", style: TextStyle(fontSize: 14)),
              DropdownButton<RoutePreference>(
                value: _currentPreference,
                items: RoutePreference.values.map((pref) {
                  return DropdownMenuItem<RoutePreference>(
                    value: pref,
                    child: Text(routePreferenceLabel(pref)),
                  );
                }).toList(),
                onChanged: (newValue) {
                  if (newValue != null) {
                    setState(() => _currentPreference = newValue);
                    _recalculateRoute();
                  }
                },
              ),
            ],
          ),

          Wrap(
            spacing: 8.0,
            runSpacing: -8.0,
            children: [
              FilterChip(
                label: const Text("避開國道(高速)", style: TextStyle(fontSize: 12)),
                selected: _avoidFreeways,
                onSelected: (bool value) {
                  setState(() => _avoidFreeways = value);
                  _recalculateRoute();
                },
              ),
              FilterChip(
                label: const Text("避開快速道路", style: TextStyle(fontSize: 12)),
                selected: _avoidExpressways,
                onSelected: (bool value) {
                  setState(() => _avoidExpressways = value);
                  _recalculateRoute();
                },
              ),
            ],
          ),

          if (_transitSteps.isNotEmpty) ...[
            const Divider(),
            const Text("搭乘指南：", style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            Container(
              constraints: const BoxConstraints(maxHeight: 180),
              margin: const EdgeInsets.only(top: 8, bottom: 8),
              decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _transitSteps.length,
                itemBuilder: (context, index) {
                  var step = _transitSteps[index];
                  if (step['type'] == 'WALKING') {
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.directions_walk, color: Colors.grey),
                      title: Text(step['instruction']),
                      subtitle: Text('${step['distance']} (${step['duration']})'),
                    );
                  } else {
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.directions_bus, color: Colors.purple),
                      title: Text('搭乘 ${step['line']}'),
                      subtitle: Text('${step['departure']} ➔ ${step['arrival']} (${step['num_stops']}站)'),
                    );
                  }
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}