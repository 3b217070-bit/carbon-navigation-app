enum RoutePreference {
  fastest,
  shortest,
  lowestCarbon,
}

String routePreferenceLabel(RoutePreference preference) {
  switch (preference) {
    case RoutePreference.fastest:     return '最快路徑';
    case RoutePreference.shortest:    return '最短距離';
    case RoutePreference.lowestCarbon: return '減碳路徑';
  }
}

String routePreferenceDescription(RoutePreference preference) {
  switch (preference) {
    case RoutePreference.fastest:
      return 'Google 預設路線，以行車時間最短為優先';
    case RoutePreference.shortest:
      return '從備選路線中選出總距離最短的路線';
    case RoutePreference.lowestCarbon:
      return '考量壅塞程度計算碳排，走走停停油耗更高，優先選平順路線';
  }
}