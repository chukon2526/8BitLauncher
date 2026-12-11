// Small Windows helpers written straight against the Win32 DLLs with dart:ffi.
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

final _k32 = DynamicLibrary.open('kernel32.dll');
final _adv = DynamicLibrary.open('advapi32.dll');
final _sh32 = DynamicLibrary.open('shell32.dll');
final _winmm = DynamicLibrary.open('winmm.dll');

// ------------------------------------------------------------------ registry
const hkcu = -0x7FFFFFFF; // HKEY_CURRENT_USER  (0x80000001, sign-extended)
const hklm = -0x7FFFFFFE; // HKEY_LOCAL_MACHINE (0x80000002)

final _regGetValue = _adv.lookupFunction<
    Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>, Uint32, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>),
    int Function(int, Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>)>('RegGetValueW');
final _regOpenKeyEx = _adv.lookupFunction<Int32 Function(IntPtr, Pointer<Utf16>, Uint32, Uint32, Pointer<IntPtr>),
    int Function(int, Pointer<Utf16>, int, int, Pointer<IntPtr>)>('RegOpenKeyExW');
final _regEnumKeyEx = _adv.lookupFunction<
    Int32 Function(IntPtr, Uint32, Pointer<Utf16>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Utf16>, Pointer<Uint32>, Pointer<Void>),
    int Function(int, int, Pointer<Utf16>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Utf16>, Pointer<Uint32>, Pointer<Void>)>('RegEnumKeyExW');
final _regCloseKey = _adv.lookupFunction<Int32 Function(IntPtr), int Function(int)>('RegCloseKey');
final _regSetKeyValue = _adv.lookupFunction<Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>, Uint32, Pointer<Void>, Uint32),
    int Function(int, Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Void>, int)>('RegSetKeyValueW');
final _regDeleteKeyValue = _adv.lookupFunction<Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>),
    int Function(int, Pointer<Utf16>, Pointer<Utf16>)>('RegDeleteKeyValueW');

/// Reads a REG_SZ / REG_EXPAND_SZ / REG_DWORD value as text. Returns '' when missing.
String regGet(int root, String path, String name) {
  return using((arena) {
    final p = path.toNativeUtf16(allocator: arena);
    final n = name.toNativeUtf16(allocator: arena);
    final type = arena<Uint32>();
    final size = arena<Uint32>();
    const flags = 0x0000FFFF; // RRF_RT_ANY
    if (_regGetValue(root, p, n, flags, type, nullptr, size) != 0 || size.value == 0) return '';
    final buf = arena<Uint8>(size.value + 2);
    if (_regGetValue(root, p, n, flags, type, buf, size) != 0) return '';
    if (type.value == 4) return buf.cast<Uint32>().value.toString(); // REG_DWORD
    if (type.value == 1 || type.value == 2) return buf.cast<Utf16>().toDartString();
    return '';
  });
}

List<String> regSubkeys(int root, String path) {
  return using((arena) {
    final h = arena<IntPtr>();
    if (_regOpenKeyEx(root, path.toNativeUtf16(allocator: arena), 0, 0x20019, h) != 0) return <String>[]; // KEY_READ
    final out = <String>[];
    final name = arena<Uint16>(260).cast<Utf16>();
    final len = arena<Uint32>();
    for (var i = 0; i < 100000; i++) {
      len.value = 260;
      if (_regEnumKeyEx(h.value, i, name, len, nullptr, nullptr, nullptr, nullptr) != 0) break;
      out.add(name.toDartString(length: len.value));
    }
    _regCloseKey(h.value);
    return out;
  });
}

const _runKey = r'Software\Microsoft\Windows\CurrentVersion\Run';
const _runName = '8BitLauncher';

bool autostartOn() => regGet(hkcu, _runKey, _runName).isNotEmpty;

void setAutostart(bool on) {
  using((arena) {
    final k = _runKey.toNativeUtf16(allocator: arena);
    final n = _runName.toNativeUtf16(allocator: arena);
    if (on) {
      final v = '"${Platform.resolvedExecutable}" --tray';
      final data = v.toNativeUtf16(allocator: arena);
      _regSetKeyValue(hkcu, k, n, 1, data.cast(), (v.length + 1) * 2); // REG_SZ
    } else {
      _regDeleteKeyValue(hkcu, k, n);
    }
  });
}

// ------------------------------------------------------------------ open things (games, folders, steam:// links)
final _shellExecute = _sh32.lookupFunction<
    IntPtr Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Int32),
    int Function(int, Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, int)>('ShellExecuteW');

/// Returns null when OK, or an error text.
String? shellOpen(String target, [String dir = '']) {
  return using((arena) {
    final r = _shellExecute(0, 'open'.toNativeUtf16(allocator: arena), target.toNativeUtf16(allocator: arena), nullptr,
        dir.isEmpty ? nullptr : dir.toNativeUtf16(allocator: arena), 1);
    return r > 32 ? null : 'Windows không mở được (mã $r): $target';
  });
}

// ------------------------------------------------------------------ Xbox controller (XInput)
class PadState {
  final int buttons;
  final int lt, rt;
  final int lx, ly;
  const PadState(this.buttons, this.lt, this.rt, this.lx, this.ly);
  static const none = PadState(0, 0, 0, 0, 0);
  bool has(int b) => buttons & b != 0;
}

class XBtn {
  static const up = 0x0001, down = 0x0002, left = 0x0004, right = 0x0008;
  static const start = 0x0010, back = 0x0020, lb = 0x0100, rb = 0x0200, guide = 0x0400;
  static const a = 0x1000, b = 0x2000, x = 0x4000, y = 0x8000;
}

typedef _XGetC = Uint32 Function(Uint32, Pointer<Uint8>);
typedef _XGetD = int Function(int, Pointer<Uint8>);

class XInput {
  _XGetD? _get;
  final Pointer<Uint8> _buf = calloc<Uint8>(64);
  final List<bool> _connected = [false, false, false, false];
  DateTime _lastScan = DateTime(2000);
  int _next = -1;
  String name = '';

  XInput() {
    final loadLib = _k32.lookupFunction<IntPtr Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('LoadLibraryW');
    final getProc = _k32.lookupFunction<IntPtr Function(IntPtr, IntPtr), int Function(int, int)>('GetProcAddress');
    for (final dll in ['xinput1_4.dll', 'xinput1_3.dll']) {
      final h = loadLib(dll.toNativeUtf16());
      if (h == 0) continue;
      var p = getProc(h, 100); // XInputGetStateEx (also reports the Xbox / Guide button)
      if (p == 0) {
        final n = 'XInputGetState'.toNativeUtf8();
        p = getProc(h, n.address);
      }
      if (p != 0) {
        _get = Pointer<NativeFunction<_XGetC>>.fromAddress(p).asFunction<_XGetD>();
        name = 'XBOX';
        return;
      }
    }
  }

  bool get available => _get != null;

  /// Merged state of all connected controllers.
  PadState poll() {
    final g = _get;
    if (g == null) return PadState.none;
    // probing an empty slot is slow, so only probe one empty slot every 700 ms
    var probe = -1;
    if (DateTime.now().difference(_lastScan).inMilliseconds > 700) {
      _lastScan = DateTime.now();
      _next = (_next + 1) % 4;
      probe = _next;
    }
    var btn = 0, lt = 0, rt = 0, lx = 0, ly = 0;
    for (var i = 0; i < 4; i++) {
      if (!_connected[i] && i != probe) continue;
      final r = g(i, _buf);
      _connected[i] = r == 0;
      if (r != 0) continue;
      final d = _buf.asTypedList(16).buffer.asByteData();
      btn |= d.getUint16(4, Endian.little);
      lt = math.max(lt, d.getUint8(6));
      rt = math.max(rt, d.getUint8(7));
      final x = d.getInt16(8, Endian.little), y = d.getInt16(10, Endian.little);
      if (x.abs() > lx.abs()) lx = x;
      if (y.abs() > ly.abs()) ly = y;
    }
    return PadState(btn, lt, rt, lx, ly);
  }

  bool get anyConnected => _connected.contains(true);
}

// ------------------------------------------------------------------ little chip-tune blips (PlaySound from memory)
final _playSound = _winmm.lookupFunction<Int32 Function(Pointer<Uint8>, IntPtr, Uint32), int Function(Pointer<Uint8>, int, int)>('PlaySoundW');
final Map<String, Pointer<Uint8>> _sounds = {};

Pointer<Uint8> _makeWav(List<List<num>> notes, {double vol = .22, String wave = 'square'}) {
  const rate = 22050;
  final samples = <int>[];
  for (final n in notes) {
    final f = n[0].toDouble(), dur = n[1].toDouble();
    final len = (rate * dur).round();
    for (var i = 0; i < len; i++) {
      final t = i / rate;
      final env = math.pow(1 - i / len, 1.6).toDouble();
      double s;
      if (f <= 0) {
        s = 0;
      } else if (wave == 'tri') {
        final ph = (t * f) % 1;
        s = ph < .5 ? ph * 4 - 1 : 3 - ph * 4;
      } else {
        s = ((t * f) % 1) < .5 ? 1 : -1;
      }
      samples.add((128 + s * env * vol * 127).round().clamp(0, 255));
    }
  }
  final data = Uint8List(44 + samples.length);
  final b = data.buffer.asByteData();
  void str(int o, String s) => s.codeUnits.asMap().forEach((i, c) => data[o + i] = c);
  str(0, 'RIFF');
  b.setUint32(4, 36 + samples.length, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate, Endian.little);
  b.setUint16(32, 1, Endian.little);
  b.setUint16(34, 8, Endian.little);
  str(36, 'data');
  b.setUint32(40, samples.length, Endian.little);
  data.setRange(44, data.length, samples);
  final p = calloc<Uint8>(data.length);
  p.asTypedList(data.length).setAll(0, data);
  return p;
}

/// Sounds play on their own isolate: PlaySound can stall for a few ms, which would show up as input lag.
class Sfx {
  static bool mute = false;
  static SendPort? _port;

  static Future<void> init() async {
    try {
      final rp = ReceivePort();
      await Isolate.spawn(_sfxMain, rp.sendPort);
      _port = await rp.first as SendPort;
    } catch (_) {}
  }

  static void play(String n) {
    if (!mute) _port?.send(n);
  }
}

void _sfxMain(SendPort out) {
  final rp = ReceivePort();
  out.send(rp.sendPort);
  try {
    _sounds['nav'] = _makeWav([
      [880, .035]
    ], vol: .14);
    _sounds['tab'] = _makeWav([
      [440, .03],
      [660, .05]
    ], vol: .16, wave: 'tri');
    _sounds['ok'] = _makeWav([
      [660, .06],
      [990, .1]
    ], vol: .18);
    _sounds['back'] = _makeWav([
      [500, .04],
      [330, .07]
    ], vol: .16, wave: 'tri');
    _sounds['launch'] = _makeWav([
      [523, .07],
      [659, .07],
      [784, .07],
      [1047, .2]
    ], vol: .2);
  } catch (_) {}
  rp.listen((n) {
    final p = _sounds['$n'];
    if (p == null) return;
    try {
      _playSound(p, 0, 0x0004 | 0x0001 | 0x0002); // SND_MEMORY | SND_ASYNC | SND_NODEFAULT
    } catch (_) {}
  });
}
