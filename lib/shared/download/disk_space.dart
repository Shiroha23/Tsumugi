import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

/// kernel32 `GetDiskFreeSpaceExW`。kernel32 总是已加载，按进程内符号解析。
@Native<
  Int32 Function(
    Pointer<Uint16>,
    Pointer<Uint64>,
    Pointer<Uint64>,
    Pointer<Uint64>,
  )
>(symbol: 'GetDiskFreeSpaceExW', isLeaf: true)
external int _getDiskFreeSpaceEx(
  Pointer<Uint16> directory,
  Pointer<Uint64> freeBytesAvailable,
  Pointer<Uint64> totalBytes,
  Pointer<Uint64> totalFreeBytes,
);

/// [path] 所在磁盘上当前用户可用的剩余空间（字节）。
///
/// Windows 与 Android 有实现；其他平台或查询失败时返回 null。
int? diskFreeBytes(String path) {
  if (Platform.isAndroid) return _androidFreeBytes(path);
  if (!Platform.isWindows) return null;
  try {
    final units = path.codeUnits;
    final name = Uint16List(units.length + 1)..setAll(0, units);
    final out = Uint64List(1);
    final ok = _getDiskFreeSpaceEx(name.address, out.address, nullptr, nullptr);
    return ok == 0 ? null : out[0];
  } on Object {
    return null;
  }
}

/// bionic 的 `statvfs64`（API 21 起）。libc 总是已加载，按进程内符号解析。
@Native<Int32 Function(Pointer<Uint8>, Pointer<Uint8>)>(
  symbol: 'statvfs64',
  isLeaf: true,
)
external int _statvfs64(Pointer<Uint8> path, Pointer<Uint8> out);

/// `struct statvfs64` 开头的字段在各 ABI 上都是：`unsigned long f_bsize, f_frsize`，
/// 然后是 64 位的 `f_blocks, f_bfree, f_bavail`。剩余空间为 `f_bavail * f_frsize`。
int? _androidFreeBytes(String path) {
  try {
    final name = Uint8List.fromList([...utf8.encode(path), 0]);
    // 结构体最大 112 字节；用 64 位数组保证对齐，多留一些。
    final out = Uint64List(32).buffer.asUint8List();
    if (_statvfs64(name.address, out.address) != 0) return null;
    final data = ByteData.sublistView(out);
    final long = sizeOf<UnsignedLong>();
    final fragment = long == 8
        ? data.getUint64(8, Endian.host)
        : data.getUint32(4, Endian.host);
    final available = data.getUint64(long * 2 + 16, Endian.host);
    return available * fragment;
  } on Object {
    return null;
  }
}
