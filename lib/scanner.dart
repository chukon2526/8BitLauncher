import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'data.dart';
import 'win.dart';

String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

// same ids as the earlier version (md5 of the lower-cased path, first 5 bytes)
String hashId(String s) => md5.convert(utf8.encode(s.toLowerCase())).bytes.take(5).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final _reBrackets = RegExp(r'\[[^\]]*\]|\([^)]*\)|\{[^}]*\}');
final _reCamel = RegExp(r'([a-z])([A-Z])');
final _reSep = RegExp(r'[._]+');
final _reVer = RegExp(r'\b(v|ver|version)\s?\d+([ .]\d+)*[a-z]?\b', caseSensitive: false);
final _reBuild = RegExp(r'\bbuild\s?\d{3,}\b', caseSensitive: false);
final _reEdition = RegExp(r'\b(goty|game of the year|definitive|complete|deluxe|ultimate|gold|premium|anniversary)(\s+edition)?\b', caseSensitive: false);
final _reJunk = RegExp(r'\b(win(64|32)?|x64|x86|portable|multi\d*|repack|pc)\b', caseSensitive: false);

String cleanName(String n) {
  var s = n.replaceAll(_reBrackets, ' ');
  s = s.replaceAllMapped(_reCamel, (m) => '${m[1]} ${m[2]}');
  s = s.replaceAll(_reSep, ' ');
  s = s.replaceAll(_reVer, ' ');
  s = s.replaceAll(_reBuild, ' ');
  s = s.replaceAll(_reEdition, ' ');
  s = s.replaceAll(_reJunk, ' ');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  while (s.endsWith('-')) {
    s = s.substring(0, s.length - 1).trim();
  }
  return s.isEmpty ? n : s;
}

// ------------------------------------------------------------------ Steam
String steamRoot() {
  var p = regGet(hkcu, r'Software\Valve\Steam', 'SteamPath');
  if (p.isEmpty) p = regGet(hklm, r'SOFTWARE\WOW6432Node\Valve\Steam', 'InstallPath');
  p = p.replaceAll('/', '\\');
  return p.isNotEmpty && Directory(p).existsSync() ? p : '';
}

final _reVdfPath = RegExp(r'"path"\s+"([^"]+)"');
final _reAppId = RegExp(r'"appid"\s+"(\d+)"');
final _reName = RegExp(r'"name"\s+"([^"]+)"');
final _reInstDir = RegExp(r'"installdir"\s+"([^"]+)"');
final _reSteamJunk = RegExp(r'Steamworks|Redistributable|Proton|Steam Linux Runtime|SteamVR|Soundtrack|Dedicated Server|\bSDK\b|Wallpaper Engine');

String _readText(String p) {
  try {
    return utf8.decode(File(p).readAsBytesSync(), allowMalformed: true);
  } catch (_) {
    return '';
  }
}

List<Game> scanSteam(String root) {
  if (root.isEmpty) return [];
  final libs = <String>[root];
  final vdf = _readText('$root\\steamapps\\libraryfolders.vdf');
  for (final m in _reVdfPath.allMatches(vdf)) {
    libs.add(m[1]!.replaceAll(r'\\', '\\'));
  }
  final seen = <String>{}, seenLib = <String>{};
  final out = <Game>[];
  for (final lib in libs) {
    if (!seenLib.add(lib.toLowerCase())) continue;
    final sa = Directory('$lib\\steamapps');
    if (!sa.existsSync()) continue;
    List<FileSystemEntity> files;
    try {
      files = sa.listSync();
    } catch (_) {
      continue;
    }
    for (final f in files) {
      final base = f.uri.pathSegments.isNotEmpty ? f.uri.pathSegments.last : '';
      if (!(base.startsWith('appmanifest_') && base.endsWith('.acf'))) continue;
      final t = _readText(f.path);
      final id = _reAppId.firstMatch(t)?[1] ?? '';
      final name = _reName.firstMatch(t)?[1] ?? '';
      if (id.isEmpty || seen.contains(id) || id == '228980' || _reSteamJunk.hasMatch(name)) continue;
      seen.add(id);
      out.add(Game(
          id: 'steam-$id',
          name: name,
          source: 'steam',
          appId: int.parse(id),
          dir: '${sa.path}\\common\\${_reInstDir.firstMatch(t)?[1] ?? ''}',
          target: 'steam://rungameid/$id'));
    }
  }
  return out;
}

// ------------------------------------------------------------------ Epic
List<Game> scanEpic() {
  final d = Directory('${Platform.environment['ProgramData'] ?? r'C:\ProgramData'}\\Epic\\EpicGamesLauncher\\Data\\Manifests');
  if (!d.existsSync()) return [];
  final out = <Game>[];
  for (final f in d.listSync()) {
    if (!f.path.toLowerCase().endsWith('.item')) continue;
    try {
      final j = jsonDecode(_readText(f.path)) as Map<String, dynamic>;
      if (j['bIsIncompleteInstall'] == true) continue;
      final cats = (j['AppCategories'] is List) ? (j['AppCategories'] as List).map((e) => '$e').toList() : <String>[];
      if (cats.isNotEmpty && !cats.contains('games')) continue;
      final app = '${j['AppName'] ?? ''}';
      final main = '${j['MainGameAppName'] ?? ''}';
      if (main.isNotEmpty && main != app) continue;
      final t = 'com.epicgames.launcher://apps/${j['CatalogNamespace']}%3A${j['CatalogItemId']}%3A$app?action=launch&silent=true';
      out.add(Game(id: 'epic-$app', name: '${j['DisplayName'] ?? app}', source: 'epic', dir: '${j['InstallLocation'] ?? ''}', target: t));
    } catch (_) {}
  }
  return out;
}

// ------------------------------------------------------------------ GOG
List<Game> scanGog() {
  for (final base in [r'SOFTWARE\WOW6432Node\GOG.com\Games', r'SOFTWARE\GOG.com\Games']) {
    final out = <Game>[];
    for (final k in regSubkeys(hklm, base)) {
      final p = '$base\\$k';
      final name = regGet(hklm, p, 'gameName'), exe = regGet(hklm, p, 'exe');
      if (name.isEmpty || exe.isEmpty || regGet(hklm, p, 'dependsOn').isNotEmpty) continue;
      var id = regGet(hklm, p, 'gameID');
      if (id.isEmpty) id = k;
      out.add(Game(id: 'gog-$id', name: name, source: 'gog', dir: regGet(hklm, p, 'path'), target: exe));
    }
    if (out.isNotEmpty) return out;
  }
  return [];
}

// ------------------------------------------------------------------ Ubisoft Connect
List<Game> scanUbisoft() {
  const base = r'SOFTWARE\WOW6432Node\Ubisoft\Launcher\Installs';
  final out = <Game>[];
  for (final k in regSubkeys(hklm, base)) {
    var dir = regGet(hklm, '$base\\$k', 'InstallDir').replaceAll('/', '\\');
    while (dir.endsWith('\\')) {
      dir = dir.substring(0, dir.length - 1);
    }
    if (dir.isEmpty || !Directory(dir).existsSync()) continue;
    out.add(Game(id: 'ubi-$k', name: cleanName(dir.split('\\').last), source: 'ubisoft', dir: dir, target: 'uplay://launch/$k/0'));
  }
  return out;
}

// ------------------------------------------------------------------ your own folders
final _reBadExe = RegExp(
    r'unins|setup|install|redist|dxsetup|directx|crash|report|helper|prereq|dotnet|physx|oalinst|easyanticheat|^eac|battleye|^be_|^cef|cefsharp|updat|patcher|^config|settings|benchmark|uploader|notification|overlay|^7z|elevate|touchup|activation|register|^dxwebsetup|^ue4prereq|^ueprereq|vc_?redist',
    caseSensitive: false);
final _reBadDir = RegExp(r'\\(_?CommonRedist|Redist|_Redist|DirectX|Support|__Installer|ThirdParty|Prerequisites)\\', caseSensitive: false);

String _base(String p) => p.split('\\').last;
String _stem(String p) {
  final b = _base(p);
  final i = b.lastIndexOf('.');
  return i > 0 ? b.substring(0, i) : b;
}

String findGameExe(String dir, String hint) {
  final cached = Store.st.exe[dir];
  if (cached != null && File(cached).existsSync()) return cached;
  final all = <(String, int, int)>[]; // path, size, depth
  void walk(Directory d, int depth) {
    if (depth > 3) return;
    List<FileSystemEntity> ents;
    try {
      ents = d.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    for (final e in ents) {
      if (e is Directory) {
        walk(e, depth + 1);
      } else if (e is File && e.path.toLowerCase().endsWith('.exe')) {
        if (_reBadExe.hasMatch(_stem(e.path)) || _reBadDir.hasMatch(e.path)) continue;
        try {
          all.add((e.path, e.lengthSync(), depth));
        } catch (_) {}
      }
    }
  }

  walk(Directory(dir), 0);
  if (all.isEmpty) return '';
  final h = norm(hint);
  final named = all.where((c) {
    final n = norm(_stem(c.$1));
    return n.length >= 3 && h.isNotEmpty && (h.contains(n) || n.contains(h));
  }).toList();
  String best;
  if (named.isNotEmpty) {
    named.sort((a, b) => a.$3 != b.$3 ? a.$3.compareTo(b.$3) : b.$2.compareTo(a.$2));
    best = named.first.$1;
  } else {
    all.sort((a, b) => b.$2.compareTo(a.$2));
    best = all.first.$1;
  }
  Store.st.exe[dir] = best;
  return best;
}

List<Game> scanFolders(List<String> folders) {
  final out = <Game>[];
  for (final root in folders) {
    final d = Directory(root);
    if (!d.existsSync()) continue;
    List<FileSystemEntity> ents;
    try {
      ents = d.listSync();
    } catch (_) {
      continue;
    }
    for (final e in ents) {
      if (e is Directory) {
        final exe = findGameExe(e.path, _base(e.path));
        if (exe.isNotEmpty) out.add(Game(id: 'dir-${hashId(e.path)}', name: cleanName(_base(e.path)), source: 'folder', dir: e.path, target: exe));
        continue;
      }
      final low = e.path.toLowerCase();
      final ok = low.endsWith('.lnk') || low.endsWith('.url') || (low.endsWith('.exe') && !_reBadExe.hasMatch(_stem(e.path)));
      if (ok) out.add(Game(id: 'dir-${hashId(e.path)}', name: cleanName(_stem(e.path)), source: 'folder', dir: root, target: e.path));
    }
  }
  return out;
}

// ------------------------------------------------------------------ everything
String steamDir = '';

List<Game> scanAll() {
  steamDir = steamRoot();
  final all = <Game>[];
  void add(String what, List<Game> Function() f) {
    try {
      all.addAll(f());
    } catch (e) {
      Store.log('scan $what: $e');
    }
  }

  add('steam', () => scanSteam(steamDir));
  add('epic', scanEpic);
  add('gog', scanGog);
  add('ubisoft', scanUbisoft);
  add('folders', () => scanFolders(Store.cfg.folders));
  for (final m in Store.cfg.manual) {
    var dir = '';
    if (m.target.isNotEmpty && !m.target.contains('://')) {
      final i = m.target.lastIndexOf('\\');
      if (i > 0) dir = m.target.substring(0, i);
    }
    all.add(Game(id: m.id, name: m.name, source: 'manual', dir: dir, target: m.target));
  }
  final seen = <String>{};
  final out = <Game>[];
  for (final g in all) {
    if (!seen.add(g.id)) continue;
    final n = Store.cfg.names[g.id];
    if (n != null && n.isNotEmpty) g.name = n;
    out.add(g);
  }
  Store.saveState();
  Store.log('scan: ${out.length} games, steam "$steamDir"');
  return out;
}
