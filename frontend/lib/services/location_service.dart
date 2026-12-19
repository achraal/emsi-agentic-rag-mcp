import 'package:geolocator/geolocator.dart';
import '../models/emsi_campus.dart';

class NearestCampusResult {
  final EmsiCampus campus;
  final double distanceKm;

  const NearestCampusResult({
    required this.campus,
    required this.distanceKm,
  });
}

class LocationService {
  LocationService._();
  static final LocationService instance = LocationService._();

  Future<Position?> getCurrentPosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return null;

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return null;
    }
    if (permission == LocationPermission.deniedForever) return null;

    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
      ),
    );
  }

  double distanceKm(double lat1, double lng1, double lat2, double lng2) {
    final meters = Geolocator.distanceBetween(lat1, lng1, lat2, lng2);
    return meters / 1000.0;
  }

  NearestCampusResult findNearestCampus(Position position) {
    EmsiCampus best = EmsiCampus.all.first;
    double bestKm = distanceKm(
      position.latitude,
      position.longitude,
      best.latitude,
      best.longitude,
    );

    for (final campus in EmsiCampus.all.skip(1)) {
      final d = distanceKm(
        position.latitude,
        position.longitude,
        campus.latitude,
        campus.longitude,
      );
      if (d < bestKm) {
        bestKm = d;
        best = campus;
      }
    }

    return NearestCampusResult(campus: best, distanceKm: bestKm);
  }
}
