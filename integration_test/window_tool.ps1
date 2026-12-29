# video_pip_test.dart 用的窗口工具：读窗口状态、截屏、用真实鼠标操作。
# 在单独的进程里移动鼠标，因为系统移动窗口时会占住应用的消息循环。
param([int]$ProcessId, [string]$Do, [int]$X, [int]$Y, [int]$X2, [int]$Y2, [string]$Out)
Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Drawing; using System.Runtime.InteropServices; using System.Text; using System.Threading;
public static class W {
  [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Ri, B; }
  [StructLayout(LayoutKind.Sequential)] public struct P { public int X, Y; }
  delegate bool E(IntPtr h, IntPtr p);
  [DllImport("user32")] static extern bool SetProcessDpiAwarenessContext(IntPtr c);
  [DllImport("user32")] static extern bool EnumWindows(E e, IntPtr p);
  [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr h, out int p);
  [DllImport("user32", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32")] static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("user32")] static extern bool GetClientRect(IntPtr h, out R r);
  [DllImport("user32")] static extern bool ClientToScreen(IntPtr h, ref P p);
  [DllImport("user32")] static extern bool IsZoomed(IntPtr h);
  [DllImport("user32")] static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32")] static extern uint GetDpiForWindow(IntPtr h);
  [DllImport("user32")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32")] static extern IntPtr WindowFromPoint(P p);
  [DllImport("user32")] static extern IntPtr GetAncestor(IntPtr h, uint f);
  [DllImport("user32")] static extern void mouse_event(uint f, int x, int y, uint d, UIntPtr e);
  public static void Init() { SetProcessDpiAwarenessContext(new IntPtr(-4)); }
  public static IntPtr Find(int pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, _) => { int p; GetWindowThreadProcessId(h, out p); var s = new StringBuilder(64); GetClassName(h, s, 64);
      if (p == pid && s.ToString() == "FLUTTER_RUNNER_WIN32_WINDOW") { found = h; return false; } return true; }, IntPtr.Zero);
    return found; }
  static R Client(IntPtr h) { R c; GetClientRect(h, out c); P p = new P(); ClientToScreen(h, ref p);
    return new R { L = p.X, T = p.Y, Ri = p.X + c.Ri, B = p.Y + c.B }; }
  public static string Info(IntPtr h) { R r, c = Client(h); GetWindowRect(h, out r);
    return string.Format("{{\"window\":[{0},{1},{2},{3}],\"client\":[{4},{5},{6},{7}],\"zoomed\":{8},\"topmost\":{9},\"dpi\":{10}}}",
      r.L, r.T, r.Ri, r.B, c.L, c.T, c.Ri, c.B, IsZoomed(h) ? "true" : "false", (GetWindowLong(h, -20) & 8) != 0 ? "true" : "false", GetDpiForWindow(h)); }
  public static void Shot(IntPtr h, string file) { R c = Client(h);
    using (var b = new Bitmap(c.Ri - c.L, c.B - c.T)) { using (var g = Graphics.FromImage(b)) g.CopyFromScreen(c.L, c.T, 0, 0, b.Size); b.Save(file); } }
  static void Check(IntPtr h, int x, int y) { // 绝不点到别的程序
    if (GetAncestor(WindowFromPoint(new P { X = x, Y = y }), 2) != h) throw new Exception("another window is at " + x + "," + y); }
  public static void Move(int x, int y) { SetCursorPos(x - 6, y); Thread.Sleep(30); SetCursorPos(x, y); mouse_event(1, 0, 0, 0, UIntPtr.Zero); Thread.Sleep(30); }
  public static void Click(IntPtr h, int x, int y, int n) { Move(x, y); Check(h, x, y);
    for (int i = 0; i < n; i++) { mouse_event(2, 0, 0, 0, UIntPtr.Zero); Thread.Sleep(40); mouse_event(4, 0, 0, 0, UIntPtr.Zero); Thread.Sleep(90); } }
  public static void Drag(IntPtr h, int x, int y, int x2, int y2) { Move(x, y); Check(h, x, y); mouse_event(2, 0, 0, 0, UIntPtr.Zero);
    try { Thread.Sleep(60); for (int i = 1; i <= 30; i++) { SetCursorPos(x + (x2 - x) * i / 30, y + (y2 - y) * i / 30); Thread.Sleep(16); } Thread.Sleep(80); }
    finally { mouse_event(4, 0, 0, 0, UIntPtr.Zero); } }
}
'@
[W]::Init()
$h = [W]::Find($ProcessId)
if ($h -eq [IntPtr]::Zero) { throw 'window not found' }
switch ($Do) {
  'front' { [void][W]::SetForegroundWindow($h) }
  'maximize' { [void][W]::ShowWindow($h, 3) }
  'restore' { [void][W]::ShowWindow($h, 9) }
  'move' { [W]::Move($X, $Y) }
  'click' { [W]::Click($h, $X, $Y, 1) }
  'doubleclick' { [W]::Click($h, $X, $Y, 2) }
  'drag' { [W]::Drag($h, $X, $Y, $X2, $Y2) }
  'shot' { [W]::Shot($h, $Out) }
}
Start-Sleep -Milliseconds 120
[W]::Info($h)
