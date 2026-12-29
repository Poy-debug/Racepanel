import 'package:flutter/material.dart';

class RaceMenu extends StatelessWidget {
  const RaceMenu(
      {super.key, required this.onSelected, this.icon, this.itemBuilder});
  final void Function(String) onSelected;
  final Widget? icon;
  final Object? itemBuilder;

  @override
  Widget build(BuildContext context) {
    Widget button(BuildContext d, String id, String title, String sub, Color c,
        {bool hold = false}) {
      void pick() {
        Navigator.pop(d);
        onSelected(id);
      }

      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Material(
            color: c.withValues(alpha: 0.15),
            shape: BeveledRectangleBorder(
                side: BorderSide(color: c, width: 2),
                borderRadius: BorderRadius.circular(14)),
            child: InkWell(
              onTap: hold ? null : pick,
              onLongPress: hold ? pick : null,
              child: SizedBox(
                height: 80,
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 24,
                              fontStyle: FontStyle.italic,
                              fontWeight: FontWeight.w900)),
                      Text(sub, style: TextStyle(color: c, fontSize: 12)),
                    ]),
              ),
            ),
          ),
        ),
      );
    }

    const cyan = Color(0xFF19E3FF), lime = Color(0xFFB6FF2E);
    const pink = Color(0xFFFF2E78);
    return IconButton(
      iconSize: 32,
      icon: const Icon(Icons.grid_view_rounded, color: cyan),
      onPressed: () => showDialog(
        context: context,
        builder: (d) => Dialog(
          backgroundColor: const Color(0xFF0A1220),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('RACE MENU',
                  style: TextStyle(
                      color: cyan, fontSize: 18, letterSpacing: 4)),
              Row(children: [
                button(d, '201', '201 m', 'DRAG TEST', lime),
                button(d, '401', '401 m', 'DRAG TEST', lime),
                button(d, '1000', '1 km', 'DRAG TEST', lime),
              ]),
              Row(children: [
                button(d, 'line', 'LAP', 'SET START HERE', cyan),
                button(d, 'streets', 'MAP', 'TRACK / STREET', cyan),
                button(d, '0', 'STOP', 'END TEST', pink),
                button(d, 'reset', 'RESET', 'HOLD TO CLEAR', pink,
                    hold: true),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
