import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../art.dart';
import '../data.dart';

class C {
  static const bg = Color(0xFF0A0503);
  static const panel = Color(0xFF140904);
  static const amber = Color(0xFFFF8A1E);
  static const hot = Color(0xFFFFB35C);
  static const brand = Color(0xFFF34220);
  static const yel = Color(0xFFFFC94A);
  static const dim = Color(0xFF8A4512);
  static const faint = Color(0xFF3A1A08);
  static const cream = Color(0xFFF8E8CE);
  static const soft = Color(0xFFD9B48F);
  static const desc = Color(0xFFC9A585);
  static const tint = Color(0xFFFF7A1A);
}

TextStyle mono(double s, {Color c = C.amber, double ls = 0.5, double h = 1.05}) =>
    TextStyle(fontFamily: 'VT323', fontFamilyFallback: const ['JBM'], fontSize: s, color: c, letterSpacing: ls, height: h);
TextStyle head(double s, {Color c = C.cream, List<Shadow>? shadows}) =>
    TextStyle(fontFamily: 'Tek', fontFamilyFallback: const ['JBM'], fontSize: s, color: c, height: 1.05, shadows: shadows);
TextStyle pix(double s, {Color c = C.brand}) => TextStyle(fontFamily: 'Pix', fontFamilyFallback: const ['Tek'], fontSize: s, color: c, letterSpacing: 2);

const glow = [Shadow(color: Color(0x8CFF8A1E), blurRadius: 6), Shadow(color: Color(0x40F34220), blurRadius: 18)];

// ------------------------------------------------------------------ focusable pixel button (mouse, keyboard and controller)
class PixBtn extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final bool on; // filled amber
  final bool main;
  final bool focusable;
  final bool autofocus;
  final EdgeInsets pad;
  final Color? border;
  final FocusNode? focusNode;
  const PixBtn(
      {super.key,
      required this.child,
      this.onTap,
      this.on = false,
      this.main = false,
      this.focusable = true,
      this.autofocus = false,
      this.pad = const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      this.border,
      this.focusNode});
  @override
  State<PixBtn> createState() => _PixBtnState();
}

class _PixBtnState extends State<PixBtn> {
  bool _focus = false, _hover = false;
  @override
  Widget build(BuildContext context) {
    final filled = widget.on || widget.main;
    final bc = _focus ? C.yel : (_hover || filled ? C.amber : (widget.border ?? C.dim));
    return FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      enabled: widget.focusable,
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onFocusChange: (v) {
        if (v) Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 120), alignment: .5);
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          widget.onTap?.call();
          return null;
        }),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          padding: widget.pad,
          decoration: BoxDecoration(
            color: filled ? (_hover ? C.hot : C.amber) : (_hover ? const Color(0xD9281004) : const Color(0xCC0D0603)),
            border: Border.all(color: bc, width: _focus ? 2 : 1),
            boxShadow: _focus
                ? const [BoxShadow(color: Color(0x80FFC94A), blurRadius: 14)]
                : _hover
                    ? const [BoxShadow(color: Color(0x66FF8A1E), blurRadius: 10)]
                    : null,
          ),
          child: DefaultTextStyle.merge(style: mono(21, c: filled ? C.bg : C.amber), child: widget.child),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ cover / hero / logo image from the art cache
class ArtImage extends StatefulWidget {
  final Game game;
  final String kind;
  final BoxFit fit;
  final Alignment align;
  final Widget? placeholder;
  final int? cacheWidth;
  final void Function(bool ok)? onResult;
  final FilterQuality quality;
  const ArtImage(this.game, this.kind,
      {super.key, this.fit = BoxFit.cover, this.align = Alignment.center, this.placeholder, this.cacheWidth, this.onResult, this.quality = FilterQuality.medium});
  @override
  State<ArtImage> createState() => _ArtImageState();
}

class _ArtImageState extends State<ArtImage> {
  String? _path;
  int _ver = -1;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ArtImage old) {
    super.didUpdateWidget(old);
    if (old.game.id != widget.game.id || old.kind != widget.kind || (Art.version[widget.game.id] ?? 0) != _ver) _load();
  }

  void _load() {
    final v = Art.version[widget.game.id] ?? 0;
    final id = widget.game.id;
    if (v != _ver && _path != null) FileImage(File(_path!)).evict();
    _ver = v;
    _done = false;
    _path = null;
    Art.get(widget.game, widget.kind).then((p) {
      if (!mounted || widget.game.id != id) return;
      setState(() {
        _path = p;
        _done = true;
      });
      widget.onResult?.call(p != null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _path;
    if (p == null) return widget.placeholder ?? const SizedBox();
    return Image.file(
      File(p),
      key: ValueKey('$p#$_ver'),
      fit: widget.fit,
      alignment: widget.align,
      cacheWidth: widget.cacheWidth,
      gaplessPlayback: true,
      filterQuality: widget.quality,
      errorBuilder: (_, __, ___) => widget.placeholder ?? const SizedBox(),
      frameBuilder: (ctx, child, frame, sync) =>
          AnimatedOpacity(opacity: frame == null && !sync ? 0 : 1, duration: const Duration(milliseconds: 260), child: child),
    );
  }

  bool get loading => !_done;
}

/// amber monochrome look for covers that are not selected
/// (one merged colour matrix: grayscale + contrast, multiplied by the amber tint)
const _k = 1.18, _tg = 0x7A / 255, _tb = 0x1A / 255;
const amberMatrix = ColorFilter.matrix(<double>[
  0.2126 * _k, 0.7152 * _k, 0.0722 * _k, 0, -18, //
  0.2126 * _k * _tg, 0.7152 * _k * _tg, 0.0722 * _k * _tg, 0, -18 * _tg,
  0.2126 * _k * _tb, 0.7152 * _k * _tb, 0.0722 * _k * _tb, 0, -18 * _tb,
  0, 0, 0, 1, 0,
]);

Widget amberTint(Widget child, bool on) => on ? ColorFiltered(colorFilter: amberMatrix, child: child) : child;

// ------------------------------------------------------------------ CRT overlays
class Scanlines extends StatelessWidget {
  final double strength;
  const Scanlines({super.key, this.strength = .26});
  @override
  Widget build(BuildContext context) => IgnorePointer(child: CustomPaint(painter: _ScanPainter(strength), size: Size.infinite));
}

class _ScanPainter extends CustomPainter {
  final double s;
  _ScanPainter(this.s);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Color.fromRGBO(0, 0, 0, s);
    for (double y = 2; y < size.height; y += 3) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), p);
    }
  }

  @override
  bool shouldRepaint(_ScanPainter o) => o.s != s;
}

class CrtOverlay extends StatefulWidget {
  const CrtOverlay({super.key});
  @override
  State<CrtOverlay> createState() => _CrtOverlayState();
}

class _CrtOverlayState extends State<CrtOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 8));
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(fit: StackFit.expand, children: [
        const RepaintBoundary(child: Scanlines()),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(radius: 1.05, colors: [Color(0x00000000), Color(0x00000000), Color(0xCC000000)], stops: [0, .62, 1]),
          ),
        ),
        if (false) RepaintBoundary(
          child: AnimatedBuilder(
          animation: _c,
          builder: (ctx, _) {
            final t = _c.value;
            final h = MediaQuery.of(ctx).size.height;
            return Stack(children: [
              Positioned(
                left: 0,
                right: 0,
                top: -140 + t * (h + 280),
                height: 140,
                child: const DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00FFAA5A), Color(0x0BFFAA5A), Color(0x00FFAA5A)]))),
              ),
            ]);
          },
        )),
      ]),
    );
  }
}

/// retro perspective floor grid
class FloorGrid extends StatefulWidget {
  const FloorGrid({super.key});
  @override
  State<FloorGrid> createState() => _FloorGridState();
}

class _FloorGridState extends State<FloorGrid> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 3));
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  @override
  void initState() {
    super.initState();
    _c.stop();
    _c.value = .35;
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
      child: RepaintBoundary(child: CustomPaint(painter: _FloorPainter(_c), size: Size.infinite, isComplex: true, willChange: false)));
}

class _FloorPainter extends CustomPainter {
  final Animation<double> anim;
  _FloorPainter(this.anim) : super(repaint: anim);
  Paint? _vp;
  Size? _vs;
  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value;
    final top = size.height * .55, bottom = size.height;
    final cx = size.width / 2;
    final h = bottom - top;
    for (var i = 0; i < 14; i++) {
      final z = (i + t) / 14; // 0..1 far..near
      final y = top + h * math.pow(z, 2.2);
      final a = (z * .28).clamp(0, .28).toDouble();
      canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = C.amber.withValues(alpha: a)..strokeWidth = 1);
    }
    if (_vp == null || _vs != size) {
      _vs = size;
      _vp = Paint()
        ..shader = LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [C.amber.withValues(alpha: 0), C.amber.withValues(alpha: .22)])
            .createShader(Rect.fromLTRB(0, top, size.width, bottom))
        ..strokeWidth = 1;
    }
    for (var i = -24; i <= 24; i++) {
      canvas.drawLine(Offset(cx + i * size.width / 90, top), Offset(cx + i * size.width / 12, bottom), _vp!);
    }
  }

  @override
  bool shouldRepaint(_FloorPainter o) => false;
}

class Stripes extends StatelessWidget {
  const Stripes({super.key});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (final c in const [C.brand, C.amber, C.yel]) Container(width: 26, height: 5, margin: const EdgeInsets.only(right: 4), color: c),
      ]);
}

/// dotted / dithered placeholder cover with the game name
class PhCover extends StatelessWidget {
  final String name, sub;
  const PhCover(this.name, this.sub, {super.key});
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.center, colors: [Color(0x4DF34220), Color(0x00F34220)])),
      child: Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _DotPainter()),
        Padding(
          padding: const EdgeInsets.all(10),
          child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: head(17, c: C.hot), maxLines: 4, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text(sub, style: mono(15, c: C.dim)),
          ]),
        ),
      ]),
    );
  }
}

class _DotPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0x47FF8A1E);
    for (double y = 2; y < size.height; y += 5) {
      for (double x = 2; x < size.width; x += 5) {
        canvas.drawRect(Rect.fromLTWH(x, y, 1, 1), p);
      }
    }
  }

  @override
  bool shouldRepaint(_) => false;
}

InputDecoration pixInput(String hint, {Color fill = const Color(0xFF0D0603), bool thick = false}) => InputDecoration(
      hintText: hint,
      hintStyle: mono(thick ? 26 : 21, c: C.dim),
      isDense: true,
      filled: true,
      fillColor: fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: thick ? C.amber : C.dim, width: thick ? 2 : 1)),
      focusedBorder: const OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: C.yel, width: 2)),
    );
