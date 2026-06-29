import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

class MapState {
  final LatLng? currentLocation;
  final LatLng? selectedDestination;
  final String originText;
  final String destText;

  const MapState({
    this.currentLocation,
    this.selectedDestination,
    this.originText = '目前位置',
    this.destText = '',
  });

  MapState copyWith({
    LatLng? currentLocation,
    LatLng? selectedDestination,
    bool clearDestination = false,
    String? originText,
    String? destText,
  }) {
    return MapState(
      currentLocation: currentLocation ?? this.currentLocation,
      selectedDestination:
          clearDestination ? null : (selectedDestination ?? this.selectedDestination),
      originText: originText ?? this.originText,
      destText: destText ?? this.destText,
    );
  }
}

class MapStateNotifier extends Notifier<MapState> {
  @override
  MapState build() => const MapState();

  void setOrigin(LatLng location, String text) {
    state = state.copyWith(currentLocation: location, originText: text);
  }

  void setDestination(LatLng location, String text) {
    state = state.copyWith(selectedDestination: location, destText: text);
  }

  void clearDestination() {
    state = state.copyWith(clearDestination: true, destText: '');
  }
}

final mapStateProvider = NotifierProvider<MapStateNotifier, MapState>(
  MapStateNotifier.new,
);
