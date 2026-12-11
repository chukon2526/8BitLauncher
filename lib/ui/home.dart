import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../app.dart';
import '../art.dart';
import '../data.dart';
import '../shell.dart';
import '../win.dart';
import 'dialogs.dart';
import 'theme.dart';

final model = AppModel();

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WindowListener {
  final _root = FocusNode(debugLabel: 'root');
  final _searchCtl = TextEditingController();
  final _searchFocus = FocusNode();
  bool _searching = false;
  bool _booted = false;
  final List<String> _bootLines = [];
  String _launching = '';
  Timer? _clockT, _padT, _heroT, _liveT;
  String _clock = '';
  Game? _heroGame;
  bool _focused = true;
  bool _maximized = true;
  DateTime _escAt = DateTime(2000);

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    model.addListener(_onModel);
    _tick();
    _clockT = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
    _liveT = Timer.periodic(const Duration(seconds: 60), (_) {
      if (modalOpen == 0) model.refreshInfo();
    });
    _boot();
    _startPad();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    model.removeListener(_onModel);
    _clockT?.cancel();
    _padT?.cancel();
    _heroT?.cancel();
    _liveT?.cancel();
    super.dispose();
  }

  void _tick() {
    final d = DateTime.now();
    setState(() => _clock = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}');
  }

  // decode the neighbours' pictures ahead of time so switching shows them instantly
  String _preKey = '';
  void _precache() {
    final v = model.view;
    final key = '${model.tab}:${model.sel}:${v.length}:${model.sort}';
    if (key == _preKey) return;
    _preKey = key;
    for (var i = model.sel - 2; i <= model.sel + 2; i++) {
      if (i < 0 || i >= v.length) continue;
      final hero = File(Art.path(v[i].id, 'hero'));
      if (hero.existsSync()) precacheImage(ResizeImage(FileImage(hero), width: 2560), context);
      final logo = File(Art.path(v[i].id, 'logo'));
      if (logo.existsSync()) precacheImage(FileImage(logo), context);
    }
  }

  void _onModel() {
    final g = model.cur;
    if (_booted) _precache();
    if (g?.id != _heroGame?.id) {
      _heroT?.cancel();
      _heroT = Timer(const Duration(milliseconds: 110), () {
        if (mounted) setState(() => _heroGame = model.cur);
      });
    }
    if (mounted) setState(() {});
  }

  Future<void> _boot() async {
    for (final l in ['ENTERTAIN SYSTEM BIOS v3.0 // FLUTTER', 'BỘ NHỚ ............................ OK', 'MÀN HÌNH CRT ...................... ẤM', 'ĐANG DÒ THƯ VIỆN GAME ...']) {
      setState(() => _bootLines.add(l));
      await Future.delayed(const Duration(milliseconds: 130));
    }
    await Future.delayed(const Duration(milliseconds: 30));
    model.scan();
    final g = model.games;
    int by(String s) => g.where((x) => x.source == s).length;
    setState(() {
      _bootLines.add('  STEAM ${'.' * 26} ${by('steam')}');
      for (final e in const [['epic', 'EPIC'], ['gog', 'GOG'], ['ubisoft', 'UBISOFT'], ['folder', 'THƯ MỤC RIÊNG'], ['manual', 'TỰ THÊM']]) {
        if (by(e[0]) > 0) _bootLines.add('  ${e[1]} ${'.' * (32 - e[1].length).clamp(2, 40)} ${by(e[0])}');
      }
      _bootLines.add('TỔNG ${g.length} GAME. SẴN SÀNG.');
    });
    await Future.delayed(const Duration(milliseconds: 600));
    setState(() {
      _booted = true;
      _heroGame = model.cur;
    });
    _root.requestFocus();
  }

  // ------------------------------------------------------------ window events
  @override
  void onWindowClose() => windowManager.hide();
  @override
  void onWindowFocus() {
    _focused = true;
    model.refreshInfo();
  }

  @override
  void onWindowBlur() => _focused = false;
  @override
  void onWindowMaximize() => setState(() => _maximized = true);
  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  // ------------------------------------------------------------ actions
  Future<void> _play() async {
    final g = model.cur;
    if (g == null) return;
    final err = model.launch(g);
    if (err != null) {
      model.toast(err, err: true);
      return;
    }
    Sfx.play('launch');
    setState(() => _launching = g.name);
    await Future.delayed(const Duration(milliseconds: 1900));
    if (mounted) setState(() => _launching = '');
    if (Store.cfg.minimizeOnLaunch) windowManager.minimize();
  }

  void _openDir() {
    final g = model.cur;
    if (g == null) return;
    if (g.dir.isEmpty) {
      model.toast('Không biết thư mục của game này', err: true);
      return;
    }
    final e = shellOpen(g.dir);
    if (e != null) model.toast(e, err: true);
  }

  void _openSearch() {
    setState(() => _searching = true);
    Future.delayed(const Duration(milliseconds: 30), () => _searchFocus.requestFocus());
  }

  void _closeSearch(bool clear) {
    if (clear) {
      _searchCtl.clear();
      model.setQuery('');
    }
    setState(() => _searching = false);
    _root.requestFocus();
  }

  Future<void> _dialog(Future<void> Function(BuildContext) open) async {
    await open(context);
    if (mounted) _root.requestFocus();
  }

  void _edit() {
    final g = model.cur;
    if (g != null) _dialog((c) => showEditDialog(c, g));
  }

  void _art() {
    final g = model.cur;
    if (g != null) _dialog((c) => showArtDialog(c, g));
  }

  void _settings() => _dialog(showSettingsDialog);
  void _add() => _dialog(showAddDialog);

  // ------------------------------------------------------------ keyboard
  KeyEventResult _onKey(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final rep = e is KeyRepeatEvent;
    if (k == LogicalKeyboardKey.arrowRight) {
      model.move(1);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      model.move(-1);
    } else if (rep) {
      return KeyEventResult.ignored;
    } else if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.keyQ || k == LogicalKeyboardKey.pageUp) {
      model.switchTab(-1);
    } else if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.keyE || k == LogicalKeyboardKey.pageDown) {
      model.switchTab(1);
    } else if (k == LogicalKeyboardKey.tab) {
      model.switchTab(HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
    } else if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _play();
    } else if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.keyY) {
      _edit();
    } else if (k == LogicalKeyboardKey.keyV) {
      _fav();
    } else if (k == LogicalKeyboardKey.keyI || k == LogicalKeyboardKey.keyX) {
      _art();
    } else if (k == LogicalKeyboardKey.keyF) {
      _openDir();
    } else if (k == LogicalKeyboardKey.keyS) {
      _settings();
    } else if (k == LogicalKeyboardKey.keyZ) {
      model.cycleSort();
    } else if (k == LogicalKeyboardKey.keyN) {
      _add();
    } else if (k == LogicalKeyboardKey.slash) {
      _openSearch();
    } else if (k == LogicalKeyboardKey.home) {
      model.select(0);
    } else if (k == LogicalKeyboardKey.end) {
      model.select(model.view.length - 1);
    } else if (k == LogicalKeyboardKey.f11) {
      toggleFullscreen();
    } else if (k == LogicalKeyboardKey.escape) {
      if (model.query.isNotEmpty) {
        _closeSearch(true);
      } else if (DateTime.now().difference(_escAt).inMilliseconds < 700) {
        windowManager.hide();
      } else {
        _escAt = DateTime.now();
        model.toast('Bấm ESC lần nữa để ẩn launcher xuống khay');
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ------------------------------------------------------------ Xbox controller
  final Map<String, (DateTime, int)> _held = {};
  DateTime? _guideAt;
  bool _guideFired = false;
  String _padName = 'CHƯA THẤY';

  void _startPad() {
    final x = XInput();
    if (!x.available) return;
    _padT = Timer.periodic(const Duration(milliseconds: 16), (_) {
      final s = x.poll();
      final name = x.anyConnected ? 'XBOX / XINPUT' : 'CHƯA THẤY';
      if (name != _padName) setState(() => _padName = name);
      // hold the Xbox button anywhere to bring the launcher up
      if (s.has(XBtn.guide)) {
        _guideAt ??= DateTime.now();
        if (!_guideFired && DateTime.now().difference(_guideAt!).inMilliseconds > 700) {
          _guideFired = true;
          showMain();
        }
      } else {
        _guideAt = null;
        _guideFired = false;
      }
      if (!_focused || !_booted) {
        _held.clear();
        return;
      }
      final l = s.has(XBtn.left) || s.lx < -16000, r = s.has(XBtn.right) || s.lx > 16000;
      final u = s.has(XBtn.up) || s.ly > 16000, d = s.has(XBtn.down) || s.ly < -16000;
      if (modalOpen > 0) {
        void dir(TraversalDirection t) => FocusManager.instance.primaryFocus?.focusInDirection(t);
        _btn('L', l, () => dir(TraversalDirection.left), true);
        _btn('R', r, () => dir(TraversalDirection.right), true);
        _btn('U', u, () => dir(TraversalDirection.up), true);
        _btn('D', d, () => dir(TraversalDirection.down), true);
        _btn('A', s.has(XBtn.a), () {
          final c = FocusManager.instance.primaryFocus?.context;
          if (c != null) Actions.maybeInvoke(c, const ActivateIntent());
        });
        _btn('B', s.has(XBtn.b), () {
          final nav = navKey.currentState;
          if (nav != null && nav.canPop()) {
            Sfx.play('back');
            nav.pop();
          }
        });
        return;
      }
      _btn('L', l, () => model.move(-1), true);
      _btn('R', r, () => model.move(1), true);
      _btn('U', u, () => model.switchTab(-1));
      _btn('D', d, () => model.switchTab(1));
      _btn('A', s.has(XBtn.a), _play);
      _btn('B', s.has(XBtn.b), () {
        if (_searching || model.query.isNotEmpty) _closeSearch(true);
      });
      _btn('X', s.has(XBtn.x), _art);
      _btn('Y', s.has(XBtn.y), _edit);
      _btn('LB', s.has(XBtn.lb), () => model.switchTab(-1));
      _btn('RB', s.has(XBtn.rb), () => model.switchTab(1));
      _btn('LT', s.lt > 120, model.cycleSort);
      _btn('RT', s.rt > 120, toggleFullscreen);
      _btn('VIEW', s.has(XBtn.back), _fav);
      _btn('START', s.has(XBtn.start), _settings);
    });
  }

  void _btn(String name, bool on, VoidCallback fn, [bool repeat = false]) {
    final now = DateTime.now();
    final h = _held[name];
    if (!on) {
      _held.remove(name);
      return;
    }
    if (h == null) {
      _held[name] = (now, 0);
      fn();
      return;
    }
    if (repeat && now.difference(h.$1).inMilliseconds > (h.$2 == 0 ? 260 : 80)) {
      _held[name] = (now, h.$2 + 1);
      fn();
    }
  }

  // ------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final g = model.cur;
    return Focus(
      focusNode: _root,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: C.bg,
        body: Stack(fit: StackFit.expand, children: [
          RepaintBoundary(child: _hero()),
          const Positioned(left: 0, right: 0, bottom: 0, top: 0, child: FloorGrid()),
          if (_booted && g != null) _info(g, size),
          if (_booted) _shelf(size),
          if (_booted && model.view.isEmpty) _empty(),
          _top(),
          if (_booted && hints) _footer(),
          if (_searching) _searchBox(),
          if (_launching.isNotEmpty) _launchOverlay(),
          if (!_booted) _bootScreen(),
          if (model.toastText.isNotEmpty) _toast(),
          const CrtOverlay(),
        ]),
      ),
    );
  }

  Widget _hero() {
    final g = _heroGame;
    return Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: C.bg),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: g == null ? const SizedBox.expand() : KeyedSubtree(key: ValueKey('${g.id}#${Art.version[g.id] ?? 0}'), child: _HeroImage(g)),
      ),
      const DecoratedBox(
          decoration: BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xF50A0503), Color(0xD10A0503), Color(0x400A0503), Color(0x1A0A0503)], stops: [0, .3, .62, 1]))),
      const DecoratedBox(
          decoration: BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xFF0A0503), Color(0xE60A0503), Color(0x000A0503)],
                  stops: [0, .26, .58]))),
      const DecoratedBox(
          decoration: BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xD90A0503), Color(0x000A0503)], stops: [0, .16]))),
      const ColoredBox(color: Color(0x14F35A14)),
    ]);
  }

  // ------------------------------------------------------------ top bar (drag to move the window)
  final Map<int, GlobalKey> _tabKeys = {};
  int _lastTabShown = -1;

  Widget _top() {
    final vis = model.visibleTabs();
    if (_lastTabShown != model.tab) {
      _lastTabShown = model.tab;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _tabKeys[model.tab]?.currentContext;
        if (c != null) Scrollable.ensureVisible(c, alignment: .5, duration: const Duration(milliseconds: 200));
      });
    }
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: 64,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanStart: (_) => windowManager.startDragging(),
        onDoubleTap: toggleMaximize,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xEB0A0503), Color(0x8C0A0503)]),
            border: Border(bottom: BorderSide(color: Color(0x59FF8A1E))),
          ),
          padding: const EdgeInsets.only(left: 40),
          child: Row(children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: 'ENTERTAIN ', style: pix(25)),
              TextSpan(text: 'SYSTEM', style: pix(25, c: C.cream)),
            ])),
            const SizedBox(width: 18),
            const Stripes(),
            const SizedBox(width: 14),
            Expanded(
              child: _booted
                  ? SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        _tabKey(hints ? '◀ LB' : '◀', () => model.switchTab(-1)),
                        for (final i in vis) _tabChip(i),
                        _tabKey(hints ? 'RB ▶' : '▶', () => model.switchTab(1)),
                      ]),
                    )
                  : const SizedBox(),
            ),
            const SizedBox(width: 10),
            if (_booted) ...[
              _tool('⌕', 'TÌM', _openSearch),
              _tool('+', 'THÊM', _add),
              _tool('⇅', sorts[model.sort].name.replaceAll(' ', ''), model.cycleSort),
              _tool('⛶', '', toggleFullscreen),
              _tool('⚙', 'CÀI ĐẶT', _settings),
            ],
            const SizedBox(width: 14),
            Text(_clock, style: mono(32, c: C.hot, ls: 2).copyWith(shadows: glow)),
            const SizedBox(width: 12),
            _winBtn('─', () => windowManager.minimize()),
            _winBtn(_maximized ? '❐' : '▢', toggleMaximize),
            _winBtn('✕', () => windowManager.hide(), close: true),
          ]),
        ),
      ),
    );
  }

  Widget _tabKey(String t, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 5),
              color: C.dim,
              child: Text(t, style: mono(16, c: C.bg))),
        ),
      );

  Widget _tabChip(int i) {
    final on = i == model.tab;
    final key = _tabKeys.putIfAbsent(i, () => GlobalKey());
    return GestureDetector(
      key: key,
      onTap: () => model.setTab(i),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 1),
          color: on ? C.amber : Colors.transparent,
          child: Text.rich(TextSpan(children: [
            TextSpan(text: tabs[i].name, style: mono(21, c: on ? C.bg : C.dim, ls: 1)),
            TextSpan(text: ' ${model.tabCount(i)}', style: mono(16, c: on ? C.bg : C.dim)),
          ])),
        ),
      ),
    );
  }

  Widget _tool(String ic, String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: PixBtn(
          focusable: false,
          onTap: onTap,
          border: C.faint,
          pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(ic, style: const TextStyle(fontFamily: 'JBM', fontSize: 16, color: C.hot)),
            if (label.isNotEmpty) ...[const SizedBox(width: 6), Text(label, style: mono(20))],
          ]),
        ),
      );

  Widget _winBtn(String t, VoidCallback onTap, {bool close = false}) => _HoverBox(
        onTap: onTap,
        hover: close ? C.brand : const Color(0x2EFF8A1E),
        child: SizedBox(
            width: 50, height: 64, child: Center(child: Text(t, style: const TextStyle(fontFamily: 'JBM', fontSize: 15, color: C.amber)))),
      );

  // ------------------------------------------------------------ details on the left
  Widget _info(Game g, Size size) {
    final inf = model.info[g.id];
    final j = g.j;
    final chips = <Widget>[
      _chip(srcName[g.source] ?? g.source),
      if (g.status.isNotEmpty)
        _chip('${stName[g.status]}${g.status == 'beaten' && (j?.beaten ?? '').isNotEmpty ? ' · ${j!.beaten.split('-').reversed.join('/')}' : ''}',
            fill: g.status == 'beaten' ? C.yel : g.status == 'dropped' ? const Color(0xFF5A2A1A) : C.amber,
            fg: g.status == 'dropped' ? C.soft : C.bg),
      if (g.rating > 0) _stars(g.rating),
      if (g.fav) _chip('★ YÊU THÍCH', fg: C.yel),
      if (g.hidden) _chip('ĐANG ẨN'),
      if (!g.canPlay) _chip('CHỈ TRONG NHẬT KÝ'),
    ];
    final meta = <String>[
      'MỞ GẦN NHẤT: ${_ago(g.last)}${g.count > 0 ? ' · ${g.count} LẦN' : ''}',
      if (inf != null && inf.from.isNotEmpty) 'NGUỒN: ${inf.from.toUpperCase()}',
    ];
    final stats = <Widget>[
      if (inf != null && inf.reviewPct >= 0)
        _stat('ĐÁNH GIÁ STEAM', inf.reviewDesc, sub: '${inf.reviewPct}% · ${_fmt(inf.reviewTotal)} lượt', color: _reviewColor(inf.reviewPct)),
      if (inf != null && inf.score.isNotEmpty) _stat(inf.scoreBy.isEmpty ? 'ĐIỂM' : inf.scoreBy, inf.score, color: _scoreColor(inf.score), big: true),
      if (inf != null && inf.release.isNotEmpty) _stat('PHÁT HÀNH', inf.release),
      if (inf != null && inf.dev.isNotEmpty) _stat('HÃNG LÀM', inf.dev, maxW: 260),
      if (inf != null && inf.genres.isNotEmpty) _stat('THỂ LOẠI', inf.genres.take(3).join(', '), maxW: 300),
    ];
    return Positioned(
      left: 64,
      top: 84,
      width: (size.width * .54).clamp(420, 720),
      bottom: 410,
      child: RepaintBoundary(child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Flexible(flex: 0, child: _Logo(g)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: chips),
        const SizedBox(height: 8),
        Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 18, children: [
          if (inf == null) Text('ĐANG DÒ DỮ LIỆU…', style: mono(24, c: C.dim)),
          if (inf?.players != null)
            Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              const RepaintBoundary(child: _LiveDot()),
              Text(_fmt(inf!.players!), style: mono(46, c: C.hot, h: .9).copyWith(shadows: glow)),
              const SizedBox(width: 8),
              Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('ĐANG CHƠI TRÊN STEAM', style: mono(18, c: C.dim, ls: 2))),
            ]),
          if (inf != null) _price(inf),
        ]),
        if (stats.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: stats),
        ],
        const SizedBox(height: 6),
        Text(meta.join('  ·  '), style: mono(18, c: C.dim, ls: 1), maxLines: 1, overflow: TextOverflow.ellipsis),
        if (inf != null && inf.desc.isNotEmpty) ...[
          const SizedBox(height: 8),
          Flexible(
              child: Text(inf.desc,
                  style: mono(21, c: C.desc, h: 1.12).copyWith(shadows: const [Shadow(color: Colors.black, blurRadius: 2)]),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis)),
        ],
        if ((j?.note ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
              padding: const EdgeInsets.only(left: 10),
              decoration: const BoxDecoration(border: Border(left: BorderSide(color: C.brand, width: 3))),
              child: Text(j!.note, style: mono(20, c: C.hot), maxLines: 2, overflow: TextOverflow.ellipsis)),
        ],
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          PixBtn(
              focusable: false,
              main: true,
              onTap: _play,
              pad: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
              child: Text.rich(TextSpan(children: [
                if (hints) TextSpan(text: 'Ⓐ ENTER  ', style: mono(19, c: const Color(0xFF6B2A05))),
                TextSpan(text: '▶  CHƠI', style: head(23, c: C.bg)),
              ]))),
          _act('Ⓨ SPACE', '✎  NHẬT KÝ', _edit),
          _act('⧉ V', g.fav ? '★  YÊU THÍCH' : '☆  YÊU THÍCH', _fav, on: g.fav),
          _act('Ⓧ I', '▣  ĐỔI ẢNH', _art),
          _act('F', '▤  THƯ MỤC', _openDir),
        ]),
      ])),
    );
  }

  bool get hints => Store.cfg.showHints;

  Color _reviewColor(int p) => p >= 80 ? C.yel : p >= 70 ? C.hot : p >= 40 ? C.amber : C.brand;
  Color _scoreColor(String s) {
    final n = int.tryParse(RegExp(r'\d+').firstMatch(s)?.group(0) ?? '') ?? 0;
    return n >= 75 ? C.yel : n >= 50 ? C.amber : C.brand;
  }

  Widget _stat(String label, String value, {String? sub, Color color = C.cream, bool big = false, double maxW = 360}) => Container(
        constraints: BoxConstraints(maxWidth: maxW),
        padding: const EdgeInsets.fromLTRB(10, 3, 12, 5),
        decoration: BoxDecoration(color: const Color(0xB30A0503), border: Border(left: BorderSide(color: color, width: 3))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: mono(15, c: C.dim, ls: 2)),
          Text(value, style: big ? head(26, c: color) : mono(22, c: color), maxLines: 1, overflow: TextOverflow.ellipsis),
          if (sub != null) Text(sub, style: mono(16, c: C.soft)),
        ]),
      );

  Widget _act(String k, String t, VoidCallback onTap, {bool on = false}) => PixBtn(
      focusable: false,
      onTap: onTap,
      child: Text.rich(TextSpan(children: [
        if (hints) TextSpan(text: '$k  ', style: mono(19, c: C.dim)),
        TextSpan(text: t, style: mono(21, c: on ? C.yel : C.amber)),
      ])));

  void _fav() {
    final g = model.cur;
    if (g == null) return;
    model.toggleFav(g);
    model.toast(g.fav ? '★ Đã thêm ${g.name} vào YÊU THÍCH' : 'Đã bỏ ${g.name} khỏi YÊU THÍCH');
  }

  Widget _chip(String t, {Color? fill, Color fg = C.amber}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: fill ?? const Color(0x990A0503), border: Border.all(color: fill ?? C.dim)),
        child: Text(t, style: mono(20, c: fill != null ? fg : fg, ls: 1)),
      );

  Widget _stars(int n) => Text.rich(TextSpan(children: [
        TextSpan(text: '★' * n, style: const TextStyle(color: C.yel, fontSize: 20)),
        TextSpan(text: '★' * (5 - n), style: const TextStyle(color: C.faint, fontSize: 20)),
      ]));

  Widget _price(Info i) {
    if (i.free) return Text('MIỄN PHÍ', style: mono(26, c: C.cream));
    if (i.price.isEmpty) return const SizedBox();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(i.price, style: mono(26, c: C.cream)),
      if (i.discount > 0) ...[
        const SizedBox(width: 8),
        Container(color: C.brand, padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('-${i.discount}%', style: mono(20, c: C.cream))),
        const SizedBox(width: 8),
        Text(i.initial, style: mono(20, c: C.dim).copyWith(decoration: TextDecoration.lineThrough, decorationColor: C.dim)),
      ],
    ]);
  }

  String _fmt(int n) {
    final s = n.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
      b.write(s[i]);
    }
    return b.toString();
  }

  String _ago(int t) {
    if (t == 0) return 'CHƯA MỞ LẦN NÀO';
    final s = DateTime.now().millisecondsSinceEpoch ~/ 1000 - t;
    if (s < 3600) return '${(s / 60).round().clamp(1, 59)} PHÚT TRƯỚC';
    if (s < 86400) return '${(s / 3600).round()} GIỜ TRƯỚC';
    return '${(s / 86400).round()} NGÀY TRƯỚC';
  }

  // ------------------------------------------------------------ cover shelf
  static const _anim = Duration(milliseconds: 190);

  Widget _shelf(Size size) {
    final v = model.view;
    final sel = model.sel;
    const step = 182.0, w0 = 164.0, w1 = 206.0;
    final first = (sel - 2).clamp(0, v.length);
    final last = (sel + (size.width / step).ceil() + 2).clamp(0, v.length);
    final anchor = sel < 1 ? sel : 1;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 40,
      height: 362,
      child: RepaintBoundary(child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: 64,
          right: 64,
          top: 2,
          child: Row(children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: v.isEmpty ? '0' : '${sel + 1}', style: mono(19, c: C.amber, ls: 2)),
              TextSpan(text: ' / ${v.length} · ${tabs[model.tab].name}', style: mono(19, c: C.dim, ls: 2)),
            ])),
            const Spacer(),
            GestureDetector(
              onTap: model.cycleSort,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: 'SẮP XẾP: ', style: mono(19, c: C.dim, ls: 2)),
                  TextSpan(text: sorts[model.sort].name, style: mono(19, c: C.amber, ls: 2)),
                  if (hints) TextSpan(text: '  (LT / Z)', style: mono(19, c: C.dim, ls: 2)),
                ])),
              ),
            ),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 30,
          bottom: 0,
          child: Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) model.move(e.scrollDelta.dy > 0 || e.scrollDelta.dx > 0 ? 1 : -1);
            },
            // everything here moves with transforms only (no relayout, no repaint): smooth on any GPU
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: -(sel - anchor) * step),
              duration: _anim,
              curve: Curves.easeOutCubic,
              builder: (_, x, child) => Transform.translate(offset: Offset(x, 0), child: child),
              child: Stack(clipBehavior: Clip.none, children: [
                for (var i = first; i < last; i++)
                  Positioned(
                    key: ValueKey(v[i].id),
                    left: 64 + i * step,
                    bottom: 6,
                    width: w0,
                    height: w0 * 1.5,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: i > sel ? (w1 - w0) : 0),
                      duration: _anim,
                      curve: Curves.easeOutCubic,
                      builder: (_, dx, child) => Transform.translate(offset: Offset(dx, 0), child: child),
                      child: AnimatedScale(
                        scale: i == sel ? w1 / w0 : 1,
                        alignment: Alignment.bottomLeft,
                        duration: _anim,
                        curve: Curves.easeOutCubic,
                        child: _Card(v[i], i == sel, onTap: () {
                          if (i == model.sel) {
                            _play();
                          } else {
                            model.select(i);
                          }
                        }, onMenu: () {
                          model.select(i);
                          _edit();
                        }),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ])),
    );
  }

  Widget _empty() => Positioned(
        left: 64,
        bottom: 140,
        width: 780,
        child: Text(
          model.query.isNotEmpty
              ? 'Không thấy game nào tên “${model.query}”.'
              : model.tab == 0
                  ? 'Chưa thấy game nào.\nBấm S (hoặc ☰ / nút CÀI ĐẶT) → + THÊM THƯ MỤC để chỉ chỗ mày để game.\nSteam / Epic / GOG / Ubisoft đã cài sẽ tự hiện.'
                  : 'Mục ${tabs[model.tab].name} đang trống.\nChọn game rồi bấm Y / SPACE để ghi nhật ký.',
          style: mono(26, c: C.soft, h: 1.3),
        ),
      );

  Widget _footer() {
    Widget hk(String k, String t, [VoidCallback? onTap]) => GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
            child: Padding(
              padding: const EdgeInsets.only(right: 22),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(color: C.dim, padding: const EdgeInsets.symmetric(horizontal: 5), child: Text(k, style: mono(18, c: C.bg))),
                const SizedBox(width: 6),
                Text(t, style: mono(19, c: C.dim)),
              ]),
            ),
          ),
        );
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: 40,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x000A0503), Color(0xF20A0503)])),
        child: Row(children: [
          hk('←→', 'CHỌN'),
          hk('LB RB  Q E', 'ĐỔI MỤC', () => model.switchTab(1)),
          hk('/', 'TÌM', _openSearch),
          hk('N', 'THÊM GAME', _add),
          hk('☰ S', 'CÀI ĐẶT', _settings),
          hk('RT F11', 'TOÀN MÀN HÌNH', toggleFullscreen),
          hk('ESC×2', 'ẨN XUỐNG KHAY', () => windowManager.hide()),
          const Spacer(),
          Text('TAY CẦM: $_padName', style: mono(19)),
        ]),
      ),
    );
  }

  Widget _searchBox() => Positioned(
        top: 74,
        left: 0,
        right: 0,
        child: Center(
          child: SizedBox(
            width: 540,
            child: Focus(
              onKeyEvent: (n, e) {
                if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
                  _closeSearch(true);
                  return KeyEventResult.handled;
                }
                if (e is KeyDownEvent && (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.arrowDown)) {
                  _closeSearch(false);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                controller: _searchCtl,
                focusNode: _searchFocus,
                onChanged: model.setQuery,
                style: mono(26, c: C.hot),
                cursorColor: C.amber,
                decoration: pixInput('gõ tên game… (ESC để thoát)', fill: const Color(0xF20A0503), thick: true),
              ),
            ),
          ),
        ),
      );

  Widget _launchOverlay() => Positioned.fill(
        child: ColoredBox(
          color: const Color(0xE60A0503),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('ĐANG KHỞI ĐỘNG', style: mono(18, c: C.dim, ls: 3)),
            const SizedBox(height: 14),
            Text(_launching,
                textAlign: TextAlign.center, style: head(54, c: C.cream, shadows: const [Shadow(color: Color(0xCCFF8A1E), blurRadius: 24)])),
            const SizedBox(height: 18),
            Container(
              width: 440,
              height: 16,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(border: Border.all(color: C.amber, width: 2)),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 1600),
                builder: (_, t, __) => Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(widthFactor: (t * 24).floor() / 24, child: const ColoredBox(color: C.amber)),
                ),
              ),
            ),
          ]),
        ),
      );

  Widget _bootScreen() => Positioned.fill(
        child: ColoredBox(
          color: C.bg,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(90, 90, 90, 40),
            child: Align(
              alignment: Alignment.topLeft,
              child: Text('${_bootLines.join('\n')} ▮', style: mono(25, c: C.amber, h: 1.25).copyWith(shadows: glow)),
            ),
          ),
        ),
      );

  Widget _toast() => Positioned(
        top: 76,
        left: 0,
        right: 0,
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 1100),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
                color: model.toastErr ? C.brand : C.amber, boxShadow: const [BoxShadow(color: Color(0x80FF8A1E), blurRadius: 24)]),
            child: Text(model.toastText, style: mono(22, c: model.toastErr ? C.cream : C.bg)),
          ),
        ),
      );
}

// ------------------------------------------------------------ pieces
class _HoverBox extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final Color hover;
  const _HoverBox({required this.child, required this.onTap, required this.hover});
  @override
  State<_HoverBox> createState() => _HoverBoxState();
}

class _HoverBoxState extends State<_HoverBox> {
  bool _h = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _h = true),
        onExit: (_) => setState(() => _h = false),
        child: GestureDetector(onTap: widget.onTap, child: ColoredBox(color: _h ? widget.hover : Colors.transparent, child: widget.child)),
      );
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();
  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Opacity(
          opacity: _c.value < .5 ? 1 : 0,
          child: Container(
            width: 10,
            height: 10,
            margin: const EdgeInsets.only(right: 8, bottom: 14),
            decoration: const BoxDecoration(color: Color(0xFFFF3D1F), shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0xFFFF3D1F), blurRadius: 8)]),
          ),
        ),
      );
}

class _HeroImage extends StatefulWidget {
  final Game g;
  const _HeroImage(this.g);
  @override
  State<_HeroImage> createState() => _HeroImageState();
}

class _HeroImageState extends State<_HeroImage> {
  @override
  Widget build(BuildContext context) {
    // a 32px-wide decode stretched to full screen is a free, smooth blur
    final blurred = ArtImage(widget.g, 'cover', cacheWidth: 32, quality: FilterQuality.medium);
    return SizedBox.expand(child: ArtImage(widget.g, 'hero', align: Alignment.topCenter, cacheWidth: 2560, placeholder: blurred));
  }
}

class _Logo extends StatefulWidget {
  final Game g;
  const _Logo(this.g);
  @override
  State<_Logo> createState() => _LogoState();
}

class _LogoState extends State<_Logo> {
  @override
  Widget build(BuildContext context) {
    final title = Text(widget.g.name,
        style: head(56, c: C.cream, shadows: const [Shadow(color: Color(0x73FF8A1E), blurRadius: 18), Shadow(color: Colors.black, offset: Offset(0, 2))]),
        maxLines: 2,
        overflow: TextOverflow.ellipsis);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 190, minHeight: 60),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: ArtImage(widget.g, 'logo',
            key: ValueKey('logo-${widget.g.id}-${Art.version[widget.g.id] ?? 0}'), fit: BoxFit.contain, align: Alignment.bottomLeft, placeholder: title),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Game g;
  final bool sel;
  final VoidCallback onTap, onMenu;
  const _Card(this.g, this.sel, {required this.onTap, required this.onMenu});

  @override
  Widget build(BuildContext context) {
    Widget stamp(String t, Color c) => Center(
          child: Transform.rotate(
            angle: -.21,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: const Color(0xB30A0503), border: Border.all(color: c, width: 2)),
              child: Text(t, style: head(17, c: c)),
            ),
          ),
        );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        onSecondaryTap: onMenu,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF120803),
                border: Border.all(color: sel ? C.amber : C.faint, width: sel ? 2 : 1),
                boxShadow: sel ? const [BoxShadow(color: Color(0x8CFF8A1E), blurRadius: 26)] : null,
              ),
              child: RepaintBoundary(
                child: ClipRect(
                child: Stack(fit: StackFit.expand, children: [
                  PhCover(g.name, srcName[g.source] ?? ''),
                  amberTint(ArtImage(g, 'cover', cacheWidth: 420), !sel),
                  if (g.status == 'beaten') stamp('PHÁ ĐẢO', C.yel),
                  if (g.status == 'dropped') stamp('R.I.P', C.soft),
                  if (g.status == 'paused') stamp('TẠM GÁC', const Color(0xFF9AD0FF)),
                  if (g.fav)
                    const Positioned(
                        top: 4, right: 8, child: Text('★', style: TextStyle(color: C.yel, fontSize: 20, shadows: [Shadow(blurRadius: 6)]))),
                  if (g.hidden) const ColoredBox(color: Color(0xA60A0503)),
                ]),
              )),
            ),
          ),
          if (sel) ...[
            const Positioned(left: -12, top: -12, child: _Corner(top: true)),
            const Positioned(right: -12, bottom: -12, child: _Corner(top: false)),
          ],
        ]),
      ),
    );
  }
}

class _Corner extends StatelessWidget {
  final bool top;
  const _Corner({required this.top});
  @override
  Widget build(BuildContext context) => Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          border: top
              ? const Border(top: BorderSide(color: C.brand, width: 3), left: BorderSide(color: C.brand, width: 3))
              : const Border(bottom: BorderSide(color: C.brand, width: 3), right: BorderSide(color: C.brand, width: 3)),
        ),
      );
}
