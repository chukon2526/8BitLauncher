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
  final String image, extract, qid;
  WikiInfo(this.image, this.extract, [this.qid = '']);
}

final Map<String, WikiInfo> _wiki = {};

Future<WikiInfo> wiki(String name) async {
  final c = _wiki[name];
  if (c != null) return c;
  var info = WikiInfo('', '', '');
  try {
    final q = Uri(queryParameters: {
      'action': 'query',
      'format': 'json',
      'generator': 'search',
      'gsrsearch': '$name video game',
      'gsrlimit': '4',
      'prop': 'pageimages|extracts|pageprops',
      'ppprop': 'wikibase_item',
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
      var src = '${p['original']?['source'] ?? ''}';
      if (src.toLowerCase().endsWith('.svg')) src = '';
      var score = (p['index'] as num?)?.toInt() ?? 99;
      final pn = norm('${p['title']}');
      if (pn.startsWith(n) || n.startsWith(pn)) score -= 100;
      if (src.isEmpty) score += 50;
      if (score < best) {
        best = score;
        info = WikiInfo(src, '${p['extract'] ?? ''}', '${p['pageprops']?['wikibase_item'] ?? ''}');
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
  String reviewDesc = ''; // e.g. RẤT TÍCH CỰC
  int reviewPct = -1, reviewTotal = 0;
  String score = ''; // Metacritic / review score text, e.g. 87
  String scoreBy = '';
  String from = ''; // where the details came from
  int savedAt = 0;
  DateTime at = DateTime.now();

  Map<String, dynamic> toJson() => {
        'appid': appid,
        'price': price,
        'initial': initial,
        'discount': discount,
        'free': free,
        'genres': genres,
        'release': release,
        'desc': desc,
        'dev': dev,
        'reviewDesc': reviewDesc,
        'reviewPct': reviewPct,
        'reviewTotal': reviewTotal,
        'score': score,
        'scoreBy': scoreBy,
        'from': from,
        'savedAt': savedAt,
      };

  static Info fromJson(Map m) {
    final i = Info();
    i.appid = (m['appid'] as num?)?.toInt() ?? 0;
    i.price = '${m['price'] ?? ''}';
    i.initial = '${m['initial'] ?? ''}';
    i.discount = (m['discount'] as num?)?.toInt() ?? 0;
    i.free = m['free'] == true;
    i.genres = (m['genres'] is List) ? (m['genres'] as List).map((e) => '$e').toList() : [];
    i.release = '${m['release'] ?? ''}';
    i.desc = '${m['desc'] ?? ''}';
    i.dev = '${m['dev'] ?? ''}';
    i.reviewDesc = '${m['reviewDesc'] ?? ''}';
    i.reviewPct = (m['reviewPct'] as num?)?.toInt() ?? -1;
    i.reviewTotal = (m['reviewTotal'] as num?)?.toInt() ?? 0;
    i.score = '${m['score'] ?? ''}';
    i.scoreBy = '${m['scoreBy'] ?? ''}';
    i.from = '${m['from'] ?? ''}';
    i.savedAt = (m['savedAt'] as num?)?.toInt() ?? 0;
    return i;
  }
}

// ------------------------------------------------------------------ details cache on disk (instant on the next start)
Map<String, dynamic>? _infoDisk;
Map<String, dynamic> _disk() {
  if (_infoDisk != null) return _infoDisk!;
  try {
    _infoDisk = (jsonDecode(File('${Store.dir}\\info_cache.json').readAsStringSync()) as Map).cast<String, dynamic>();
  } catch (_) {
    _infoDisk = {};
  }
  return _infoDisk!;
}

Timer? _diskT;
void _saveDisk() {
  _diskT?.cancel();
  _diskT = Timer(const Duration(seconds: 2), () {
    try {
      final f = File('${Store.dir}\\info_cache.json.tmp');
      f.writeAsStringSync(jsonEncode(_disk()));
      f.renameSync('${Store.dir}\\info_cache.json');
    } catch (_) {}
  });
}

Info? cachedInfo(Game g) {
  final m = _disk()[g.id];
  return m is Map ? Info.fromJson(m) : null;
}

void forgetInfo(String id) {
  _disk().remove(id);
  _saveDisk();
}

const _reviewVi = {
  'Overwhelmingly Positive': 'CỰC KỲ TÍCH CỰC',
  'Very Positive': 'RẤT TÍCH CỰC',
  'Positive': 'TÍCH CỰC',
  'Mostly Positive': 'KHÁ TÍCH CỰC',
  'Mixed': 'TRÁI CHIỀU',
  'Mostly Negative': 'KHÁ TIÊU CỰC',
  'Negative': 'TIÊU CỰC',
  'Very Negative': 'RẤT TIÊU CỰC',
  'Overwhelmingly Negative': 'CỰC KỲ TIÊU CỰC',
};

final Map<int, Map<String, dynamic>> _details = {};

Future<Info> getInfo(Game g) async {
  final cached = cachedInfo(g);
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final fresh = cached != null && now - cached.savedAt < 3 * 86400;
  final info = fresh ? cached : Info();
  final a = await resolveApp(g);
  if (a > 0) {
    info.appid = a;
    try {
      final p = await getJson('https://api.steampowered.com/ISteamUserStats/GetNumberOfCurrentPlayers/v1/?appid=$a');
      if (p['response']?['result'] == 1) info.players = (p['response']['player_count'] as num).toInt();
    } catch (_) {}
  }
  if (fresh) return info;

  final from = <String>[];
  if (a > 0) {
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
      from.add('Steam');
      info.free = d['is_free'] == true;
      final po = d['price_overview'];
      if (po is Map) {
        info.price = '${po['final_formatted'] ?? ''}';
        info.initial = '${po['initial_formatted'] ?? ''}';
        info.discount = (po['discount_percent'] as num?)?.toInt() ?? 0;
      }
      info.genres = ((d['genres'] as List?) ?? []).map((x) => '${x['description']}').toList();
      final rd = d['release_date'];
      if (rd is Map) info.release = '${rd['date'] ?? ''}${rd['coming_soon'] == true ? ' (SẮP RA)' : ''}';
      info.desc = _stripHtml('${d['short_description'] ?? ''}');
      info.dev = ((d['developers'] as List?) ?? []).join(', ');
      final mc = d['metacritic'];
      if (mc is Map && mc['score'] != null) {
        info.score = '${mc['score']}';
        info.scoreBy = 'METACRITIC';
      }
    }
    try {
      final r = await getJson('https://store.steampowered.com/appreviews/$a?json=1&language=all&purchase_type=all&num_per_page=0&filter=summary');
      final q = r['query_summary'];
      if (q is Map) {
        final total = (q['total_reviews'] as num?)?.toInt() ?? 0;
        final pos = (q['total_positive'] as num?)?.toInt() ?? 0;
        if (total > 0) {
          info.reviewTotal = total;
          info.reviewPct = (pos * 100 / total).round();
          final desc = '${q['review_score_desc'] ?? ''}';
          info.reviewDesc = _reviewVi[desc] ?? desc.toUpperCase();
        }
      }
    } catch (_) {}
  }

  // anything still missing: Wikipedia + Wikidata (works for games that are not on Steam)
  if (a >= 0 && (info.release.isEmpty || info.dev.isEmpty || info.genres.isEmpty || info.desc.isEmpty || info.score.isEmpty)) {
    final w = await wiki(g.name);
    if (info.desc.isEmpty && w.extract.isNotEmpty) info.desc = w.extract;
    if (w.qid.isNotEmpty) {
      final wd = await wikidata(w.qid);
      if (wd != null) {
        if (info.release.isEmpty) info.release = wd.release;
        if (info.dev.isEmpty) info.dev = wd.dev;
        if (info.genres.isEmpty) info.genres = wd.genres;
        if (info.score.isEmpty && wd.score.isNotEmpty) {
          info.score = wd.score;
          info.scoreBy = wd.scoreBy;
        }
        from.add('Wikipedia');
      }
    }
  }
  info.from = from.join(' + ');
  info.savedAt = now;
  if (a >= 0) {
    _disk()[g.id] = info.toJson();
    _saveDisk();
  }
  return info;
}

// ------------------------------------------------------------------ Wikidata (no key): release date, developer, genre, review score
class WdInfo {
  String release = '', dev = '', score = '', scoreBy = '';
  List<String> genres = [];
}

final Map<String, WdInfo?> _wd = {};

List<Map> _claims(Map e, String p) => ((e['claims']?[p] as List?) ?? []).whereType<Map>().toList();
String? _itemId(Map snak) => snak['datavalue']?['value']?['id'] as String?;

Future<WdInfo?> wikidata(String qid) async {
  if (_wd.containsKey(qid)) return _wd[qid];
  WdInfo? out;
  try {
    final r = await getJson('https://www.wikidata.org/wiki/Special:EntityData/$qid.json');
    final e = r['entities']?[qid];
    if (e is Map) {
      out = WdInfo();
      // earliest publication date
      String best = '';
      int bestPrec = 0;
      for (final c in _claims(e, 'P577')) {
        final v = c['mainsnak']?['datavalue']?['value'];
        if (v is! Map) continue;
        final time = '${v['time']}';
        if (best.isEmpty || time.compareTo(best) < 0) {
          best = time;
          bestPrec = (v['precision'] as num?)?.toInt() ?? 9;
        }
      }
      if (best.length >= 11) {
        final y = best.substring(1, 5), m = best.substring(6, 8), d = best.substring(9, 11);
        out.release = bestPrec >= 11 ? '$d/$m/$y' : bestPrec == 10 ? '$m/$y' : y;
      }
      final devIds = _claims(e, 'P178').map((c) => _itemId(c['mainsnak'] as Map)).whereType<String>().take(3).toList();
      final genreIds = _claims(e, 'P136').map((c) => _itemId(c['mainsnak'] as Map)).whereType<String>().take(3).toList();
      // review score, prefer Metacritic (Q150248), then OpenCritic (Q21039459)
      String score = '', by = '';
      for (final c in _claims(e, 'P444')) {
        final val = c['mainsnak']?['datavalue']?['value'];
        if (val is! String) continue;
        final q = ((c['qualifiers']?['P447'] as List?) ?? []).whereType<Map>().map(_itemId).whereType<String>().toList();
        if (q.contains('Q150248')) {
          score = val;
          by = 'METACRITIC';
          break;
        }
        if (q.contains('Q21039459') && score.isEmpty) {
          score = val;
          by = 'OPENCRITIC';
        }
      }
      out.score = score.replaceAll('/100', '').trim();
      out.scoreBy = by;
      final ids = [...devIds, ...genreIds];
      if (ids.isNotEmpty) {
        final l = await getJson('https://www.wikidata.org/w/api.php?action=wbgetentities&format=json&props=labels&languages=vi|en&ids=${ids.join('|')}');
        String label(String id) {
          final ls = l['entities']?[id]?['labels'];
          if (ls is! Map) return '';
          return '${ls['vi']?['value'] ?? ls['en']?['value'] ?? ''}';
        }

        out.dev = devIds.map(label).where((s) => s.isNotEmpty).join(', ');
        out.genres = genreIds.map(label).where((s) => s.isNotEmpty).map((s) => s.replaceAll(' video game', '').replaceAll('trò chơi ', '')).toList();
      }
    }
  } catch (e) {
    Store.log('wikidata $qid: $e');
  }
  _wd[qid] = out;
  return out;
}

String _stripHtml(String s) => s
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&nbsp;', ' ');
