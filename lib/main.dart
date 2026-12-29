import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(
      [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  WakelockPlus.enable();
  runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const Dash()));
}

class Dash extends StatefulWidget {
  const Dash({super.key});
  @override
  State<Dash> createState() => _DashState();
}

class _DashState extends State<Dash> {
  final map = MapController();
  final trail = <LatLng>[];
  StreamSubscription<Position>? sub;
  Timer? tick;
  Position? last;
  DateTime? lastFix;
  double speed = 0, top = 0, meters = 0, accuracy = 999;
  int moving = 0, limit = 100;
  bool mapReady = false, flash = false;
  String? error;

  @override
  void initState() {
    super.initState();
    start();
    tick = Timer.periodic(const Duration(milliseconds: 500), (t) {
      setState(() {
        flash = !stale && speed > limit && !flash;
        if (t.tick.isEven && speed > 0 && !stale) moving++;
        if (stale) speed = 0;
      });
    });
  }

  bool get stale =>
      lastFix == null || DateTime.now().difference(lastFix!).inSeconds > 3;

  Future<void> start() async {
    setState(() => error = null);
    if (!await Geolocator.isLocationServiceEnabled()) {
      setState(() => error = 'Turn on GPS, then tap here');
      return;
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p == LocationPermission.denied ||
        p == LocationPermission.deniedForever) {
      setState(() => error = 'Allow location in phone settings, then tap here');
      return;
    }
    await sub?.cancel();
    sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
          intervalDuration: const Duration(milliseconds: 200)),
    ).listen(onFix,
        onError: (_) => setState(() => error = 'GPS lost. Tap to retry'));
  }

  void onFix(Position p) {
    final here = LatLng(p.latitude, p.longitude);
    var raw = max(0.0, p.speed) * 3.6;
    if (raw < 3) raw = 0;
    setState(() {
      accuracy = p.accuracy;
      lastFix = DateTime.now();
      speed = raw == 0 ? 0 : speed * 0.35 + raw * 0.65;
      if (p.accuracy > 25) return;
      top = max(top, speed);
      if (raw > 0 && last != null) {
        meters += Geolocator.distanceBetween(
            last!.latitude, last!.longitude, p.latitude, p.longitude);
        trail.add(here);
      }
      last = p;
    });
    if (mapReady) {
      // heading-up only while moving; GPS heading is noise at a stop
      map.moveAndRotate(here, 16, raw > 5 ? -p.heading : map.camera.rotation);
    }
  }

  @override
  void dispose() {
    sub?.cancel();
    tick?.cancel();
    super.dispose();
  }

  Widget stat(String label, String value) => Column(children: [
        Text(label, style: const TextStyle(color: Colors.yellow, fontSize: 13)),
        Text(value,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
      ]);

  @override
  Widget build(BuildContext context) {
    final avg = moving == 0 ? 0.0 : meters / moving * 3.6;
    final time = Duration(seconds: moving).toString().split('.').first;
    return Scaffold(
      backgroundColor: flash ? Colors.red.shade900 : Colors.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(children: [
            SizedBox(
                height: 70,
                width: double.infinity,
                child: CustomPaint(painter: Bar(speed))),
            Expanded(
              child: Row(children: [
                Expanded(
                  flex: 3,
                  child: Column(children: [
                    Expanded(
                      child: FittedBox(
                        child: Text('${speed.round()}',
                            style: const TextStyle(
                                fontSize: 160,
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w900)),
                      ),
                    ),
                    const Text('km/h', style: TextStyle(fontSize: 20)),
                    GestureDetector(
                      onTap: start,
                      child: Text(
                          error ??
                              (stale
                                  ? 'Searching for GPS'
                                  : 'GPS ±${accuracy.round()} m'),
                          style: TextStyle(
                              color: stale || accuracy > 25
                                  ? Colors.red
                                  : Colors.white70)),
                    ),
                  ]),
                ),
                Expanded(
                  flex: 2,
                  child: FlutterMap(
                    mapController: map,
                    options: MapOptions(
                        initialCenter: const LatLng(0, 0),
                        initialZoom: 2,
                        onMapReady: () => mapReady = true),
                    children: [
                      TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.example.racedash'),
                      if (trail.length > 1)
                        PolylineLayer(polylines: [
                          Polyline(
                              points: List.of(trail),
                              color: Colors.red,
                              strokeWidth: 5)
                        ]),
                      if (last != null)
                        MarkerLayer(markers: [
                          Marker(
                              point: LatLng(last!.latitude, last!.longitude),
                              child: const Icon(Icons.circle,
                                  color: Colors.red, size: 20))
                        ]),
                      const SimpleAttributionWidget(
                          source: Text('OpenStreetMap contributors')),
                    ],
                  ),
                ),
              ]),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
              stat('Max', '${top.round()}'),
              stat('Average', '${avg.round()}'),
              stat('Trip km', (meters / 1000).toStringAsFixed(2)),
              stat('Ride time', time),
              Row(children: [
                IconButton(
                    iconSize: 34,
                    onPressed: () => setState(() => limit = max(20, limit - 10)),
                    icon: const Icon(Icons.remove)),
                stat('Warn at', '$limit'),
                IconButton(
                    iconSize: 34,
                    onPressed: () => setState(() => limit += 10),
                    icon: const Icon(Icons.add)),
              ]),
            ]),
          ]),
        ),
      ),
    );
  }
}

class Bar extends CustomPainter {
  Bar(this.speed);
  final double speed;
  @override
  void paint(Canvas canvas, Size size) {
    const n = 40, full = 180.0;
    final w = size.width / n;
    for (var i = 0; i < n; i++) {
      final f = i / (n - 1);
      final y = 30 * pow(1 - f, 2).toDouble();
      final color = f < 0.55
          ? Colors.white
          : f < 0.8
              ? Colors.yellow
              : Colors.red;
      canvas.drawRect(
          Rect.fromLTWH(i * w, y, w - 3, 40),
          Paint()
            ..color =
                speed > f * full ? color : color.withValues(alpha: 0.15));
    }
  }

  @override
  bool shouldRepaint(Bar old) => old.speed != speed;
}
