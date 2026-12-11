import 'dart:async';

import 'package:flutter/foundation.dart';

import 'art.dart';
import 'data.dart';
import 'scanner.dart';
import 'win.dart';

const srcName = {'steam': 'STEAM', 'epic': 'EPIC', 'gog': 'GOG', 'ubisoft': 'UBISOFT', 'folder': 'THƯ MỤC', 'manual': 'TỰ THÊM'};
const stName = {'playing': 'ĐANG CHƠI', 'backlog': 'CHỜ CHƠI', 'paused': 'TẠM GÁC', 'beaten': 'PHÁ ĐẢO', 'dropped': 'BỎ CUỘC'};

class LTab {
  final String key, name;
  final bool Function(Game) f;
  const LTab(this.key, this.name, this.f);
}

final tabs = <LTab>[
  LTab('all', 'TẤT CẢ', (g) => !g.hidden),
  LTab('recent', 'GẦN ĐÂY', (g) => !g.hidden && g.last > 0),
  LTab('fav', 'YÊU THÍCH', (g) => !g.hidden && g.fav),
  LTab('playing', 'ĐANG CHƠI', (g) => !g.hidden && g.status == 'playing'),
  LTab('backlog', 'CHỜ CHƠI', (g) => !g.hidden && g.status == 'backlog'),
  LTab('paused', 'TẠM GÁC', (g) => !g.hidden && g.status == 'paused'),
  LTab('beaten', 'PHÁ ĐẢO', (g) => !g.hidden && g.status == 'beaten'),
  LTab('dropped', 'BỎ CUỘC', (g) => !g.hidden && g.status == 'dropped'),
  LTab('hidden', 'ĐÃ ẨN', (g) => g.hidden),
];

int _byName(Game a, Game b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());

class Sort {
  final String name;
  final int Function(Game, Game) f;
  const Sort(this.name, this.f);
}

final sorts = <Sort>[
  const Sort('A → Z', _byName),
  Sort('MỚI CHƠI', (a, b) => b.last != a.last ? b.last.compareTo(a.last) : _byName(a, b)),
  Sort('CHƠI NHIỀU', (a, b) => b.count != a.count ? b.count.compareTo(a.count) : b.last.compareTo(a.last)),
  Sort('ĐIỂM CAO', (a, b) => b.rating != a.rating ? b.rating.compareTo(a.rating) : _byName(a, b)),
];

class AppModel extends ChangeNotifier {
  List<Game> games = [];
  List<Game> view = [];
  int tab = 0, sort = 0, sel = 0;
  String query = '';
  bool loaded = false;
  final Map<String, Info> info = {};
  String toastText = '';
  bool toastErr = false;
  Timer? _toastT;

  Game? get cur => view.isEmpty ? null : view[sel.clamp(0, view.length - 1)];

  void scan() {
    final keep = cur?.id;
    games = scanAll();
    loaded = true;
    refresh(keepId: keep);
  }

  List<int> visibleTabs() => [for (var i = 0; i < tabs.length; i++) if (i <= 2 || i == tab || games.any(tabs[i].f)) i];
  int tabCount(int i) => games.where(tabs[i].f).length;

  void refresh({String? keepId}) {
    if (tab >= tabs.length) tab = 0;
    final q = norm(query);
    view = games.where(tabs[tab].f).where((g) => q.isEmpty || norm(g.name).contains(q)).toList()..sort(sorts[sort].f);
    final i = keepId == null ? -1 : view.indexWhere((g) => g.id == keepId);
    sel = i >= 0 ? i : sel.clamp(0, view.isEmpty ? 0 : view.length - 1);
    notifyListeners();
    _loadInfo();
  }

  void select(int i) {
    if (view.isEmpty) return;
    final n = i.clamp(0, view.length - 1);
    if (n == sel) return;
    sel = n;
    Sfx.play('nav');
    final g = view[n];
    if (!info.containsKey(g.id)) {
      final d = cachedInfo(g); // details we already know show up in the same frame
      if (d != null) {
        d.at = DateTime(2000);
        info[g.id] = d;
      }
    }
    notifyListeners();
    _infoT?.cancel();
    _infoT = Timer(const Duration(milliseconds: 220), _loadInfo);
  }

  void move(int d) => select(sel + d);

  void switchTab(int d) {
    final v = visibleTabs();
    var p = v.indexOf(tab);
    if (p < 0) p = 0;
    tab = v[(p + d) % v.length];
    sel = 0;
    query = '';
    Sfx.play('tab');
    refresh();
  }

  void setTab(int i) {
    tab = i;
    sel = 0;
    Sfx.play('tab');
    refresh();
  }

  void cycleSort() {
    sort = (sort + 1) % sorts.length;
    Sfx.play('tab');
    refresh(keepId: cur?.id);
    toast('Sắp xếp: ${sorts[sort].name}');
  }

  void setQuery(String q) {
    query = q;
    sel = 0;
    refresh();
  }

  Timer? _infoT;
  Future<void> _loadInfo([bool force = false]) async {
    final g = cur;
    if (g == null) return;
    final c = info[g.id];
    if (!force && c != null && DateTime.now().difference(c.at).inSeconds < 60) return;
    if (c == null) {
      final d = cachedInfo(g); // show what we already know right away
      if (d != null) {
        d.at = DateTime(2000);
        info[g.id] = d;
        notifyListeners();
      }
    }
    final i = await getInfo(g);
    info[g.id] = i;
    notifyListeners();
  }

  void refreshInfo() => _loadInfo(true);

  void toast(String t, {bool err = false}) {
    toastText = t;
    toastErr = err;
    notifyListeners();
    _toastT?.cancel();
    _toastT = Timer(Duration(milliseconds: err ? 4200 : 2600), () {
      toastText = '';
      notifyListeners();
    });
  }

  // ------------------------------------------------------------ actions
  String? launch(Game g) {
    if (!g.canPlay) return 'Game này chỉ có trong nhật ký. Bấm Y → ĐỔI FILE CHẠY để chọn file .exe';
    final err = shellOpen(g.target, g.source == 'steam' ? '' : g.dir);
    if (err != null) return err;
    Store.st.last[g.id] = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    Store.st.count[g.id] = (Store.st.count[g.id] ?? 0) + 1;
    final j = Store.st.journal.putIfAbsent(g.id, () => JEntry());
    if (j.status.isEmpty || j.status == 'backlog') j.status = 'playing';
    Store.saveState();
    notifyListeners();
    return null;
  }

  void saveJournal(Game g, JEntry j) {
    if (j.status == 'beaten' && j.beaten.isEmpty) {
      final d = DateTime.now();
      j.beaten = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }
    Store.st.journal[g.id] = j;
    Store.saveState();
    refresh(keepId: g.id);
  }

  void rename(Game g, String name) {
    final n = name.trim();
    if (n.isEmpty) {
      Store.cfg.names.remove(g.id);
    } else {
      Store.cfg.names[g.id] = n;
      g.name = n;
    }
    for (final m in Store.cfg.manual) {
      if (m.id == g.id && n.isNotEmpty) m.name = n;
    }
    Store.saveCfg();
    if (g.source != 'steam') {
      Store.st.match.remove(g.id);
      Store.saveState();
      Art.clear(g.id);
      info.remove(g.id);
      forgetInfo(g.id);
    }
    scan();
  }

  void toggleFav(Game g) {
    final j = Store.st.journal.putIfAbsent(g.id, () => JEntry());
    j.fav = !j.fav;
    Store.saveState();
    Sfx.play(j.fav ? 'ok' : 'back');
    if (tabs[tab].key == 'fav') {
      refresh(keepId: g.id);
    } else {
      notifyListeners();
    }
  }

  void toggleHidden(Game g) {
    if (Store.cfg.hidden.contains(g.id)) {
      Store.cfg.hidden.remove(g.id);
    } else {
      Store.cfg.hidden.add(g.id);
    }
    Store.saveCfg();
    refresh(keepId: g.id);
  }

  void setTarget(Game g, String path) {
    if (g.source == 'manual') {
      for (final m in Store.cfg.manual) {
        if (m.id == g.id) m.target = path;
      }
      Store.saveCfg();
    } else if (g.source == 'folder') {
      Store.st.exe[g.dir] = path;
      Store.saveState();
    }
    scan();
  }

  String addGame(String name, String target) {
    final id = 'man-${hashId(name + target + DateTime.now().toIso8601String())}';
    Store.cfg.manual.add(ManualGame(id, name, target));
    Store.saveCfg();
    tab = 0;
    scan();
    final i = view.indexWhere((g) => g.id == id);
    if (i >= 0) sel = i;
    notifyListeners();
    return id;
  }

  void removeManual(Game g) {
    Store.cfg.manual.removeWhere((m) => m.id == g.id);
    Store.st.journal.remove(g.id);
    Store.saveCfg();
    Store.saveState();
    Art.clear(g.id);
    scan();
  }

  void resetArt(Game g) {
    if (g.source != 'steam') {
      Store.st.match.remove(g.id);
      Store.saveState();
    }
    Art.clear(g.id);
    info.remove(g.id);
    forgetInfo(g.id);
    notifyListeners();
    _loadInfo(true);
  }

  void artChanged() => notifyListeners();
}
