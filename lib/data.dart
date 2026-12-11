import 'dart:convert';
import 'dart:io';

/// Same files and format as the earlier Entertain System launcher,
/// so journal / covers / settings carry over: %LOCALAPPDATA%\EntertainLauncher

class JEntry {
  String status; // playing backlog paused beaten dropped ''
  int rating;
  String note;
  String beaten; // yyyy-mm-dd
  bool fav;
  JEntry({this.status = '', this.rating = 0, this.note = '', this.beaten = '', this.fav = false});

  factory JEntry.fromJson(dynamic m) {
    if (m is! Map) return JEntry();
    return JEntry(
      status: '${m['status'] ?? ''}',
      rating: (m['rating'] is num) ? (m['rating'] as num).toInt() : 0,
      note: '${m['note'] ?? ''}',
      beaten: '${m['beaten'] ?? ''}',
      fav: m['fav'] == true,
    );
  }
  Map<String, dynamic> toJson() => {'status': status, 'rating': rating, 'note': note, 'beaten': beaten, 'fav': fav};
  JEntry copy() => JEntry.fromJson(toJson());
}

class ManualGame {
  String id, name, target;
  ManualGame(this.id, this.name, this.target);
  factory ManualGame.fromJson(dynamic m) => ManualGame('${m['id'] ?? ''}', '${m['name'] ?? ''}', '${m['target'] ?? ''}');
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'target': target};
}

List<String> _strList(dynamic v) => v is List ? v.map((e) => '$e').toList() : <String>[];
Map<String, String> _strMap(dynamic v) => v is Map ? v.map((k, val) => MapEntry('$k', '$val')) : <String, String>{};
Map<String, int> _intMap(dynamic v) =>
    v is Map ? v.map((k, val) => MapEntry('$k', val is num ? val.toInt() : int.tryParse('$val') ?? 0)) : <String, int>{};

class Config {
  List<String> folders = [];
  List<String> hidden = [];
  Map<String, String> names = {};
  String sgdbKey = '';
  bool fullscreen = false;
  bool minimizeOnLaunch = false;
  bool mute = false;
  bool showHints = false;
  List<ManualGame> manual = [];

  Config();
  factory Config.fromJson(Map<String, dynamic> m) {
    final c = Config();
    c.folders = _strList(m['folders']);
    c.hidden = _strList(m['hidden']);
    c.names = _strMap(m['names']);
    c.sgdbKey = '${m['sgdbKey'] ?? ''}';
    c.fullscreen = m['fullscreen'] == true;
    c.minimizeOnLaunch = m['minimizeOnLaunch'] == true;
    c.mute = m['mute'] == true;
    c.showHints = m['showHints'] == true;
    c.manual = (m['manual'] is List) ? (m['manual'] as List).map(ManualGame.fromJson).toList() : [];
    return c;
  }
  Map<String, dynamic> toJson() => {
        'folders': folders,
        'hidden': hidden,
        'names': names,
        'sgdbKey': sgdbKey,
        'fullscreen': fullscreen,
        'minimizeOnLaunch': minimizeOnLaunch,
        'mute': mute,
        'showHints': showHints,
        'manual': manual.map((e) => e.toJson()).toList(),
      };
}

class AppState {
  Map<String, int> match = {}; // game id -> steam appid (0 = none)
  Map<String, int> last = {}; // game id -> unix seconds
  Map<String, int> count = {};
  Map<String, String> exe = {}; // game folder -> chosen exe
  Map<String, JEntry> journal = {};

  AppState();
  factory AppState.fromJson(Map<String, dynamic> m) {
    final s = AppState();
    s.match = _intMap(m['match']);
    s.last = _intMap(m['last']);
    s.count = _intMap(m['count']);
    s.exe = _strMap(m['exe']);
    if (m['journal'] is Map) {
      (m['journal'] as Map).forEach((k, v) {
        if (v != null) s.journal['$k'] = JEntry.fromJson(v);
      });
    }
    return s;
  }
  Map<String, dynamic> toJson() => {
        'match': match,
        'last': last,
        'count': count,
        'exe': exe,
        'journal': journal.map((k, v) => MapEntry(k, v.toJson())),
      };
}

class Game {
  final String id;
  String name;
  final String source; // steam epic gog ubisoft folder manual
  final int appId;
  final String dir;
  String target;
  Game({required this.id, required this.name, required this.source, this.appId = 0, this.dir = '', this.target = ''});

  bool get hidden => Store.cfg.hidden.contains(id);
  int get last => Store.st.last[id] ?? 0;
  int get count => Store.st.count[id] ?? 0;
  JEntry? get j => Store.st.journal[id];
  String get status => j?.status ?? '';
  bool get fav => j?.fav ?? false;
  int get rating => j?.rating ?? 0;
  bool get canPlay => target.isNotEmpty;
}

class Store {
  static late String dir;
  static late String artDir;
  static Config cfg = Config();
  static AppState st = AppState();

  static Future<void> init() async {
    final base = Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    dir = '$base\\EntertainLauncher';
    artDir = '$dir\\art';
    await Directory(artDir).create(recursive: true);
    cfg = Config.fromJson(_read('config.json'));
    st = AppState.fromJson(_read('state.json'));
  }

  static Map<String, dynamic> _read(String f) {
    try {
      final v = jsonDecode(File('$dir\\$f').readAsStringSync());
      if (v is Map<String, dynamic>) return v;
    } catch (_) {}
    return {};
  }

  static void _write(String f, Object obj) {
    try {
      final p = '$dir\\$f';
      final t = File('$p.tmp');
      t.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(obj));
      t.renameSync(p);
    } catch (e) {
      log('save $f: $e');
    }
  }

  static void saveCfg() => _write('config.json', cfg.toJson());
  static void saveState() => _write('state.json', st.toJson());

  static void log(String s) {
    try {
      final f = File('$dir\\log.txt');
      if (f.existsSync() && f.lengthSync() > 2 << 20) f.writeAsStringSync('');
      f.writeAsStringSync('${DateTime.now().toIso8601String()} $s\r\n', mode: FileMode.append);
    } catch (_) {}
  }
}
