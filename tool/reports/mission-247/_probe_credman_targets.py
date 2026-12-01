"""Probe known CredMan targets; print presence + secret prefix only (no full secrets)."""
from __future__ import annotations

import subprocess
import sys


def probe(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredMan {{
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {{
    public uint Flags; public uint Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten; public uint CredentialBlobSize;
    public IntPtr CredentialBlob; public uint Persist; public uint AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }}
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern bool CredRead(string target, uint type, uint flags, out IntPtr cred);
  [DllImport("advapi32.dll", SetLastError=true)]
  public static extern void CredFree(IntPtr cred);
  public static string Probe(string target) {{
    IntPtr p;
    if (!CredRead(target, 1, 0, out p)) return "MISS:"+Marshal.GetLastWin32Error();
    try {{
      var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
      int len = (int)c.CredentialBlobSize;
      string prefix = "";
      if (len >= 4) {{
        int chars = Math.Min(len / 2, 10);
        prefix = Marshal.PtrToStringUni(c.CredentialBlob, chars) ?? "";
      }}
      return "OK user="+(c.UserName??"")+" blob_bytes="+len+" prefix="+prefix;
    }} finally {{ CredFree(p); }}
  }}
}}
"@
Write-Output ([CredMan]::Probe('{target}'))
"""
    try:
        out = subprocess.check_output(
            ["powershell", "-NoProfile", "-Command", ps],
            text=True,
            encoding="utf-8",
            errors="replace",
        ).strip()
    except subprocess.CalledProcessError as e:
        out = f"ERR:{e.returncode}"
    return out


TARGETS = [
    "FleaberProdPostgres",
    "FleaberStagingPostgres",
    "FleaberStripeTest",
    "FleaberStripeSecretTest",
    "FleaberStripeTEST",
    "StripeTestSecret",
    "fleaber-stripe-test",
    "FleaberOpsEnv",
    "FleaberStripe",
    "STRIPE_SECRET_KEY",
    "STRIPE_SECRET_KEY_TEST",
    "ops_stripe_test",
    "FleaberStripeLive",
    "FleaberLiveOpsEnv",
]


def main() -> int:
    for t in TARGETS:
        print(f"{t} -> {probe(t)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
