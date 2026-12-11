import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'data.dart';
import 'scanner.dart';

const _ua = '8BitLauncher/1.0 (personal game launcher; Windows)';
final _client = http.Client();

Future<Uint8List?> httpGet(String url, [Map<String, String>? hdr]) async {
  try {
    final r = await _client.get(Uri.parse(url), headers: {'User-Agent': _ua, ...?hdr}).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return null;
    return r.bodyBytes;
  } catch (e) {
    return null;
  }
}

Future<dynamic> getJson(String url, [Map<String, String>? hdr]) async {
  final b = await httpGet(url, hdr);
  if (b == null) throw Exception('network');
  return jsonDecode(utf8.decode(b, allowMalformed: true));
}

bool _isImage(Uint8List b) {
  if (b.length < 2500) return false;
  if (b[0] == 0xFF && b[1] == 0xD8) return true; // jpg
  if (b[0] == 0x89 && b[1] == 0x50) return true; // png
  if (b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57) return true; // webp
  if (b[0] == 0x47 && b[1] == 0x49) return true; // gif
  return false;
}

Future<bool> download(String url, String dest) async {
  final b = await httpGet(url);
  if (b == null || !_isImage(b)) return false;
  try {
    final t = File('$dest.tmp');
    await t.writeAsBytes(b);
    await t.rename(dest);
    return true;
  } catch (_) {
    return false;
  }
}

bool copyImage(String src, String dest) {
  try {
    final b = File(src).readAsBytesSync();
    if (!_isImage(b)) return false;
    File(dest).writeAsBytesSync(b);
    return true;
  } catch (_) {
    return false;
  }
}

// ------------------------------------------------------------------ Steam
/// appid, 0 = not on Steam, -1 = network problem
Future<int> findSteamApp(String name) async {
  try {
    final r = await getJson('https://store.steampowered.com/api/storesearch/?l=english&cc=US&term=${Uri.encodeQueryComponent(name)}');
    final items = (r['items'] as List?) ?? [];
    if (items.isEmpty) return 0;
    final n = norm(name);
    for (final it in items) {
      if (norm('${it['name']}') == n) return (it['id'] as num).toInt();
    }
    for (final it in items) {
      final m = norm('${it['name']}');
      if (m.isNotEmpty && (m.startsWith(n) || n.startsWith(m))) return (it['id'] as num).toInt();
    }
    return (items.first['id'] as num).toInt();
  } catch (e) {
    Store.log('steam search "$name": $e');
    return -1;
  }
}

final Map<String, Future<int>> _resolving = {};

Future<int> resolveApp(Game g) async {
  if (g.appId > 0) return g.appId;
  final m = Store.st.match[g.id];
  if (m != null) return m;
  return _resolving.putIfAbsent(g.id, () async {
    final a = await findSteamApp(g.name);
    if (a >= 0) {
      Store.st.match[g.id] = a;
      Store.saveState();
    }
    _resolving.remove(g.id);
    return a;
  });
}

final Map<int, Map<String, String>> _assets = {};

/// Asset URLs from Steam's store API (no key; knows the new hashed file names).
Future<Map<String, String>> steamAssets(int appid) async {
  final c = _assets[appid];
  if (c != null) return c;
  final out = <String, String>{};
  try {
    final input = jsonEncode({
      'ids': [
        {'appid': appid}
      ],
      'context': {'language': 'english', 'country_code': 'US'},
      'data_request': {'include_assets': true}
    });
    final r = await getJson('https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json=${Uri.encodeQueryComponent(input)}');
    final items = (r['response']?['store_items'] as List?) ?? [];
    if (items.isNotEmpty && items.first['assets'] is Map) {
      final a = (items.first['assets'] as Map).map((k, v) => MapEntry('$k', '$v'));
      final f = a['asset_url_format'] ?? '';
      String mk(List<String> keys) {
        for (final k in keys) {
          final v = a[k];
          if (v != null && v.isNotEmpty && f.isNotEmpty) return 'https://shared.akamai.steamstatic.com/store_item_assets/${f.replaceFirst(r'${FILENAME}', v)}';
        }
        return '';
      }

      out['cover'] = mk(['library_capsule_2x', 'library_capsule']);
      out['hero'] = mk(['library_hero_2x', 'library_hero']);
      out['logo'] = mk(['library_logo_2x', 'library_logo']);
      out['header'] = mk(['header']);
    }
  } catch (e) {
    Store.log('steam assets $appid: $e');
  }
  _assets[appid] = out;
  return out;
}

List<String> legacySteam(int a, String kind) {
  final b = 'https://cdn.akamai.steamstatic.com/steam/apps/$a/';
  switch (kind) {
    case 'cover':
      return ['${b}library_600x900_2x.jpg', '${b}library_600x900.jpg'];
    case 'hero':
      return ['${b}library_hero.jpg'];
    case 'logo':
      return ['${b}logo.png'];
  }
  return [];
}

String steamLocal(int appid, String kind) {
  if (steamDir.isEmpty) return '';
  final lc = '$steamDir\\appcache\\librarycache';
  final name = {'cover': 'library_600x900.jpg', 'hero': 'library_hero.jpg', 'logo': 'logo.png'}[kind]!;
  final old = File('$lc\\${appid}_$name');
  if (old.existsSync()) return old.path;
  final d = Directory('$lc\\$appid');
  if (!d.existsSync()) return '';
  try {
    for (final e in d.listSync(recursive: true)) {
      if (e is File && e.path.toLowerCase().endsWith('\\$name')) return e.path;
    }
  } catch (_) {}
  return '';
}

// ------------------------------------------------------------------ SteamGridDB (needs a free key)
class ArtOpt {
  final String thumb, url, src;
  ArtOpt(this.thumb, this.url, this.src);
}

final Map<String, int> _sgdbIds = {};

Future<List<ArtOpt>> sgdbList(String name, String kind) async {
  final key = Store.cfg.sgdbKey;
  if (key.isEmpty) return [];
  final h = {'Authorization': 'Bearer $key'};
  try {
    var gid = _sgdbIds[name];
    if (gid == null) {
      final s = await getJson('https://www.steamgriddb.com/api/v2/search/autocomplete/${Uri.encodeComponent(name)}', h);
      final d = (s['data'] as List?) ?? [];
      gid = d.isEmpty ? 0 : (d.first['id'] as num).toInt();
      _sgdbIds[name] = gid;
    }
    if (gid == 0) return [];
    final ep = {
      'cover': 'grids/game/$gid?dimensions=600x900,342x482,660x930&types=static',
      'hero': 'heroes/game/$gid?types=static',
      'logo': 'logos/game/$gid?types=static',
    }[kind]!;
    final r = await getJson('https://www.steamgriddb.com/api/v2/$ep', h);
    return ((r['data'] as List?) ?? []).take(30).map((d) => ArtOpt('${d['thumb']}', '${d['url']}', 'SteamGridDB')).toList();
  } catch (e) {
    Store.log('sgdb $kind "$name": $e');
    return [];
  }
}

// ------------------------------------------------------------------ Wikipedia (no key): box art + short description
class WikiInfo {
  final String image, extract;
  WikiInfo(this.image, this.extract);
}

final Map<String, WikiInfo> _wiki = {};

Future<WikiInfo> wiki(String name) async {
  final c = _wiki[name];
  if (c != null) return c;
  var info = WikiInfo('', '');
  try {
    final q = Uri(queryParameters: {
      'action': 'query',
      'format': 'json',
      'generator': 'search',
      'gsrsearch': '$name video game',
      'gsrlimit': '4',
      'prop': 'pageimages|extracts',
      'piprop': 'original',
      'exintro': '1',
      'explaintext': '1',
      'exsentences': '3',
      'redirects': '1',
    }).query;
    final r = await getJson('https://en.wikipedia.org/w/api.php?$q');
    final pages = (r['query']?['pages'] as Map?) ?? {};
    var best = 1 << 30;
    final n = norm(name);
    for (final p in pages.values) {
      final src = '${p['original']?['source'] ?? ''}';
      if (src.isEmpty || src.toLowerCase().endsWith('.svg')) continue;
      var score = (p['index'] as num?)?.toInt() ?? 99;
      final pn = norm('${p['title']}');
      if (pn.startsWith(n) || n.startsWith(pn)) score -= 100;
      if (score < best) {
        best = score;
        info = WikiInfo(src, '${p['extract'] ?? ''}');
      }
    }
  } catch (e) {
    Store.log('wiki "$name": $e');
  }
  _wiki[name] = info;
  return info;
}

// ------------------------------------------------------------------ art files
class Art {
  static final Map<String, Future<String?>> _jobs = {};
  static final Map<String, int> version = {}; // bump to refresh images on screen
  static int _running = 0;
  static final List<Completer<void>> _wait = [];

  static String path(String id, String kind) => '${Store.artDir}\\$id.$kind';

  static void clear(String id, [String kind = '']) {
    for (final k in ['cover', 'hero', 'logo']) {
      if (kind.isEmpty || kind == k) {
        for (final f in [path(id, k), '${path(id, k)}.none']) {
          try {
            File(f).deleteSync();
          } catch (_) {}
        }
        _jobs.remove('$id.$k');
      }
    }
    version[id] = (version[id] ?? 0) + 1;
  }

  static void forgetMisses() {
    try {
      for (final f in Directory(Store.artDir).listSync()) {
        if (f.path.endsWith('.none')) f.deleteSync();
      }
    } catch (_) {}
    _jobs.removeWhere((k, v) => true);
  }

  static Future<String?> get(Game g, String kind) {
    final f = path(g.id, kind);
    if (File(f).existsSync()) return Future.value(f);
    if (File('$f.none').existsSync()) return Future.value(null);
    return _jobs.putIfAbsent('${g.id}.$kind', () => _fetch(g, kind));
  }

  static Future<void> _slot() async {
    if (_running < 4) {
      _running++;
      return;
    }
    final c = Completer<void>();
    _wait.add(c);
    await c.future;
    _running++;
  }

  static void _free() {
    _running--;
    if (_wait.isNotEmpty) _wait.removeAt(0).complete();
  }

  static Future<String?> _fetch(Game g, String kind) async {
    final f = path(g.id, kind);
    await _slot();
    try {
      final a = await resolveApp(g);
      if (a > 0) {
        if (g.source == 'steam') {
          final p = steamLocal(a, kind);
          if (p.isNotEmpty && copyImage(p, f)) return f;
        }
        final u = (await steamAssets(a))[kind] ?? '';
        if (u.isNotEmpty && await download(u, f)) return f;
        for (final u in legacySteam(a, kind)) {
          if (await download(u, f)) return f;
        }
      }
      final opts = await sgdbList(g.name, kind);
      if (opts.isNotEmpty && await download(opts.first.url, f)) return f;
      if (kind == 'cover') {
        final w = await wiki(g.name);
        if (w.image.isNotEmpty && await download(w.image, f)) return f;
        if (a > 0) {
          final h = (await steamAssets(a))['header'] ?? '';
          if (h.isNotEmpty && await download(h, f)) return f;
        }
      }
      if (a >= 0) File('$f.none').writeAsStringSync('');
      return null;
    } catch (e) {
      Store.log('art ${g.id} $kind: $e');
      return null;
    } finally {
      _free();
    }
  }

  static Future<List<ArtOpt>> options(Game g, String kind) async {
    final out = <ArtOpt>[];
    final a = await resolveApp(g);
    if (a > 0) {
      final s = await steamAssets(a);
      final u = s[kind] ?? '';
      if (u.isNotEmpty) out.add(ArtOpt(u, u, 'Steam'));
      for (final l in legacySteam(a, kind)) {
        if (!l.contains('_2x')) out.add(ArtOpt(l, l, 'Steam (cũ)'));
      }
      if (kind == 'cover' && (s['header'] ?? '').isNotEmpty) out.add(ArtOpt(s['header']!, s['header']!, 'Steam (ngang)'));
    }
    out.addAll(await sgdbList(g.name, kind));
    if (kind == 'cover') {
      final w = await wiki(g.name);
      if (w.image.isNotEmpty) out.add(ArtOpt(w.image, w.image, 'Wikipedia'));
    }
    return out;
  }

  static Future<String?> setFromUrl(Game g, String kind, String url) async {
    final f = path(g.id, kind);
    if (!url.startsWith('http') || !await download(url, '$f.new')) return 'Không tải được ảnh từ link này';
    _commit(g, kind, f);
    return null;
  }

  static String? setFromFile(Game g, String kind, String file) {
    final f = path(g.id, kind);
    if (!copyImage(file, '$f.new')) return 'Không đọc được ảnh';
    _commit(g, kind, f);
    return null;
  }

  static void _commit(Game g, String kind, String f) {
    try {
      final o = File(f);
      if (o.existsSync()) o.deleteSync();
      File('$f.new').renameSync(f);
      final n = File('$f.none');
      if (n.existsSync()) n.deleteSync();
    } catch (_) {}
    _jobs.remove('${g.id}.$kind');
    version[g.id] = (version[g.id] ?? 0) + 1;
  }
}

// ------------------------------------------------------------------ details panel
class Info {
  int appid = 0;
  int? players;
  String price = '', initial = '';
  int discount = 0;
  bool free = false;
  List<String> genres = [];
  String release = '', desc = '', dev = '';
  DateTime at = DateTime.now();
}

final Map<int, Map<String, dynamic>> _details = {};

Future<Info> getInfo(Game g) async {
  final info = Info();
  final a = await resolveApp(g);
  if (a > 0) {
    info.appid = a;
    try {
      final p = await getJson('https://api.steampowered.com/ISteamUserStats/GetNumberOfCurrentPlayers/v1/?appid=$a');
      if (p['response']?['result'] == 1) info.players = (p['response']['player_count'] as num).toInt();
    } catch (_) {}
    var d = _details[a];
    if (d == null) {
      try {
        final r = await getJson('https://store.steampowered.com/api/appdetails?appids=$a&cc=vn&l=vietnamese');
        final e = r['$a'];
        if (e != null && e['success'] == true && e['data'] is Map) {
          d = (e['data'] as Map).cast<String, dynamic>();
          _details[a] = d;
        }
      } catch (_) {}
    }
    if (d != null) {
      info.free = d['is_free'] == true;
      final po = d['price_overview'];
      if (po is Map) {
        info.price = '${po['final_formatted'] ?? ''}';
        info.initial = '${po['initial_formatted'] ?? ''}';
        info.discount = (po['discount_percent'] as num?)?.toInt() ?? 0;
      }
      info.genres = ((d['genres'] as List?) ?? []).map((x) => '${x['description']}').toList();
      info.release = '${d['release_date']?['date'] ?? ''}';
      info.desc = _stripHtml('${d['short_description'] ?? ''}');
      info.dev = ((d['developers'] as List?) ?? []).join(', ');
    }
  }
  if (info.desc.isEmpty && a >= 0) info.desc = (await wiki(g.name)).extract;
  return info;
}

String _stripHtml(String s) => s
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&nbsp;', ' ');
