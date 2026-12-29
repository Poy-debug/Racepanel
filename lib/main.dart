import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'menu.dart';

const red = Color(0xFFE5202E), orange = Color(0xFFFF8A1F);
const navy = Color(0xFF161A33), panel = Color(0xFF2A3158);
const bold = TextStyle(
    color: Colors.white, fontStyle: FontStyle.italic, fontWeight: FontWeight.w900);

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
  final best = <int, double>{};
  StreamSubscription<Position>? sub;
  Timer? tick;
  Position? last;
  DateTime? fixTime;
  double speed = 0, top = 0, meters = 0, accuracy = 999;
  double prevV = 0, runT = 0, runD = 0;
  int moving = 0, limit = 120, target = 0, view = 0;
  bool mapReady = false, armed = false, running = false;
  String result = '';

  bool get stale =>
      fixTime == null || DateTime.now().difference(fixTime!).inSeconds > 3;

  @override
  void initState() {
    super.initState();
    start();
    tick = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {
        if (stale) speed = 0;
        if (speed > 0) moving++;
      });
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    tick?.cancel();
    super.dispose();
  }

  Future<void> start() async {
    if (!await Geolocator.isLocationServiceEnabled()) return;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p == LocationPermission.denied ||
        p == LocationPermission.deniedForever) return;
    await sub?.cancel();
    sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
          intervalDuration: const Duration(milliseconds: 200)),
    ).listen(onFix, onError: (_) {});
  }

  void arm(int m) => setState(() {
        target = m;
        armed = running = false;
        runT = runD = 0;
        result = '';
        view = 0;
      });

  void drag(double v, double dt, bool good) {
    if (target == 0 || result.isNotEmpty) return;
    if (!good || dt > 3) {
      armed = running = false;
      return;
    }
    if (!running) {
      if (v == 0) armed = true;
      if (v == 0 || !armed) return;
      running = true;
      runT = runD = 0;
      dt /= 2; // launch happened somewhere between two GPS fixes
    } else if (v == 0) {
      running = false;
      return;
    }
    final step = (prevV + v) / 2 / 3.6 * dt;
    if (runD + step >= target) {
      final f = (target - runD) / step;
      final t = runT + dt * f;
      final trap = prevV + (v - prevV) * f;
      best[target] = min(t, best[target] ?? t);
      result = '${t.toStringAsFixed(2)} s  @ ${trap.round()} km/h';
      running = armed = false;
      HapticFeedback.vibrate();
    } else {
      runD += step;
      runT += dt;
    }
  }

  void onFix(Position p) {
    final here = LatLng(p.latitude, p.longitude);
    var v = max(0.0, p.speed) * 3.6;
    if (v < 3) v = 0;
    final dt = fixTime == null
        ? 9.0
        : p.timestamp.difference(last!.timestamp).inMicroseconds / 1e6;
    final good = p.accuracy <= 25;
    setState(() {
      drag(v, dt, good);
      prevV = v;
      accuracy = p.accuracy;
      fixTime = DateTime.now();
      speed = v;
      if (good) {
        top = max(top, v);
        if (v > 0 && last != null) {
          meters += Geolocator.distanceBetween(
              last!.latitude, last!.longitude, p.latitude, p.longitude);
          trail.add(here);
        }
      }
      last = p;
    });
    if (mapReady) map.move(here, 16);
  }

  void menu(String c) {
    if (c == 'reset') {
      setState(() {
        trail.clear();
        best.clear();
        top = meters = 0;
        moving = 0;
      });
      arm(0);
    } else if (c == 'map') {
      setState(() => view = 1 - view);
    } else if (c == 'up') {
      setState(() => limit += 10);
    } else if (c == 'down') {
      setState(() => limit = max(20, limit - 10));
    } else {
      arm(int.parse(c));
    }
  }

  Widget label(String s, [double size = 16]) =>
      Text(s, style: bold.copyWith(fontSize: size));

  Widget gauge() => CustomPaint(
        painter: Arc(speed),
        child: LayoutBuilder(
          builder: (_, c) => Stack(children: [
            Align(
              alignment: const Alignment(0, 0.65),
              child: SizedBox(
                height: c.maxHeight * 0.42,
                child: FittedBox(child: label('${speed.round()}', 100)),
              ),
            ),
            Align(
                alignment: Alignment.bottomCenter,
                child: label('km/h', 20)),
            Align(
              alignment: const Alignment(0.38, 0.55),
              child: Container(
                padding: const EdgeInsets.all(6),
                color: panel,
                child: label(target == 0
                    ? 'MAX\n${top.round()}'
                    : '$target m\n${runD.round()}'),
              ),
            ),
          ]),
        ),
      );

  Widget mapView() => FlutterMap(
        mapController: map,
        options: MapOptions(
            initialCenter: const LatLng(0, 0),
            initialZoom: 2,
            onMapReady: () => mapReady = true),
        children: [
          TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.racedash'),
          PolylineLayer(polylines: [
            if (trail.length > 1)
              Polyline(points: List.of(trail), color: red, strokeWidth: 5)
          ]),
          MarkerLayer(markers: [
            if (last != null)
              Marker(
                  point: LatLng(last!.latitude, last!.longitude),
                  child: const Icon(Icons.circle, color: red))
          ]),
          const SimpleAttributionWidget(source: Text('OpenStreetMap')),
        ],
      );

  String get status {
    if (target == 0) return 'TAP FOR DRAG TEST';
    if (result.isNotEmpty) {
      return '$result  |  best ${best[target]!.toStringAsFixed(2)}';
    }
    if (running) return '${runT.toStringAsFixed(1)} s';
    return armed ? 'READY - GO!' : 'STOP AND WAIT FOR GPS';
  }

  @override
  Widget build(BuildContext context) {
    final avg = moving == 0 ? 0 : (meters / moving * 3.6).round();
    final time = Duration(seconds: moving).toString().split('.').first;
    return Scaffold(
      backgroundColor: speed > limit ? const Color(0xFF5A0010) : navy,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(children: [
            Row(children: [
              RaceMenu(
                icon: const Icon(Icons.menu),
                onSelected: menu,
                itemBuilder: (_) => [
                  for (final e in {
                    'reset': 'Reset track',
                    'map': 'Map / gauge',
                    '201': 'Drag test 201 m',
                    '400': 'Drag test 400 m',
                    '0': 'Stop drag test',
                    'up': 'Warning +10 ($limit)',
                    'down': 'Warning -10',
                  }.entries)
                    PopupMenuItem(value: e.key, child: Text(e.value)),
                ],
              ),
              Expanded(child: Center(child: label('RACEDASH', 20))),
              GestureDetector(
                onTap: start,
                child: label(stale ? 'NO GPS' : 'GPS ±${accuracy.round()} m'),
              ),
            ]),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(10, (i) {
                final on = speed > limit * (0.35 + i * 0.07);
                final c = i < 6 ? red : orange;
                return Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                      shape: BoxShape.circle, color: on ? c : panel),
                );
              }),
            ),
            Expanded(
              child: IndexedStack(
                  index: view,
                  sizing: StackFit.expand,
                  children: [gauge(), mapView()]),
            ),
            const SizedBox(height: 4),
            GestureDetector(
              onTap: () => arm(target == 0 ? 201 : target),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                decoration: BoxDecoration(
                    color: red, borderRadius: BorderRadius.circular(8)),
                child: label(status, 18),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              color: panel,
              padding: const EdgeInsets.all(6),
              child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    label('TRIP ${(meters / 1000).toStringAsFixed(2)} km'),
                    label('AVG $avg'),
                    label('TIME $time'),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class Arc extends CustomPainter {
  Arc(this.speed);
  final double speed;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 18;
    final w = size.height * 0.16;
    final r = min(size.width / 2, size.height - 20) - w / 2;
    final box = Rect.fromCircle(
        center: Offset(size.width / 2, size.height - 14), radius: r);
    for (var i = 0; i < n; i++) {
      final end = i >= n - 3;
      final color = speed > i * 10
          ? (end ? red : orange)
          : (end ? const Color(0xFF7A1630) : const Color(0xFF3D4675));
      canvas.drawArc(
          box,
          pi + i * pi / n,
          pi / n * 0.88,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w
            ..color = color);
    }
  }

  @override
  bool shouldRepaint(Arc old) => old.speed != speed;
}
