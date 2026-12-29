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
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

const cyan = Color(0xFF19E3FF), lime = Color(0xFFB6FF2E);
const pink = Color(0xFFFF2E78), card = Color(0xFF101C2C);

Widget txt(String s, double size, [Color c = Colors.white]) => Text(s,
    style: TextStyle(
        color: c,
        fontSize: size,
        fontStyle: FontStyle.italic,
        fontWeight: FontWeight.w900));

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
  final trail = <LatLng>[];
  StreamSubscription<Position>? sub;
  Timer? tick;
  Position? last;
  DateTime? seen;
  LatLng? line;
  final lapWatch = Stopwatch();
  double speed = 0, meters = 0, prevV = 0, runT = 0, runD = 0;
  int target = 0, laps = 0;
  double? bestLap, delta;
  bool left = false, armed = false, running = false, streets = false;
  String result = '';

  bool get stale =>
      seen == null || DateTime.now().difference(seen!).inSeconds > 3;

  @override
  void initState() {
    super.initState();
    start();
    tick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      setState(() {
        if (stale) speed = 0;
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

  void arm(int m) {
    target = m;
    armed = running = false;
    runT = runD = 0;
    result = '';
  }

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
      dt /= 2;
    } else if (v == 0) {
      running = false;
      return;
    }
    final step = (prevV + v) / 2 / 3.6 * dt;
    if (runD + step >= target) {
      final f = (target - runD) / step;
      result = '${(runT + dt * f).toStringAsFixed(2)} s  '
          '@ ${(prevV + (v - prevV) * f).round()} km/h';
      running = armed = false;
      HapticFeedback.vibrate();
    } else {
      runD += step;
      runT += dt;
    }
  }

  void lap(LatLng here) {
    if (line == null) return;
    final d = Geolocator.distanceBetween(
        line!.latitude, line!.longitude, here.latitude, here.longitude);
    if (d > 60) left = true;
    final t = lapWatch.elapsedMilliseconds / 1000;
    if (d < 20 && left && t > 15) {
      delta = bestLap == null ? null : t - bestLap!;
      bestLap = min(t, bestLap ?? t);
      laps++;
      left = false;
      lapWatch.reset();
    }
  }

  void onFix(Position p) {
    final here = LatLng(p.latitude, p.longitude);
    var v = max(0.0, p.speed) * 3.6;
    if (v < 3) v = 0;
    final dt = seen == null
        ? 9.0
        : p.timestamp.difference(last!.timestamp).inMicroseconds / 1e6;
    final good = p.accuracy <= 25;
    setState(() {
      drag(v, dt, good);
      if (good) {
        lap(here);
        if (v > 0 && last != null) {
          meters += Geolocator.distanceBetween(
              last!.latitude, last!.longitude, p.latitude, p.longitude);
          trail.add(here);
        }
      }
      prevV = v;
      speed = v;
      seen = DateTime.now();
      last = p;
    });
  }

  void menu(String c) => setState(() {
        if (c == 'reset') {
          trail.clear();
          meters = 0;
          laps = 0;
          line = null;
          bestLap = delta = null;
          lapWatch
            ..stop()
            ..reset();
          arm(0);
        } else if (c == 'line') {
          if (last == null || stale) return;
          line = LatLng(last!.latitude, last!.longitude);
          left = false;
          lapWatch
            ..reset()
            ..start();
        } else if (c == 'streets') {
          streets = !streets;
        } else {
          arm(int.parse(c));
        }
      });

  Widget tile(String name, String value, Color c) => Expanded(
        child: Container(
          margin: const EdgeInsets.all(3),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(10),
              border: Border(bottom: BorderSide(color: c, width: 4))),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(children: [txt(name, 12, c), txt(value, 30)])),
        ),
      );

  Widget mapBox() {
    if (streets && last != null) {
      final here = LatLng(last!.latitude, last!.longitude);
      return FlutterMap(
        key: ValueKey(here),
        options: MapOptions(initialCenter: here, initialZoom: 16),
        children: [
          TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.racedash'),
          MarkerLayer(markers: [
            Marker(point: here, child: const Icon(Icons.circle, color: pink))
          ]),
          const SimpleAttributionWidget(source: Text('OpenStreetMap')),
        ],
      );
    }
    return CustomPaint(
        size: Size.infinite, painter: Track(List.of(trail), line));
  }

  @override
  Widget build(BuildContext context) {
    final t = lapWatch.elapsedMilliseconds;
    final time = '${t ~/ 60000}:'
        '${(t % 60000 / 1000).toStringAsFixed(2).padLeft(5, '0')}';
    final status = target == 0
        ? (stale ? 'NO GPS - TAP' : 'GPS READY')
        : result.isNotEmpty
            ? result
            : running
                ? '$target m  ${runT.toStringAsFixed(1)} s'
                : armed
                    ? 'GO!'
                    : 'STOP AND WAIT';
    return Scaffold(
      backgroundColor: const Color(0xFF050A12),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(children: [
            Row(children: [
              PopupMenuButton<String>(
                icon: const Icon(Icons.menu, color: cyan),
                onSelected: menu,
                itemBuilder: (_) => [
                  for (final e in {
                    'line': 'Set lap start here',
                    'reset': 'Reset track',
                    '201': 'Drag test 201 m',
                    '400': 'Drag test 400 m',
                    '0': 'Stop drag test',
                    'streets': 'Track / street map',
                  }.entries)
                    PopupMenuItem(value: e.key, child: Text(e.value)),
                ],
              ),
              txt('RACEPANEL', 20, cyan),
              const Spacer(),
              GestureDetector(
                  onTap: () {
                    start();
                    if (target != 0) setState(() => arm(target));
                  },
                  child: txt(status, 18, lime)),
            ]),
            LinearProgressIndicator(
                value: min(speed / 160, 1),
                minHeight: 14,
                color: speed > 100 ? pink : cyan,
                backgroundColor: card),
            Expanded(
              flex: 3,
              child: Row(children: [
                Expanded(
                  flex: 3,
                  child: FittedBox(
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                        txt('${speed.round()}', 120),
                        txt(' km/h', 24, cyan),
                      ])),
                ),
                Expanded(flex: 2, child: mapBox()),
              ]),
            ),
            Expanded(
              flex: 2,
              child: Row(children: [
                tile('METERS RUN', '${meters.round()} m', cyan),
                tile('LAP ${laps + 1}', time, lime),
                tile(
                    'VS BEST',
                    delta == null
                        ? '--'
                        : '${delta! > 0 ? '+' : ''}${delta!.toStringAsFixed(2)}',
                    pink),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class Track extends CustomPainter {
  Track(this.trail, this.line);
  final List<LatLng> trail;
  final LatLng? line;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 4;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = cyan.withValues(alpha: 0.35);
    canvas.drawCircle(c, r, ring);
    canvas.drawCircle(c, r / 2, ring);
    if (trail.isEmpty) return;
    final here = trail.last;
    final k = cos(here.latitude * pi / 180);
    Offset m(LatLng p) => Offset(
        (p.longitude - here.longitude) * 111320 * k,
        (here.latitude - p.latitude) * 111320);
    var far = 50.0;
    for (final p in trail) {
      far = max(far, m(p).distance);
    }
    Offset at(LatLng p) => c + m(p) * (r * 0.9 / far);
    final path = Path()..moveTo(at(trail.first).dx, at(trail.first).dy);
    for (final p in trail) {
      path.lineTo(at(p).dx, at(p).dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = lime);
    if (line != null) canvas.drawCircle(at(line!), 6, Paint()..color = cyan);
    canvas.drawCircle(c, 7, Paint()..color = pink);
  }

  @override
  bool shouldRepaint(Track old) => true;
}
