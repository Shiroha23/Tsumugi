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
/// 只在 Windows 上实现；其他平台或查询失败时返回 null。
int? diskFreeBytes(String path) {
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
