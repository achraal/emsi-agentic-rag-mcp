import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../models/emsi_campus.dart';
import '../services/location_service.dart';
import '../services/student_profile_service.dart';
import 'home_page.dart';

class CampusMapScreen extends StatefulWidget {
  const CampusMapScreen({super.key});

  @override
  State<CampusMapScreen> createState() => _CampusMapScreenState();
}

class _CampusMapScreenState extends State<CampusMapScreen> {
  GoogleMapController? _mapController;
  Position? _userPosition;
  NearestCampusResult? _nearest;
  EmsiCampus? _selectedCampus;
  BitmapDescriptor? _userStarIcon;

  String _selectedCity = 'Toutes';
  bool _isLocating = false;
  bool _satelliteView = false;
  bool _isSheetOpen = false;
  String? _error;

  static const LatLng _casablancaCenter = LatLng(33.5865, -7.6310);

  List<String> get _cities {
    final set = <String>{'Toutes'};
    for (final c in EmsiCampus.all) {
      set.add(c.city);
    }
    return set.toList();
  }

  List<EmsiCampus> get _filteredCampuses {
    final list = _selectedCity == 'Toutes'
        ? List<EmsiCampus>.from(EmsiCampus.all)
        : EmsiCampus.all.where((c) => c.city == _selectedCity).toList();

    if (_userPosition != null) {
      list.sort((a, b) {
        final da = LocationService.instance.distanceKm(
          _userPosition!.latitude,
          _userPosition!.longitude,
          a.latitude,
          a.longitude,
        );
        final db = LocationService.instance.distanceKm(
          _userPosition!.latitude,
          _userPosition!.longitude,
          b.latitude,
          b.longitude,
        );
        return da.compareTo(db);
      });
    }
    return list;
  }

  @override
  void initState() {
    super.initState();
    _initUserStarMarker();
    _locateAndFindNearest();
  }

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  /// Dessine un pin circulaire bordé de blanc avec une étoile pour la position utilisateur.
  Future<void> _initUserStarMarker() async {
    const double size = 84;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const center = Offset(size / 2, size / 2);

    // Halo externe doux
    final haloPaint = Paint()
      ..color = const Color(0xFF2563EB).withValues(alpha: 0.22);
    canvas.drawCircle(center, size * 0.48, haloPaint);

    // Cercle blanc de bordure
    final borderPaint = Paint()..color = Colors.white;
    canvas.drawCircle(center, size * 0.34, borderPaint);

    // Cercle principal ambre/or
    final fillPaint = Paint()..color = const Color(0xFFF59E0B);
    canvas.drawCircle(center, size * 0.29, fillPaint);

    // Étoile blanche à 5 branches
    final starPath = _buildStarPath(center, 5, size * 0.17, size * 0.08);
    final starPaint = Paint()..color = Colors.white;
    canvas.drawPath(starPath, starPaint);

    final picture = recorder.endRecording();
    final image = await picture.toImage(size.toInt(), size.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null || !mounted) return;

    final bytes = byteData.buffer.asUint8List();
    setState(() {
      _userStarIcon = BitmapDescriptor.bytes(bytes, width: 42, height: 42);
    });
  }

  Path _buildStarPath(
      Offset center, int points, double outerRadius, double innerRadius) {
    final path = Path();
    final step = math.pi / points;
    for (int i = 0; i < points * 2; i++) {
      final radius = i.isEven ? outerRadius : innerRadius;
      final angle = -math.pi / 2 + i * step;
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  Future<void> _locateAndFindNearest() async {
    setState(() {
      _isLocating = true;
      _error = null;
    });

    try {
      final pos = await LocationService.instance.getCurrentPosition();
      if (!mounted) return;

      if (pos == null) {
        setState(() {
          _error = 'Localisation indisponible ou permission refusée.';
          _isLocating = false;
        });
        return;
      }

      final nearest = LocationService.instance.findNearestCampus(pos);
      setState(() {
        _userPosition = pos;
        _nearest = nearest;
        _isLocating = false;
      });

      _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(
          LatLng(nearest.campus.latitude, nearest.campus.longitude),
          14.5,
        ),
      );

      try {
        await StudentProfileService.instance
            .updatePreferredCampus(nearest.campus.name);
      } catch (e) {
        debugPrint('Erreur sauvegarde preferred_campus Supabase : $e');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erreur GPS : $e';
        _isLocating = false;
      });
    }
  }

  Set<Marker> _buildMarkers() {
    final markers = <Marker>{};

    for (final campus in _filteredCampuses) {
      final isNearest = _nearest?.campus.id == campus.id;
      final isSelected = _selectedCampus?.id == campus.id;

      markers.add(
        Marker(
          markerId: MarkerId(campus.id),
          position: LatLng(campus.latitude, campus.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            isSelected
                ? BitmapDescriptor.hueViolet
                : (isNearest
                    ? BitmapDescriptor.hueGreen
                    : BitmapDescriptor.hueAzure),
          ),
          onTap: () => _focusCampus(campus),
        ),
      );
    }

    if (_userPosition != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('user_position'),
          position: LatLng(_userPosition!.latitude, _userPosition!.longitude),
          icon: _userStarIcon ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 10,
          infoWindow: const InfoWindow(title: 'Ma position'),
        ),
      );
    }

    return markers;
  }

  void _focusCampus(EmsiCampus campus) {
    setState(() => _selectedCampus = campus);
    _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(campus.latitude, campus.longitude), 15.5),
    );
  }

  double? _distanceTo(EmsiCampus campus) {
    if (_userPosition == null) return null;
    return LocationService.instance.distanceKm(
      _userPosition!.latitude,
      _userPosition!.longitude,
      campus.latitude,
      campus.longitude,
    );
  }

  Future<void> _openCampusPickerSheet() async {
    setState(() => _isSheetOpen = true);

    try {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: HomePage.kSurfaceCard,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (ctx) {
          return StatefulBuilder(
            builder: (context, setSheetState) {
              final campuses = _filteredCampuses;
              return SafeArea(
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * 0.65,
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
                        child: Row(
                          children: [
                            const Icon(Icons.school, color: HomePage.kPrimary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Campus EMSI (${campuses.length})',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: HomePage.kSecondary,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.pop(ctx),
                              icon: const Icon(Icons.close,
                                  color: HomePage.kOnSurfaceMuted),
                            ),
                          ],
                        ),
                      ),
                      // Filtres par ville
                      SizedBox(
                        height: 40,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          scrollDirection: Axis.horizontal,
                          itemCount: _cities.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 6),
                          itemBuilder: (_, i) {
                            final city = _cities[i];
                            final selected = city == _selectedCity;
                            return ChoiceChip(
                              label: Text(
                                city,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: selected
                                      ? HomePage.kPrimary
                                      : HomePage.kOnSurfaceMuted,
                                ),
                              ),
                              selected: selected,
                              selectedColor: HomePage.kPrimaryContainer,
                              backgroundColor: HomePage.kSurfaceMuted,
                              side: BorderSide(
                                color: selected
                                    ? HomePage.kPrimary.withValues(alpha: 0.4)
                                    : HomePage.kOutline,
                              ),
                              onSelected: (_) {
                                setState(() => _selectedCity = city);
                                setSheetState(() {});
                              },
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Divider(height: 1, color: HomePage.kOutline),
                      // Liste verticale propre et triée par distance
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: campuses.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final campus = campuses[i];
                            final isNearest = _nearest?.campus.id == campus.id;
                            final dist = _distanceTo(campus);
                            return InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                Navigator.pop(ctx);
                                _focusCampus(campus);
                              },
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isNearest
                                      ? HomePage.kPrimaryContainer
                                          .withValues(alpha: 0.55)
                                      : HomePage.kSurfaceMuted,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isNearest
                                        ? HomePage.kPrimary
                                            .withValues(alpha: 0.4)
                                        : HomePage.kOutline,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 18,
                                      backgroundColor: isNearest
                                          ? HomePage.kPrimary
                                          : HomePage.kSurfaceCard,
                                      child: Icon(
                                        isNearest
                                            ? Icons.star
                                            : Icons.location_on,
                                        size: 18,
                                        color: isNearest
                                            ? Colors.white
                                            : HomePage.kPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            campus.name,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: HomePage.kSecondary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${campus.address} • ${campus.phone}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: HomePage.kOnSurfaceMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (dist != null) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        '${dist.toStringAsFixed(1)} km',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: HomePage.kPrimary,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    } finally {
      if (mounted) {
        setState(() => _isSheetOpen = false);
      }
    }
  }

  Widget _buildSelectedCampusCard(EmsiCampus campus) {
    final isNearest = _nearest?.campus.id == campus.id;
    final dist = _distanceTo(campus);

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: HomePage.kSurfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isNearest
              ? HomePage.kPrimary.withValues(alpha: 0.45)
              : HomePage.kOutline,
        ),
        boxShadow: [
          BoxShadow(
            color: HomePage.kSecondary.withValues(alpha: 0.14),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: HomePage.kPrimaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isNearest ? Icons.star : Icons.school,
                  color: HomePage.kPrimary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      campus.name,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: HomePage.kSecondary,
                      ),
                    ),
                    Text(
                      [
                        campus.city,
                        if (dist != null) '${dist.toStringAsFixed(2)} km',
                        if (isNearest) 'Le plus proche',
                      ].join(' • '),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            isNearest ? FontWeight.w600 : FontWeight.w500,
                        color: isNearest
                            ? HomePage.kPrimary
                            : HomePage.kOnSurfaceMuted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _selectedCampus = null),
                icon: const Icon(Icons.close,
                    size: 18, color: HomePage.kOnSurfaceMuted),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: HomePage.kOutline),
          ),
          _infoRow(Icons.location_on_outlined, campus.address),
          const SizedBox(height: 5),
          _infoRow(Icons.phone_outlined, campus.phone),
          const SizedBox(height: 5),
          _infoRow(Icons.email_outlined, campus.email),
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String value) {
    return Row(
      children: [
        Icon(icon, size: 15, color: HomePage.kPrimary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              color: HomePage.kSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Bandeau campus le plus proche
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: HomePage.kSurfaceCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: HomePage.kOutline),
          ),
          child: Row(
            children: [
              const CircleAvatar(
                radius: 18,
                backgroundColor: HomePage.kPrimaryContainer,
                child: Icon(Icons.near_me, color: HomePage.kPrimary, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _isLocating
                    ? const Text(
                        'Recherche du campus le plus proche...',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: HomePage.kOnSurfaceMuted,
                        ),
                      )
                    : _nearest != null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Plus proche : ${_nearest!.campus.name}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: HomePage.kSecondary,
                                ),
                              ),
                              Text(
                                'À ${_nearest!.distanceKm.toStringAsFixed(2)} km • Ma position : étoile dorée',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: HomePage.kOnSurfaceMuted,
                                ),
                              ),
                            ],
                          )
                        : Text(
                            _error ?? 'Position GPS non détectée.',
                            style: const TextStyle(
                                fontSize: 12, color: HomePage.kError),
                          ),
              ),
              IconButton(
                tooltip: 'Actualiser GPS',
                onPressed: _isLocating ? null : _locateAndFindNearest,
                icon: const Icon(Icons.my_location, color: HomePage.kPrimary),
              ),
              IconButton(
                tooltip: 'Vue Satellite / Plan',
                onPressed: () =>
                    setState(() => _satelliteView = !_satelliteView),
                icon: Icon(
                  _satelliteView ? Icons.map : Icons.satellite_alt,
                  color: HomePage.kSecondary,
                ),
              ),
            ],
          ),
        ),

        // Carte + popup flottant stylisé
        Expanded(
          child: Stack(
            children: [
              ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(16)),
                child: IgnorePointer(
                  ignoring: _isSheetOpen,
                  child: GoogleMap(
                    initialCameraPosition: const CameraPosition(
                      target: _casablancaCenter,
                      zoom: 12.5,
                    ),
                    mapType:
                        _satelliteView ? MapType.satellite : MapType.normal,
                    myLocationEnabled: false,
                    myLocationButtonEnabled: false,
                    scrollGesturesEnabled: !_isSheetOpen,
                    zoomGesturesEnabled: !_isSheetOpen,
                    rotateGesturesEnabled: !_isSheetOpen,
                    tiltGesturesEnabled: !_isSheetOpen,
                    markers: _buildMarkers(),
                    onTap: (_) {
                      if (_selectedCampus != null) {
                        setState(() => _selectedCampus = null);
                      }
                    },
                    onMapCreated: (controller) => _mapController = controller,
                  ),
                ),
              ),
              if (_selectedCampus != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _buildSelectedCampusCard(_selectedCampus!),
                ),
            ],
          ),
        ),

        // Barre inférieure compacte (sans long défilement horizontal)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: const BoxDecoration(
            color: HomePage.kSurfaceCard,
            border: Border(top: BorderSide(color: HomePage.kOutline)),
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _openCampusPickerSheet,
                  icon: const Icon(Icons.list_alt, size: 18),
                  label: Text(
                    _selectedCity == 'Toutes'
                        ? 'Sites (${EmsiCampus.all.length})'
                        : '$_selectedCity (${_filteredCampuses.length})',
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: HomePage.kSecondary,
                    side: const BorderSide(color: HomePage.kOutline),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              if (_nearest != null) ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => _focusCampus(_nearest!.campus),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: HomePage.kPrimary,
                    backgroundColor: HomePage.kPrimaryContainer,
                    side: BorderSide(
                      color: HomePage.kPrimary.withValues(alpha: 0.35),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.star, size: 16),
                      SizedBox(width: 4),
                      Text('Proche', style: TextStyle(fontSize: 12.5)),
                    ],
                  ),
                ),
              ],
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/rag_chat'),
                icon: const Icon(Icons.chat, size: 16),
                label: const Text('Chat', style: TextStyle(fontSize: 12.5)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: HomePage.kPrimary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
