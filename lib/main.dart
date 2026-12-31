import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:wakelock_plus/wakelock_plus.dart';

const cyan = Color(0xFF19E3FF), lime = Color(0xFFB6FF2E);
const pink = Color(0xFFFF2E78), orange = Color(0xFFFF8A1F);
const red = Color(0xFFFF2E4D), card = Color(0xFF101C2C);
const off = Color(0xFF1C2A3D);

Widget txt(String s, double size, [Color c = Colors.white]) => Text(s,
    style: TextStyle(
        color: c,
        fontSize: size,
        fontStyle: FontStyle.italic,
        fontWeight: FontWeight.w900));

String clock(int ms) {
  final s = (ms % 60000) / 1000;
  return '${ms ~/ 60000}:${s.toStringAsFixed(2).padLeft(5, '0')}';
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(
      [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  WakelockPlus.enable();
  runApp(MaterialApp(
      title: 'Poy racing panel',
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
  final mapCtl = MapController();
  final trail = <LatLng>[];
  final session = Stopwatch();
  final lapWatch = Stopwatch();
  StreamSubscription<Position>? sub;
  Timer? tick;
  Position? last;
  DateTime? seen;
  LatLng? line;
  double speed = 0, top = 0, meters = 0, prevV = 0, runT = 0, runD = 0;
  double? bestLap, delta;
  int target = 0, laps = 0;
  bool left = false, armed = false, running = false, streets = false;
  bool mapReady = false;
  String result = '';

  bool get stale =>
      seen == null || DateTime.now().difference(seen!).inSeconds > 3;

  @override
  void initState() {
    super.initState();
    session.start();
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
      lapWatch..reset()..start();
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
        top = max(top, v);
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
    if (streets && mapReady) mapCtl.move(here, 16);
  }

  void pick(String c) {
    if (c == 'reset') {
      trail.clear();
      meters = top = 0;
      laps = 0;
      line = null;
      bestLap = delta = null;
      lapWatch..stop()..reset();
      session..reset()..start();
      arm(0);
    } else if (c == 'line') {
      if (last == null || stale) return;
      line = LatLng(last!.latitude, last!.longitude);
      left = false;
      lapWatch..reset()..start();
    } else if (c == 'map') {
      mapReady = false;
      streets = !streets;
    } else if (c == 'stop') {
      arm(0);
    } else {
      arm(int.parse(c));
    }
  }

  void openMenu() {
    showDialog(
      context: context,
      builder: (d) => Dialog(
        backgroundColor: const Color(0xFF0A1220),
        shape: RoundedRectangleBorder(
            side: const BorderSide(color: cyan, width: 2),
            borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            txt('POY RACING PANEL', 22, cyan),
            const SizedBox(height: 8),
            Row(children: [
              option(d, 'map', 'TRACK MAP',
                  streets ? 'NOW: STREETS' : 'NOW: TRACK', cyan),
              option(d, '201', 'DRAG 201 m', 'TAP TO ARM', lime),
              option(d, '400', 'DRAG 400 m', 'TAP TO ARM', lime),
              option(d, '1000', 'DRAG 1 km', 'TAP TO ARM', lime),
            ]),
            Row(children: [
              option(d, 'line', 'LAP START', 'SET HERE', cyan),
              option(d, 'stop', 'STOP TEST', 'CANCEL', pink),
              option(d, 'reset', 'RESET TRACK', 'HOLD TO CLEAR', pink,
                  hold: true),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget option(BuildContext d, String id, String title, String sub, Color c,
      {bool hold = false}) {
    void go() {
      Navigator.pop(d);
      setState(() => pick(id));
    }

    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Material(
          color: c.withValues(alpha: 0.12),
          shape: RoundedRectangleBorder(
              side: BorderSide(color: c, width: 2),
              borderRadius: BorderRadius.circular(12)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: hold ? null : go,
            onLongPress: hold ? go : null,
            child: SizedBox(
              height: 84,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [txt(title, 18), txt(sub, 11, c)]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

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
              child: Column(children: [txt(name, 12, c), txt(value, 28)])),
        ),
      );

  Widget mapBox() {
    if (streets) {
      return FlutterMap(
        mapController: mapCtl,
        options: MapOptions(
            initialCenter: last == null
                ? const LatLng(0, 0)
                : LatLng(last!.latitude, last!.longitude),
            initialZoom: last == null ? 2 : 16,
            onMapReady: () => mapReady = true),
        children: [
          TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.racedash'),
          MarkerLayer(markers: [
            if (last != null)
              Marker(
                  point: LatLng(last!.latitude, last!.longitude),
                  child: const Icon(Icons.circle, color: pink))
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
              IconButton(
                  onPressed: openMenu,
                  icon: const Icon(Icons.menu, color: cyan, size: 30)),
              txt('POY RACING PANEL', 20, cyan),
              const Spacer(),
              GestureDetector(
                  onTap: () {
                    start();
                    if (target != 0) setState(() => arm(target));
                  },
                  child: txt(status, 18, lime)),
            ]),
            SizedBox(
              height: 56,
              width: double.infinity,
              child: CustomPaint(painter: SpeedArc(speed / 160)),
            ),
            Expanded(
              child: Row(children: [
                Expanded(
                  flex: 3,
                  child: FittedBox(
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                        txt('${speed.round()}', 100),
                        txt(' km/h', 24, cyan),
                      ])),
                ),
                Expanded(flex: 2, child: mapBox()),
              ]),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 78,
              child: Row(children: [
                tile('METERS RUN', '${meters.round()} m', cyan),
                tile('LAP ${laps + 1}', clock(lapWatch.elapsedMilliseconds),
                    lime),
                tile(
                    'VS BEST',
                    delta == null
                        ? '--'
                        : '${delta! > 0 ? '+' : ''}${delta!.toStringAsFixed(2)}',
                    pink),
                tile('ELAPSED', clock(session.elapsedMilliseconds), cyan),
                tile('TOP km/h', '${top.round()}', lime),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class SpeedArc extends CustomPainter {
  SpeedArc(this.fraction);
  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(0, h - 4)
      ..cubicTo(w * 0.04, h * 0.6, w * 0.08, h * 0.28, w * 0.16, h * 0.28)
      ..lineTo(w, h * 0.28);
    final line = path.computeMetrics().first;
    const n = 40;
    for (var i = 0; i < n; i++) {
      final a = i / n, b = (i + 0.8) / n;
      final color = a < 0.5 ? cyan : a < 0.8 ? orange : red;
      canvas.drawPath(
          line.extractPath(line.length * a, line.length * b),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 10
            ..strokeCap = StrokeCap.butt
            ..color = fraction > a ? color : off);
    }
  }

  @override
  bool shouldRepaint(SpeedArc old) => old.fraction != fraction;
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
