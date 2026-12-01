"""List CredMan target names matching Fleaber/Stripe (no secrets printed)."""
from __future__ import annotations

import subprocess
import sys

PS = r"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class CredManList {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {
    public uint Flags; public uint Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten; public uint CredentialBlobSize;
    public IntPtr CredentialBlob; public uint Persist; public uint AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern bool CredEnumerate(string filter, int flag, out int count, out IntPtr creds);
  [DllImport("advapi32.dll", SetLastError=true)]
  public static extern void CredFree(IntPtr buffer);
  public static string List(string filter) {
    int count; IntPtr p;
    if (!CredEnumerate(filter, 0, out count, out p))
      return "ERR:" + Marshal.GetLastWin32Error();
    try {
      var sb = new StringBuilder();
      for (int i = 0; i < count; i++) {
        var ptr = Marshal.ReadIntPtr(p, i * IntPtr.Size);
        var c = (CREDENTIAL)Marshal.PtrToStructure(ptr, typeof(CREDENTIAL));
        sb.AppendLine((c.TargetName ?? "") + " | user=" + (c.UserName ?? ""));
      }
      return sb.ToString();
    } finally { CredFree(p); }
  }
}
"@
Write-Output "=== *Fleaber* ==="
[CredManList]::List("*Fleaber*")
Write-Output "=== *Stripe* ==="
[CredManList]::List("*Stripe*")
Write-Output "=== *stripe* ==="
[CredManList]::List("*stripe*")
Write-Output "=== *ops* ==="
[CredManList]::List("*ops*")
"""

def main() -> int:
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", PS],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    sys.stdout.write(out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
