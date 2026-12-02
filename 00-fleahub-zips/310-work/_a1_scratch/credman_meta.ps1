$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class CredManMeta310 {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {
    public uint Flags; public uint Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten; public uint CredentialBlobSize;
    public IntPtr CredentialBlob; public uint Persist; public uint AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern bool CredRead(string target, uint type, uint flags, out IntPtr cred);
  [DllImport("advapi32.dll", SetLastError=true)]
  public static extern void CredFree(IntPtr cred);
  public static string[] Meta(string target) {
    IntPtr p;
    if (!CredRead(target, 1, 0, out p))
      throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
    try {
      var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
      int blobLen = (int)c.CredentialBlobSize;
      return new string[] { c.UserName ?? "", blobLen.ToString(), (blobLen > 0).ToString() };
    } finally { CredFree(p); }
  }
}
"@
$targets = @(
  'FleaberProdPostgres',
  'FleaberC3AuditorRo',
  'FleaberStripeSecretLive',
  'FleaberStripeSecretTest',
  'FleaberStripeWebhookTest',
  'FleaberStripeWebhookLive',
  'FleaberStripeWebhookLiveConnect'
)
foreach ($t in $targets) {
  try {
    $r = [CredManMeta310]::Meta($t)
    Write-Output ("OK target={0} user={1} blob_bytes={2} has_secret={3}" -f $t, $r[0], $r[1], $r[2])
  } catch {
    Write-Output ("MISS target={0} err={1}" -f $t, $_.Exception.Message)
  }
}
