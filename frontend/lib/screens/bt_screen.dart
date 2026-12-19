import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'home_page.dart';

class BleItem {
  final String id;
  final String name;
  final int rssi;
  final bool isSimulated;
  final String? locationHint;
  final BluetoothDevice? rawDevice;

  const BleItem({
    required this.id,
    required this.name,
    required this.rssi,
    this.isSimulated = false,
    this.locationHint,
    this.rawDevice,
  });
}

class BtScreen extends StatefulWidget {
  const BtScreen({super.key});

  @override
  State<BtScreen> createState() => _BtScreenState();
}

class _BtScreenState extends State<BtScreen> {
  final List<BleItem> _items = [];
  bool _isScanning = false;
  bool _useSimulator = kIsWeb;
  String? _connectedId;
  String _statusMessage = 'Prêt à scanner les périphériques BLE.';
  StreamSubscription<List<ScanResult>>? _scanSub;

  static const List<BleItem> _simulatedBeacons = [
    BleItem(
      id: 'EMSI-BEACON-01',
      name: 'EMSI-Salle-B12-IIR',
      rssi: -52,
      isSimulated: true,
      locationHint: 'Campus Centre • 2e étage',
    ),
    BleItem(
      id: 'EMSI-BEACON-02',
      name: 'EMSI-Labo-IA-Cloud',
      rssi: -64,
      isSimulated: true,
      locationHint: 'Campus Centre • Bloc C',
    ),
    BleItem(
      id: 'EMSI-BEACON-03',
      name: 'EMSI-Scolarite-RDC',
      rssi: -71,
      isSimulated: true,
      locationHint: 'Rez-de-chaussée • Accueil',
    ),
    BleItem(
      id: 'EMSI-BEACON-04',
      name: 'EMSI-Bibliotheque',
      rssi: -79,
      isSimulated: true,
      locationHint: 'Espace calme • 1er étage',
    ),
  ];

  @override
  void dispose() {
    _scanSub?.cancel();
    if (!kIsWeb) {
      FlutterBluePlus.stopScan().catchError((_) {});
    }
    super.dispose();
  }

  Future<void> _startScan() async {
    setState(() {
      _isScanning = true;
      _items.clear();
      _connectedId = null;
      _statusMessage = _useSimulator
          ? 'Simulation BLE en cours (balises campus EMSI)...'
          : 'Scan Bluetooth Low Energy réel en cours...';
    });

    if (_useSimulator || kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;
      setState(() {
        _items.addAll(_simulatedBeacons);
        _isScanning = false;
        _statusMessage =
            '${_items.length} balises simulées détectées (mode démo PC/soutenance).';
      });
      return;
    }

    try {
      await _scanSub?.cancel();
      _scanSub = FlutterBluePlus.scanResults.listen((results) {
        if (!mounted) return;
        final mapped = results.map((r) {
          final name = r.device.platformName.trim().isNotEmpty
              ? r.device.platformName
              : (r.advertisementData.advName.trim().isNotEmpty
                  ? r.advertisementData.advName
                  : 'Appareil inconnu');
          return BleItem(
            id: r.device.remoteId.str,
            name: name,
            rssi: r.rssi,
            isSimulated: false,
            rawDevice: r.device,
          );
        }).toList()
          ..sort((a, b) => b.rssi.compareTo(a.rssi));

        setState(() {
          _items
            ..clear()
            ..addAll(mapped);
        });
      });

      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 6));
      await Future.delayed(const Duration(seconds: 6));
      if (!mounted) return;
      setState(() {
        _isScanning = false;
        _statusMessage = _items.isEmpty
            ? 'Aucun appareil BLE réel trouvé. Activez le mode simulateur pour tester.'
            : '${_items.length} périphérique(s) BLE détecté(s).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isScanning = false;
        _useSimulator = true;
        _items.addAll(_simulatedBeacons);
        _statusMessage =
            'Bluetooth indisponible sur cet appareil : bascule automatique en mode simulateur.';
      });
    }
  }

  Future<void> _toggleConnection(BleItem item) async {
    if (_connectedId == item.id) {
      if (!item.isSimulated && item.rawDevice != null) {
        await item.rawDevice!.disconnect().catchError((_) {});
      }
      setState(() => _connectedId = null);
      return;
    }

    if (!item.isSimulated && item.rawDevice != null) {
      try {
        await item.rawDevice!.connect(timeout: const Duration(seconds: 5));
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Connexion impossible : $e')),
        );
        return;
      }
    }

    if (!mounted) return;
    setState(() => _connectedId = item.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          item.isSimulated
              ? 'Balise simulée connectée : ${item.name}'
              : 'Connecté à ${item.name}',
        ),
        backgroundColor: HomePage.kPrimary,
      ),
    );
  }

  String _signalLabel(int rssi) {
    if (rssi >= -60) return 'Fort';
    if (rssi >= -75) return 'Moyen';
    return 'Faible';
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: HomePage.kSurfaceCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: HomePage.kOutline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.bluetooth_searching, color: HomePage.kPrimary),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Scan BLE & Balises Campus',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: HomePage.kSecondary,
                      ),
                    ),
                  ),
                  Switch(
                    value: _useSimulator,
                    activeColor: HomePage.kPrimary,
                    onChanged: kIsWeb
                        ? null
                        : (val) => setState(() => _useSimulator = val),
                  ),
                ],
              ),
              Text(
                kIsWeb
                    ? 'Mode simulateur actif (Web PC).'
                    : (_useSimulator
                        ? 'Mode simulateur forcé (balises EMSI fictives).'
                        : 'Mode scan BLE réel (Android).'),
                style: const TextStyle(fontSize: 12, color: HomePage.kOnSurfaceMuted),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _isScanning ? null : _startScan,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: HomePage.kPrimary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: _isScanning
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.radar, size: 18),
                  label: Text(_isScanning ? 'Scan en cours...' : 'Lancer le scan BLE'),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _statusMessage,
                style: const TextStyle(fontSize: 12, color: HomePage.kOnSurfaceMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_items.isEmpty && !_isScanning)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                'Appuyez sur « Lancer le scan BLE » pour afficher les balises.',
                style: TextStyle(color: HomePage.kOnSurfaceMuted, fontSize: 13),
              ),
            ),
          )
        else
          ..._items.map((item) {
            final isConnected = _connectedId == item.id;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: HomePage.kSurfaceCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isConnected ? HomePage.kPrimary : HomePage.kOutline,
                  width: isConnected ? 1.5 : 1,
                ),
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: isConnected
                      ? HomePage.kPrimaryContainer
                      : HomePage.kSurfaceMuted,
                  child: Icon(
                    isConnected ? Icons.bluetooth_connected : Icons.bluetooth,
                    color: isConnected ? HomePage.kPrimary : HomePage.kOnSurfaceMuted,
                    size: 20,
                  ),
                ),
                title: Text(
                  item.name,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: HomePage.kSecondary,
                  ),
                ),
                subtitle: Text(
                  '${item.locationHint ?? item.id} • ${item.rssi} dBm (${_signalLabel(item.rssi)})',
                  style: const TextStyle(fontSize: 12, color: HomePage.kOnSurfaceMuted),
                ),
                trailing: TextButton(
                  onPressed: () => _toggleConnection(item),
                  child: Text(
                    isConnected ? 'Déconnecter' : 'Simuler',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isConnected ? HomePage.kError : HomePage.kPrimary,
                    ),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}
