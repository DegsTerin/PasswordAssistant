Set-StrictMode -Version Latest

$nativeSource = @'
using System;
using System.ComponentModel;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Security;

namespace PasswordAssistant.Native
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    internal struct NativeCredential
    {
        public UInt32 Flags;
        public UInt32 Type;
        public string TargetName;
        public string Comment;
        public Int64 LastWritten;
        public UInt32 CredentialBlobSize;
        public IntPtr CredentialBlob;
        public UInt32 Persist;
        public UInt32 AttributeCount;
        public IntPtr Attributes;
        public string TargetAlias;
        public string UserName;
    }

    public sealed class CredentialResult
    {
        public string UserName { get; private set; }
        public SecureString Password { get; private set; }

        public CredentialResult(string userName, SecureString password)
        {
            UserName = userName;
            Password = password;
        }
    }

    public static class CredentialManager
    {
        private const UInt32 GenericCredential = 1;
        private const UInt32 LocalMachinePersistence = 2;
        private const Int32 ErrorNotFound = 1168;
        private const UInt32 MaximumCredentialBlobSize = 2560;

        [DllImport("Advapi32.dll", EntryPoint = "CredWriteW", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool CredWrite(ref NativeCredential credential, UInt32 flags);

        [DllImport("Advapi32.dll", EntryPoint = "CredReadW", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool CredRead(string targetName, UInt32 type, UInt32 flags, out IntPtr credential);

        [DllImport("Advapi32.dll", EntryPoint = "CredDeleteW", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool CredDelete(string targetName, UInt32 type, UInt32 flags);

        [DllImport("Advapi32.dll", SetLastError = false)]
        private static extern void CredFree(IntPtr buffer);

        [DllImport("Advapi32.dll", EntryPoint = "CredEnumerateW", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool CredEnumerate(string filter, UInt32 flags, out UInt32 count, out IntPtr entries);

        public static (int Missing, int Unindexed) CompareIndex(string[] targets)
        {
            var missing = new HashSet<string>(targets, StringComparer.OrdinalIgnoreCase);
            int unindexed = 0;
            if (!CredEnumerate("PasswordAssistant:*", 0, out uint count, out IntPtr entries))
            {
                int error = Marshal.GetLastWin32Error();
                if (error == ErrorNotFound) return (missing.Count, 0);
                throw new Win32Exception(error, "Windows Credential Manager could not check the application entries.");
            }
            try
            {
                // Read only the type and target name. Do not materialise credential blobs.
                int typeOffset = Marshal.OffsetOf<NativeCredential>(nameof(NativeCredential.Type)).ToInt32();
                int nameOffset = Marshal.OffsetOf<NativeCredential>(nameof(NativeCredential.TargetName)).ToInt32();
                for (int i = 0; i < count; i++)
                {
                    var entry = Marshal.ReadIntPtr(entries, checked(i * IntPtr.Size));
                    if (Marshal.ReadInt32(entry, typeOffset) != GenericCredential) continue;
                    string name = Marshal.PtrToStringUni(Marshal.ReadIntPtr(entry, nameOffset));
                    if (!missing.Remove(name)) unindexed++;
                }
                return (missing.Count, unindexed);
            }
            finally { CredFree(entries); }
        }

        private static void ValidateTargetName(string targetName)
        {
            if (String.IsNullOrWhiteSpace(targetName) || !targetName.StartsWith("PasswordAssistant:", StringComparison.OrdinalIgnoreCase) ||
                targetName.Length == "PasswordAssistant:".Length || Array.Exists(targetName.ToCharArray(), Char.IsControl))
                throw new ArgumentException("The credential target must belong to PasswordAssistant.", "targetName");

            if (targetName.Length > 32767)
                throw new ArgumentOutOfRangeException("targetName", "The credential target name is too long.");
        }

        public static void Write(string targetName, string userName, SecureString password)
        {
            ValidateTargetName(targetName);

            if (password == null)
                throw new ArgumentNullException("password");

            if (password.Length == 0 || password.Length > MaximumCredentialBlobSize / 2)
                throw new ArgumentOutOfRangeException("password", "Use a password of 1 to 1280 UTF-16 code units.");

            IntPtr passwordPointer = IntPtr.Zero;

            try
            {
                passwordPointer = Marshal.SecureStringToBSTR(password);
                UInt32 passwordSize = checked((UInt32)(password.Length * 2));

                NativeCredential credential = new NativeCredential();
                credential.Type = GenericCredential;
                credential.TargetName = targetName;
                credential.UserName = userName ?? String.Empty;
                credential.CredentialBlob = passwordPointer;
                credential.CredentialBlobSize = passwordSize;
                credential.Persist = LocalMachinePersistence;

                if (!CredWrite(ref credential, 0))
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "Windows Credential Manager could not save the credential.");
            }
            finally
            {
                if (passwordPointer != IntPtr.Zero)
                    Marshal.ZeroFreeBSTR(passwordPointer);
            }
        }

        public static CredentialResult Read(string targetName, bool includePassword = true)
        {
            ValidateTargetName(targetName);

            IntPtr credentialPointer = IntPtr.Zero;

            try
            {
                if (!CredRead(targetName, GenericCredential, 0, out credentialPointer))
                {
                    int errorCode = Marshal.GetLastWin32Error();

                    if (errorCode == ErrorNotFound)
                        return null;

                    throw new Win32Exception(errorCode, "Windows Credential Manager could not read the credential.");
                }

                NativeCredential credential = (NativeCredential)Marshal.PtrToStructure(
                    credentialPointer,
                    typeof(NativeCredential)
                );

                if (credential.CredentialBlobSize > MaximumCredentialBlobSize ||
                    credential.CredentialBlobSize % 2 != 0)
                    throw new InvalidOperationException("The stored credential has an invalid password payload.");

                if (!includePassword)
                    return new CredentialResult(credential.UserName, null);

                int characterCount = checked((int)(credential.CredentialBlobSize / 2));
                SecureString password = new SecureString();

                for (int index = 0; index < characterCount; index++)
                {
                    char character = (char)Marshal.ReadInt16(credential.CredentialBlob, index * 2);
                    password.AppendChar(character);
                }

                password.MakeReadOnly();
                return new CredentialResult(credential.UserName, password);
            }
            finally
            {
                if (credentialPointer != IntPtr.Zero)
                    CredFree(credentialPointer);
            }
        }

        public static bool Delete(string targetName)
        {
            ValidateTargetName(targetName);

            if (CredDelete(targetName, GenericCredential, 0))
                return true;

            int errorCode = Marshal.GetLastWin32Error();

            if (errorCode == ErrorNotFound)
                return false;

            throw new Win32Exception(errorCode, "Windows Credential Manager could not delete the credential.");
        }
    }
}
'@

if (-not ('PasswordAssistant.Native.CredentialManager' -as [type])) {
    Add-Type -TypeDefinition $nativeSource -Language CSharp -ErrorAction Stop
}

function Set-PAStoredCredential {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $TargetName,

        [AllowEmptyString()]
        [string] $UserName = '',

        [Parameter(Mandatory)]
        [System.Security.SecureString] $Password
    )

    if ($PSCmdlet.ShouldProcess($TargetName, 'Store credential password')) {
        [PasswordAssistant.Native.CredentialManager]::Write($TargetName, $UserName, $Password)
    }
}

function Get-PAStoredCredential {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $TargetName,
        [switch] $InfoOnly
    )

    $credential = [PasswordAssistant.Native.CredentialManager]::Read($TargetName, -not $InfoOnly)

    if ($null -eq $credential) {
        return $null
    }

    [pscustomobject]@{
        TargetName = $TargetName
        UserName   = $credential.UserName
        Password   = $credential.Password
    }
}

function Remove-PAStoredCredential {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $TargetName
    )

    if ($PSCmdlet.ShouldProcess($TargetName, 'Delete stored credential')) {
        [PasswordAssistant.Native.CredentialManager]::Delete($TargetName)
    }
}

Export-ModuleMember -Function @(
    'Set-PAStoredCredential'
    'Get-PAStoredCredential'
    'Remove-PAStoredCredential'
)
