import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

const red = Color(0xFFFF1F2D);
const yellow = Color(0xFFFFD400);
const full = 180.0;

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
  int moving = 0, limit = 120;
  bool mapReady = false, flash = false;
  String? error;

  bool get stale =>
      lastFix == null || DateTime.now().difference(lastFix!).inSeconds > 3;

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
      setState(() => error = 'Allow location, then tap here');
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
      map.moveAndRotate(here, 16, raw > 5 ? -p.heading : map.camera.rotation);
    }
  }

  @override
  void dispose() {
    sub?.cancel();
    tick?.cancel();
    super.dispose();
  }

  Widget box(String label, String value, Color edge) => Expanded(
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.all(3),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
              color: const Color(0xFF15171C),
              border: Border(left: BorderSide(color: edge, width: 5))),
          child: FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(color: edge, fontSize: 12)),
                  Text(value,
                      style: const TextStyle(
                          fontSize: 28,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w900)),
                ]),
          ),
        ),
      );

  Widget lights() => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(12, (i) {
          final on = speed > limit * (0.4 + i * 0.05);
          final c = i < 5
              ? Colors.greenAccent
              : i < 9
                  ? yellow
                  : red;
          return Container(
            width: 26,
            height: 12,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: on ? c : c.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              boxShadow: on ? [BoxShadow(color: c, blurRadius: 10)] : null,
            ),
          );
        }),
      );

  Widget gauge() => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 1800),
        builder: (_, t, __) => CustomPaint(
          painter: Arc(max(speed, sin(pi * t) * full)),
          child: Stack(children: [
            Align(
              alignment: const Alignment(0, 0.1),
              child: FractionallySizedBox(
                widthFactor: 0.5,
                heightFactor: 0.4,
                child: FittedBox(
                  child: Text('${speed.round()}',
                      style: const TextStyle(
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w900)),
                ),
              ),
            ),
            const Align(
                alignment: Alignment(0, 0.55),
                child: Text('km/h',
                    style: TextStyle(color: yellow, fontSize: 18))),
            Align(
              alignment: Alignment.bottomCenter,
              child: GestureDetector(
                onTap: start,
                child: Text(
                    error ??
                        (stale
                            ? 'Searching for GPS'
                            : 'GPS ±${accuracy.round()} m'),
                    style: TextStyle(
                        color: stale || accuracy > 25 ? red : Colors.white60)),
              ),
            ),
          ]),
        ),
      );

  Widget miniMap() => FlutterMap(
        mapController: map,
        options: MapOptions(
            initialCenter: const LatLng(0, 0),
            initialZoom: 2,
            onMapReady: () => mapReady = true),
        children: [
          TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.racedash'),
          if (trail.length > 1)
            PolylineLayer(polylines: [
              Polyline(points: List.of(trail), color: red, strokeWidth: 5)
            ]),
          if (last != null)
            MarkerLayer(markers: [
              Marker(
                  point: LatLng(last!.latitude, last!.longitude),
                  child: const Icon(Icons.circle, color: red, size: 20))
            ]),
          const SimpleAttributionWidget(
              source: Text('OpenStreetMap', style: TextStyle(fontSize: 9))),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final avg = moving == 0 ? 0.0 : meters / moving * 3.6;
    final time = Duration(seconds: moving).toString().split('.').first;
    return Scaffold(
      backgroundColor: flash ? const Color(0xFF7A0008) : Colors.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(children: [
            lights(),
            const SizedBox(height: 6),
            Expanded(
              child: Row(children: [
                Expanded(
                  flex: 2,
                  child: Column(children: [
                    box('Max km/h', '${top.round()}', red),
                    box('Average', '${avg.round()}', yellow),
                    box('Trip km', (meters / 1000).toStringAsFixed(2),
                        Colors.white),
                    box('Ride time', time, Colors.white),
                  ]),
                ),
                Expanded(flex: 5, child: gauge()),
                Expanded(
                  flex: 3,
                  child: Column(children: [
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                            border: Border.all(color: red, width: 2)),
                        child: miniMap(),
                      ),
                    ),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                              onPressed: () =>
                                  setState(() => limit = max(20, limit - 10)),
                              icon: const Icon(Icons.remove)),
                          Text('Warn $limit',
                              style: const TextStyle(
                                  color: yellow, fontSize: 18)),
                          IconButton(
                              onPressed: () => setState(() => limit += 10),
                              icon: const Icon(Icons.add)),
                        ]),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class Arc extends CustomPainter {
  Arc(this.value);
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.56);
    final r = min(size.width / 2, size.height * 0.56) - 8;
    const begin = 5 * pi / 6, span = 4 * pi / 3, n = 45;
    final ring = Rect.fromCircle(center: c, radius: r - 10);

    for (var i = 0; i < n; i++) {
      final f = i / n;
      final color = f < 0.55
          ? Colors.white
          : f < 0.75
              ? yellow
              : red;
      final on = value > f * full;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 20
        ..color = on ? color : color.withValues(alpha: 0.13);
      canvas.drawArc(ring, begin + f * span, span / n * 0.75, false, paint);
    }

    for (var v = 0; v <= full; v += 20) {
      final a = begin + v / full * span;
      final text = TextPainter(
        text: TextSpan(
            text: '$v',
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
        textDirection: TextDirection.ltr,
      )..layout();
      final pos = c + Offset(cos(a), sin(a)) * (r - 34);
      text.paint(canvas, pos - Offset(text.width / 2, text.height / 2));
    }

    final a = begin + min(value, full) / full * span;
    final dir = Offset(cos(a), sin(a));
    canvas.drawLine(
        c + dir * (r - 26),
        c + dir * r,
        Paint()
          ..color = red
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(Arc old) => old.value != value;
}
