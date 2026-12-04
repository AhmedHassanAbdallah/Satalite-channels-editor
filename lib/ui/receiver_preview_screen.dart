import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models/receiver_database.dart';

/// The channel list drawn the way a receiver menu shows it: numbered rows,
/// names cut to what the receiver stores, ten rows a page.
class ReceiverPreviewScreen extends StatefulWidget {
  final ReceiverDatabase db;
  final int maxNameChars;
  final bool radio;

  const ReceiverPreviewScreen({super.key, required this.db, required this.maxNameChars, this.radio = false});

  @override
  State<ReceiverPreviewScreen> createState() => _ReceiverPreviewScreenState();
}

class _ReceiverPreviewScreenState extends State<ReceiverPreviewScreen> {
  static const _rows = 10;
  static const _navy = Color(0xFF0B1E4A);
  static const _navy2 = Color(0xFF14306E);
  static const _focus = Color(0xFFFFC72C);

  late bool _radio = widget.radio;
  int _cursor = 0;
  final _keys = FocusNode();

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  List<Channel> get _list => _radio ? widget.db.radioChannels : widget.db.tvChannels;

  void _move(int by) {
    final n = _list.length;
    if (n == 0) return;
    setState(() => _cursor = (_cursor + by).clamp(0, n - 1));
  }

  String _cut(String name) {
    final clean = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= widget.maxNameChars ? clean : clean.substring(0, widget.maxNameChars);
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final page = list.isEmpty ? 0 : _cursor ~/ _rows;
    final pages = math.max(1, (list.length + _rows - 1) ~/ _rows);
    final start = page * _rows;
    final current = list.isEmpty ? null : list[_cursor];
    final tp = current == null ? null : widget.db.findTransponder(current.tpId);
    final sat = current == null ? null : widget.db.satelliteOfChannel(current);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('شكلها على الريسيفر'),
        actions: [
          TextButton.icon(
            onPressed: () => setState(() {
              _radio = !_radio;
              _cursor = 0;
            }),
            icon: Icon(_radio ? Icons.tv_rounded : Icons.radio_rounded),
            label: Text(_radio ? 'تلفزيون' : 'راديو'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: KeyboardListener(
                  focusNode: _keys,
                  autofocus: true,
                  onKeyEvent: (e) {
                    if (e is! KeyDownEvent) return;
                    if (e.logicalKey == LogicalKeyboardKey.arrowDown) _move(1);
                    if (e.logicalKey == LogicalKeyboardKey.arrowUp) _move(-1);
                  },
                  child: GestureDetector(
                    onVerticalDragEnd: (d) => _move((d.primaryVelocity ?? 0) < 0 ? _rows : -_rows),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [_navy2, _navy],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        border: Border.all(color: Colors.white24, width: 2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: DefaultTextStyle(
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontFamily: 'monospace'),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              color: Colors.black26,
                              child: Row(
                                children: [
                                  Text(_radio ? 'Radio List' : 'TV List',
                                      style: const TextStyle(fontWeight: FontWeight.w700)),
                                  const Spacer(),
                                  Flexible(
                                    child: Text(sat?.name.trim() ?? '',
                                        maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                children: [
                                  for (var i = start; i < start + _rows; i++)
                                    Expanded(
                                      child:
                                          i < list.length ? _row(i, list[i]) : const SizedBox(width: double.infinity),
                                    ),
                                ],
                              ),
                            ),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              color: Colors.black38,
                              child: Text(
                                tp == null
                                    ? 'Page ${page + 1}/$pages'
                                    : '${tp.frequencyMhz} ${tp.polarityLabel} ${tp.symbolRate}   '
                                        'SID ${current!.sid}   ${page + 1}/$pages',
                                textDirection: TextDirection.ltr,
                                style: const TextStyle(fontSize: 13, color: Colors.white70),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _key(Icons.keyboard_double_arrow_up_rounded, 'صفحة', () => _move(-_rows)),
                  _key(Icons.keyboard_arrow_up_rounded, 'فوق', () => _move(-1)),
                  _key(Icons.keyboard_arrow_down_rounded, 'تحت', () => _move(1)),
                  _key(Icons.keyboard_double_arrow_down_rounded, 'صفحة', () => _move(_rows)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                'الأسماء مقصوصة على ${widget.maxNameChars} حرف زي ما الرسيفر بيشيلها. '
                'الشكل الحقيقي بيختلف من جهاز للتاني.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(int i, Channel c) {
    final focused = i == _cursor;
    final fav = (c.favoriteMask ?? 0) != 0;
    return InkWell(
      onTap: () => setState(() => _cursor = i),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: focused ? _focus : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            Text(
              (i + 1).toString().padLeft(4, '0'),
              textDirection: TextDirection.ltr,
              style: TextStyle(color: focused ? Colors.black : Colors.white70),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _cut(c.name),
                maxLines: 1,
                overflow: TextOverflow.clip,
                softWrap: false,
                style: TextStyle(color: focused ? Colors.black : Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
            if (c.hidden == true)
              Icon(Icons.visibility_off, size: 14, color: focused ? Colors.black54 : Colors.white38),
            if (fav) Icon(Icons.favorite, size: 14, color: focused ? Colors.red.shade800 : Colors.redAccent),
            if (c.scrambled == true) ...[
              const SizedBox(width: 4),
              Icon(Icons.attach_money_rounded, size: 16, color: focused ? Colors.black : Colors.amberAccent),
            ],
          ],
        ),
      ),
    );
  }

  Widget _key(IconData icon, String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Colors.white30),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        onPressed: onTap,
        child: Column(children: [Icon(icon), Text(label, style: const TextStyle(fontSize: 11))]),
      ),
    );
  }
}
