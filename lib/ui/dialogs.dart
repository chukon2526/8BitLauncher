import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../art.dart';
import '../data.dart';
import '../shell.dart';
import '../win.dart';
import 'home.dart';
import 'theme.dart';

Future<void> showPix(BuildContext context, String title, WidgetBuilder body, {double width = 820}) async {
  modalOpen++;
  Sfx.play('tab');
  try {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'close',
      barrierColor: const Color(0xCC050201),
      transitionDuration: const Duration(milliseconds: 140),
      pageBuilder: (ctx, a, b) => Center(
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            width: width,
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .88, maxWidth: MediaQuery.of(ctx).size.width * .94),
            decoration: BoxDecoration(
              color: C.panel,
              border: Border.all(color: C.amber, width: 2),
              boxShadow: const [BoxShadow(color: Color(0x40FF8A1E), blurRadius: 50)],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                color: C.amber,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                child: Row(children: [
                  Expanded(child: Text(title, style: head(23, c: C.bg))),
                  if (Store.cfg.showHints) Text('Ⓑ / ESC ĐÓNG   ', style: mono(18, c: const Color(0xB30A0503))),
                  GestureDetector(
                    onTap: () => Navigator.of(ctx).pop(),
                    child: const MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Text('✕', style: TextStyle(fontFamily: 'JBM', fontSize: 18, color: C.bg)))),
                  ),
                ]),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                  child: FocusTraversalGroup(policy: ReadingOrderTraversalPolicy(), child: body(ctx)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  } finally {
    modalOpen--;
    Sfx.play('back');
  }
}

Widget lbl(String t) => Padding(padding: const EdgeInsets.only(bottom: 6, top: 4), child: Text(t, style: mono(17, c: C.dim, ls: 3)));
Widget para(String t, {Color c = C.desc, double s = 20}) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(t, style: mono(s, c: c, h: 1.2)));
const gap = SizedBox(height: 16);

TextField pixField(TextEditingController c, String hint, {int lines = 1, FocusNode? focus}) => TextField(
      controller: c,
      focusNode: focus,
      maxLines: lines,
      minLines: lines,
      style: mono(21, c: C.hot),
      cursorColor: C.amber,
      decoration: pixInput(hint),
    );

String _today() {
  final d = DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

// ================================================================== journal / edit card
Future<void> showEditDialog(BuildContext context, Game g) => showPix(context, 'NHẬT KÝ GAME', (ctx) => _EditBody(g));

class _EditBody extends StatefulWidget {
  final Game g;
  const _EditBody(this.g);
  @override
  State<_EditBody> createState() => _EditBodyState();
}

class _EditBodyState extends State<_EditBody> {
  late final JEntry j = (widget.g.j ?? JEntry()).copy();
  late final _name = TextEditingController(text: widget.g.name);
  late final _note = TextEditingController(text: j.note);
  late final _date = TextEditingController(text: j.beaten);

  void _save() {
    final g = widget.g;
    j.note = _note.text.trim();
    j.beaten = _date.text.trim();
    model.saveJournal(g, j);
    final n = _name.text.trim();
    Navigator.of(context).pop();
    Sfx.play('ok');
    if (n.isNotEmpty && n != g.name) {
      model.rename(g, n);
      model.toast('Đã đổi tên, đang tìm lại ảnh…');
    } else {
      model.toast('Đã lưu nhật ký');
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final opts = <MapEntry<String, String>>[const MapEntry('', 'CHƯA XẾP'), ...stName.entries];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      lbl('TÊN GAME'),
      pixField(_name, 'tên game'),
      Text('Sửa đúng tên thì launcher tìm lại được ảnh + thông tin.', style: mono(17, c: C.dim)),
      gap,
      lbl('TRẠNG THÁI'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in opts)
          PixBtn(
              autofocus: o.key == j.status,
              on: j.status == o.key,
              onTap: () => setState(() {
                    j.status = o.key;
                    if (o.key == 'beaten' && _date.text.isEmpty) _date.text = _today();
                    Sfx.play('nav');
                  }),
              child: Text(o.value)),
      ]),
      gap,
      lbl('ĐIỂM CỦA MÀY'),
      Row(children: [
        for (var i = 1; i <= 5; i++)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: PixBtn(
              border: Colors.transparent,
              pad: const EdgeInsets.symmetric(horizontal: 4),
              onTap: () => setState(() {
                j.rating = i;
                Sfx.play('nav');
              }),
              child: Text('★', style: TextStyle(fontSize: 32, color: i <= j.rating ? C.yel : C.faint, height: 1.1)),
            ),
          ),
        const SizedBox(width: 8),
        PixBtn(onTap: () => setState(() => j.rating = 0), child: Text('XOÁ ĐIỂM', style: mono(20, c: C.dim))),
      ]),
      gap,
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        PixBtn(on: j.fav, onTap: () => setState(() => j.fav = !j.fav), child: Text('${j.fav ? '★' : '☆'} YÊU THÍCH')),
        const SizedBox(width: 10),
        Text('NGÀY PHÁ ĐẢO', style: mono(17, c: C.dim, ls: 3)),
        SizedBox(width: 170, child: pixField(_date, 'yyyy-mm-dd')),
        PixBtn(onTap: () => setState(() => _date.text = _today()), child: const Text('HÔM NAY')),
        PixBtn(onTap: () => setState(() => _date.text = ''), child: Text('XOÁ', style: mono(20, c: C.dim))),
      ]),
      gap,
      lbl('GHI CHÚ'),
      pixField(_note, 'Đánh giá ngắn, đang kẹt ở đâu, nhớ gì về game…', lines: 3),
      gap,
      lbl('KHÁC'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (g.dir.isNotEmpty) PixBtn(onTap: () => shellOpen(g.dir), child: const Text('MỞ THƯ MỤC GAME')),
        PixBtn(
            onTap: () {
              model.toggleHidden(g);
              Navigator.of(context).pop();
              model.toast(g.hidden ? 'Đã ẩn. Xem lại trong mục ĐÃ ẨN' : 'Đã hiện lại');
            },
            child: Text(g.hidden ? 'HIỆN LẠI GAME' : 'ẨN GAME NÀY')),
        if (g.source == 'folder' || g.source == 'manual')
          PixBtn(
              onTap: () async {
                final f = await openFile(acceptedTypeGroups: [
                  const XTypeGroup(label: 'Game (.exe, shortcut)', extensions: ['exe', 'lnk', 'url'])
                ]);
                if (f == null) return;
                model.setTarget(g, f.path);
                if (context.mounted) Navigator.of(context).pop();
                model.toast('Đã đổi file chạy');
              },
              child: const Text('ĐỔI FILE CHẠY…')),
        if (g.source == 'manual')
          PixBtn(
              onTap: () {
                model.removeManual(g);
                Navigator.of(context).pop();
                model.toast('Đã xoá ${g.name}');
              },
              child: const Text('XOÁ KHỎI LAUNCHER')),
      ]),
      const SizedBox(height: 18),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        PixBtn(onTap: () => Navigator.of(context).pop(), child: const Text('HUỶ')),
        const SizedBox(width: 8),
        PixBtn(main: true, onTap: _save, pad: const EdgeInsets.symmetric(horizontal: 26, vertical: 3), child: Text('LƯU', style: head(20, c: C.bg))),
      ]),
    ]);
  }
}

// ================================================================== art picker
const kindName = {'cover': 'BÌA', 'hero': 'NỀN RỘNG', 'logo': 'LOGO'};

Future<void> showArtDialog(BuildContext context, Game g) => showPix(context, 'ĐỔI ẢNH', (ctx) => _ArtBody(g), width: 1060);

class _ArtBody extends StatefulWidget {
  final Game g;
  const _ArtBody(this.g);
  @override
  State<_ArtBody> createState() => _ArtBodyState();
}

class _ArtBodyState extends State<_ArtBody> {
  String kind = 'cover';
  Future<List<ArtOpt>>? opts;
  final _url = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => opts = Art.options(widget.g, kind);

  Future<void> _done(String? err) async {
    if (err != null) {
      model.toast(err, err: true);
      return;
    }
    model.artChanged();
    if (mounted) Navigator.of(context).pop();
    Sfx.play('ok');
    model.toast('Đã đổi ảnh ${kindName[kind]!.toLowerCase()}');
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final ratio = kind == 'hero' ? 3.1 : kind == 'logo' ? 2.0 : 2 / 3;
    final w = kind == 'hero' ? 300.0 : kind == 'logo' ? 220.0 : 140.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final k in kindName.keys)
          PixBtn(
              autofocus: k == kind,
              on: k == kind,
              onTap: () => setState(() {
                    kind = k;
                    _load();
                  }),
              child: Text(kindName[k]!)),
        const SizedBox(width: 10),
        Text(g.name, style: mono(21, c: C.soft)),
      ]),
      gap,
      if (Store.cfg.sgdbKey.isEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(border: Border.all(color: C.brand)),
          child: para('Chưa có key SteamGridDB nên chỉ có ảnh từ Steam / Wikipedia. Thêm key miễn phí trong CÀI ĐẶT (nút ☰ / S) để có cả chục ảnh mỗi game.'),
        ),
      FutureBuilder<List<ArtOpt>>(
        future: opts,
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) return para('Đang tìm ảnh…');
          final o = snap.data ?? [];
          if (o.isEmpty) return para('Không tìm được ảnh nào. Thử sửa tên game cho đúng (Y → TÊN GAME), dán link ảnh, hoặc lấy ảnh từ máy.');
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final x in o)
              PixBtn(
                pad: EdgeInsets.zero,
                border: C.faint,
                onTap: () async {
                  model.toast('Đang tải ảnh…');
                  _done(await Art.setFromUrl(g, kind, x.url));
                },
                child: SizedBox(
                  width: w,
                  height: w / ratio,
                  child: Stack(fit: StackFit.expand, children: [
                    Image.network(x.thumb,
                        fit: kind == 'logo' ? BoxFit.contain : BoxFit.cover,
                        headers: const {'User-Agent': '8BitLauncher/1.0 (personal game launcher; Windows)'},
                        errorBuilder: (_, __, ___) => Center(child: Text('lỗi ảnh', style: mono(16, c: C.dim)))),
                    Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                            color: const Color(0xD90A0503),
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: Text(x.src, style: mono(15, c: C.dim)))),
                  ]),
                ),
              ),
          ]);
        },
      ),
      gap,
      Row(children: [
        PixBtn(
            onTap: () async {
              final f = await openFile(acceptedTypeGroups: [
                const XTypeGroup(label: 'Ảnh', extensions: ['jpg', 'jpeg', 'png', 'webp'])
              ]);
              if (f != null) _done(Art.setFromFile(g, kind, f.path));
            },
            child: const Text('ẢNH TỪ MÁY')),
        const SizedBox(width: 8),
        Expanded(child: pixField(_url, 'hoặc dán link ảnh (https://…)')),
        const SizedBox(width: 8),
        PixBtn(
            onTap: () async {
              final u = _url.text.trim();
              if (u.isEmpty) return;
              model.toast('Đang tải ảnh…');
              _done(await Art.setFromUrl(g, kind, u));
            },
            child: const Text('DÙNG LINK')),
        const SizedBox(width: 8),
        PixBtn(
            onTap: () {
              model.resetArt(g);
              Navigator.of(context).pop();
              model.toast('Đang tự tìm lại ảnh…');
            },
            child: const Text('TỰ TÌM LẠI')),
      ]),
    ]);
  }
}

// ================================================================== add a game
Future<void> showAddDialog(BuildContext context) => showPix(context, 'THÊM GAME', (ctx) => const _AddBody(), width: 660);

class _AddBody extends StatefulWidget {
  const _AddBody();
  @override
  State<_AddBody> createState() => _AddBodyState();
}

class _AddBodyState extends State<_AddBody> {
  final _name = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      para('Chọn file chạy game (.exe hoặc shortcut). Tên game tự lấy từ thư mục, sửa sau được.'),
      const SizedBox(height: 8),
      PixBtn(
          autofocus: true,
          main: true,
          onTap: () async {
            final f = await openFile(acceptedTypeGroups: [
              const XTypeGroup(label: 'Game (.exe, shortcut)', extensions: ['exe', 'lnk', 'url'])
            ]);
            if (f == null) return;
            final parts = f.path.split('\\');
            final file = parts.last;
            final stem = file.contains('.') ? file.substring(0, file.lastIndexOf('.')) : file;
            final name = file.toLowerCase().endsWith('.exe') && parts.length > 1 ? parts[parts.length - 2] : stem;
            model.addGame(cleanNameUi(name), f.path);
            if (context.mounted) Navigator.of(context).pop();
            model.toast('Đã thêm $name');
          },
          child: Text('CHỌN FILE .EXE…', style: head(20, c: C.bg))),
      gap,
      para('Hoặc chỉ thêm tên vào nhật ký (game đã chơi ở máy khác, console, game sắp chơi…):'),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: pixField(_name, 'tên game')),
        const SizedBox(width: 8),
        PixBtn(
            onTap: () {
              final n = _name.text.trim();
              if (n.isEmpty) return;
              model.addGame(n, '');
              Navigator.of(context).pop();
              model.toast('Đã thêm $n vào nhật ký');
            },
            child: const Text('THÊM VÀO NHẬT KÝ')),
      ]),
    ]);
  }
}

// ================================================================== settings
Future<void> showSettingsDialog(BuildContext context) => showPix(context, 'CÀI ĐẶT', (ctx) => const _SettingsBody());

class _SettingsBody extends StatefulWidget {
  const _SettingsBody();
  @override
  State<_SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<_SettingsBody> {
  final _key = TextEditingController();
  bool _auto = autostartOn();

  Widget _toggle(String name, bool on, VoidCallback flip) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: PixBtn(
          border: C.faint,
          onTap: () => setState(() {
            flip();
            Store.saveCfg();
            Sfx.play('nav');
          }),
          child: Row(children: [
            Expanded(child: Text(name, style: mono(21, c: C.soft))),
            Container(
                color: on ? C.amber : Colors.transparent,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(on ? 'BẬT' : 'TẮT', style: mono(21, c: on ? C.bg : C.dim))),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cfg = Store.cfg;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      lbl('THƯ MỤC GAME'),
      para('Steam, Epic, GOG, Ubisoft tự nhận. Game để chỗ khác thì thêm thư mục: mỗi thư mục con là một game.'),
      for (final f in cfg.folders)
        Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(border: Border.all(color: C.faint)),
          child: Row(children: [
            Expanded(child: Text(f, style: mono(20, c: C.hot), overflow: TextOverflow.ellipsis)),
            PixBtn(
                onTap: () => setState(() {
                      cfg.folders.remove(f);
                      Store.saveCfg();
                      model.scan();
                      model.toast('Đã bỏ thư mục');
                    }),
                child: Text('XOÁ', style: mono(19, c: C.dim))),
          ]),
        ),
      if (cfg.folders.isEmpty) para('Chưa thêm thư mục nào.', c: C.dim),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        PixBtn(
            autofocus: true,
            onTap: () async {
              final p = await getDirectoryPath(confirmButtonText: 'Chọn thư mục này');
              if (p == null) return;
              setState(() {
                if (!cfg.folders.contains(p)) cfg.folders.add(p);
                cfg.folders.sort();
              });
              Store.saveCfg();
              model.scan();
              model.toast('Đã thêm $p');
            },
            child: const Text('+ THÊM THƯ MỤC')),
        PixBtn(
            onTap: () {
              Navigator.of(context).pop();
              showAddDialog(context);
            },
            child: const Text('+ THÊM 1 GAME')),
        PixBtn(
            onTap: () {
              model.scan();
              model.toast('Xong: ${model.games.length} game');
            },
            child: const Text('QUÉT LẠI')),
      ]),
      gap,
      lbl('NGUỒN ẢNH'),
      para('Không cần key: Steam (bìa, nền rộng, logo) → Wikipedia (bìa hộp game). Muốn đủ ảnh cho game ngoài Steam thì thêm key SteamGridDB (miễn phí):'),
      para('1. Mở steamgriddb.com/profile/preferences/api (bấm nút bên dưới), đăng nhập bằng Steam.\n2. Bấm Generate API Key, copy key.\n3. Dán vào ô dưới, bấm LƯU.'),
      const SizedBox(height: 6),
      Row(children: [
        PixBtn(onTap: () => shellOpen('https://www.steamgriddb.com/profile/preferences/api'), child: const Text('MỞ TRANG LẤY KEY')),
        const SizedBox(width: 8),
        Expanded(child: pixField(_key, 'dán API key SteamGridDB')),
        const SizedBox(width: 8),
        PixBtn(
            onTap: () {
              cfg.sgdbKey = _key.text.trim();
              Store.saveCfg();
              Art.forgetMisses();
              _key.clear();
              setState(() {});
              model.artChanged();
              model.toast(cfg.sgdbKey.isEmpty ? 'Đã xoá key' : 'Đã lưu key. Game thiếu ảnh sẽ được tìm lại.');
            },
            child: const Text('LƯU')),
      ]),
      const SizedBox(height: 4),
      Text(cfg.sgdbKey.isNotEmpty ? '✓ ĐÃ CÓ KEY SteamGridDB' : 'CHƯA CÓ KEY', style: mono(20, c: cfg.sgdbKey.isNotEmpty ? C.hot : C.dim)),
      gap,
      lbl('CHẾ ĐỘ CONSOLE'),
      _toggle('MỞ LÊN LÀ TOÀN MÀN HÌNH', cfg.fullscreen, () => cfg.fullscreen = !cfg.fullscreen),
      _toggle('THU NHỎ LAUNCHER KHI VÀO GAME', cfg.minimizeOnLaunch, () => cfg.minimizeOnLaunch = !cfg.minimizeOnLaunch),
      _toggle('KHỞI ĐỘNG CÙNG WINDOWS (CHẠY NGẦM)', _auto, () {
        _auto = !_auto;
        setAutostart(_auto);
      }),
      _toggle('HIỆN GỢI Ý PHÍM / NÚT TAY CẦM', cfg.showHints, () {
        cfg.showHints = !cfg.showHints;
        model.artChanged();
      }),
      _toggle('TẮT ÂM THANH LAUNCHER', cfg.mute, () {
        cfg.mute = !cfg.mute;
        Sfx.mute = cfg.mute;
      }),
      para('Đóng cửa sổ (✕) thì launcher vẫn chạy ngầm ở khay hệ thống. Giữ nút Xbox trên tay cầm ~1 giây để mở lại.', c: C.dim, s: 18),
      gap,
      lbl('TAY CẦM'),
      Table(columnWidths: const {0: IntrinsicColumnWidth(), 2: IntrinsicColumnWidth()}, children: [
        for (final r in const [
          ['Ⓐ', 'Chơi', 'Ⓑ', 'Đóng bảng / quay lại'],
          ['Ⓨ', 'Nhật ký / sửa card', 'Ⓧ', 'Đổi ảnh'],
          ['LB RB', 'Đổi mục', 'LT', 'Đổi cách sắp xếp'],
          ['RT', 'Toàn màn hình', '☰ Start', 'Cài đặt'],
          ['⧉ View', 'Yêu thích / bỏ yêu thích', 'Xbox (giữ)', 'Mở launcher'],
        ])
          TableRow(children: [
            Padding(padding: const EdgeInsets.only(right: 12), child: Text(r[0], style: mono(19))),
            Text(r[1], style: mono(19, c: C.soft)),
            Padding(padding: const EdgeInsets.only(right: 12), child: Text(r[2], style: mono(19))),
            Text(r[3], style: mono(19, c: C.soft)),
          ]),
      ]),
      gap,
      lbl('KHÁC'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        PixBtn(
            onTap: () {
              for (final g in model.games) {
                Art.clear(g.id);
                if (g.source != 'steam') Store.st.match.remove(g.id);
              }
              Store.saveState();
              Navigator.of(context).pop();
              model.artChanged();
              model.toast('Đã xoá cache, đang tải lại ảnh…');
            },
            child: const Text('XOÁ CACHE ẢNH')),
        PixBtn(onTap: () => shellOpen(Store.dir), child: const Text('MỞ THƯ MỤC DỮ LIỆU')),
        PixBtn(onTap: quitApp, child: const Text('TẮT HẲN LAUNCHER')),
      ]),
      const SizedBox(height: 18),
      Align(
          alignment: Alignment.centerRight,
          child: PixBtn(main: true, onTap: () => Navigator.of(context).pop(), child: Text('XONG', style: head(20, c: C.bg)))),
    ]);
  }
}

String cleanNameUi(String s) => s.replaceAll(RegExp(r'[._]+'), ' ').trim();
