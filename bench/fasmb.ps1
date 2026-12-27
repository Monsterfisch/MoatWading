param($f)
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public class F {
  [DllImport(@"H:\steam\steamapps\common\Stronghold Crusader Extreme UCP3 new\ucp\code\vendor\fasm\fasm.dll", CallingConvention=CallingConvention.StdCall)]
  public static extern int fasm_Assemble(byte[] s, byte[] m, int size, short passes, IntPtr pipe);
}
'@
$mem = New-Object byte[] 64000
$src = [Text.Encoding]::ASCII.GetBytes([IO.File]::ReadAllText($f) + [char]0)
$r = [F]::fasm_Assemble($src, $mem, 64000, 100, [IntPtr]::Zero)
"result $r"
if ($r -eq 0) { $len = [BitConverter]::ToInt32($mem, 4); $ptr = [BitConverter]::ToInt32($mem, 8); "len $len" }
if ($r -eq 0) { $o = New-Object byte[] $len;  [Runtime.InteropServices.Marshal]::Copy([IntPtr]$ptr,$o,0,$len); [IO.File]::WriteAllBytes($f + ".bin", $o) }
