#requires -Version 7.4
[CmdletBinding()]
param(
    [string] $TerminalExe,
    [ValidateSet('Controller','Assistant','Target')] [string] $Role = 'Controller',
    [string] $State
)

$ErrorActionPreference = 'Stop'
$sample = 'TabTest42'
function Wait-FixtureFile([string] $Name) {
    $deadline = [datetime]::UtcNow.AddSeconds(30)
    while (-not (Test-Path -LiteralPath (Join-Path $State $Name))) {
        foreach ($failure in 'Assistant.error','Target.error') {
            $path = Join-Path $State $failure
            if (Test-Path -LiteralPath $path) { throw (Get-Content -LiteralPath $path -Raw) }
        }
        if ([datetime]::UtcNow -gt $deadline) { throw "Timed out waiting for $Name." }
        Start-Sleep -Milliseconds 100
    }
}

if ($Role -eq 'Controller') {
    $State = [IO.Directory]::CreateTempSubdirectory('pa-tabs-').FullName
    $windowName = [guid]::NewGuid().ToString('N')
    $pwshPath = (Get-Process -Id $PID).Path
    try {
        foreach ($child in 'Assistant','Target') {
            # Deliberately use identical titles. Every process exits on its own deadline.
            $command = '-w {0} new-tab --title Same --suppressApplicationTitle "{1}" -NoProfile -File "{2}" -Role {3} -State "{4}"' -f $windowName,$pwshPath,$PSCommandPath,$child,$State
            Start-Process -FilePath $TerminalExe -ArgumentList $command
            Wait-FixtureFile "$child.ready"
        }
        Wait-FixtureFile 'Target.passed'
        Wait-FixtureFile 'Assistant.passed'
        Write-Host 'Two live Windows Terminal tabs passed origin blocking, global hotkey capture and exact synthetic input.'
    }
    finally {
        if (Test-Path -LiteralPath "$State/Target.passed") { Remove-Item -LiteralPath $State -Recurse -Force }
    }
    return
}

try {
    if ($Role -eq 'Assistant') {
        Import-Module "$PSScriptRoot/../../src/Modules/Input/KeyboardInput.psm1"
        $window = Get-PAActiveWindow
        $reader = Get-PATerminalTabReader -Window $window
        if ($null -eq $reader) { throw 'The interactive fixture could not identify the assistant tab.' }
        if ($reader.Invoke($window)) { throw 'The assistant tab was accepted as a target.' }
        Import-Module "$PSScriptRoot/../../src/Modules/Hotkeys/GlobalHotkeyListener.psm1"
        # F23 exercises the real WM_HOTKEY queue without borrowing a user's shortcut.
        $listener = Start-PAGlobalHotkeyListener -Ids @(1) -Modifiers @(0) -VirtualKeys @(0x86) -TabReader $reader -Confirm:$false
        try {
            [IO.File]::WriteAllText("$State/Assistant.ready", 'ready')
            Wait-FixtureFile 'Target.ready'
            if (-not $reader.Invoke($window)) { throw 'The sibling tab did not expose a focused terminal pane.' }
            [IO.File]::WriteAllText("$State/Target.verified", 'verified')
            $deadline = [datetime]::UtcNow.AddSeconds(10)
            $id = 0
            $capturedWindow = [IntPtr]::Zero
            $tab = ''
            while (-not $listener.TryDequeue([ref]$id, [ref]$capturedWindow, [ref]$tab)) {
                if ([datetime]::UtcNow -gt $deadline) { throw 'The listener did not receive the test shortcut.' }
                Start-Sleep -Milliseconds 10
            }
            if ($id -ne 1 -or $capturedWindow -ne $window -or -not $tab) { throw 'The shortcut did not capture the target tab.' }
            Wait-PAHotkeyKeysReleased -PrimaryVirtualKey 0x86
            $password = ConvertTo-SecureString $sample -AsPlainText -Force
            try { Send-PAPassword -Password $password -TerminalWindow $window -ExpectedWindow $capturedWindow -TabReader $reader -ExpectedTab $tab }
            finally { $password.Dispose() }
        }
        finally { $listener.Dispose() }
        [IO.File]::WriteAllText("$State/Assistant.passed", 'passed')
    }
    else {
        Add-Type -Name TestShortcut -Namespace TabFixture -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern void keybd_event(byte key, byte scan, uint flags, System.UIntPtr extra);
'@
        [IO.File]::WriteAllText("$State/Target.ready", 'ready')
        Wait-FixtureFile 'Target.verified'
        [TabFixture.TestShortcut]::keybd_event(0x86, 0, 0, [UIntPtr]::Zero)
        [TabFixture.TestShortcut]::keybd_event(0x86, 0, 2, [UIntPtr]::Zero)
        $received = ''
        $deadline = [datetime]::UtcNow.AddSeconds(20)
        while ($received.Length -lt $sample.Length -and [datetime]::UtcNow -lt $deadline) {
            if ([Console]::KeyAvailable) { $received += [Console]::ReadKey($true).KeyChar }
            else { Start-Sleep -Milliseconds 20 }
        }
        if ($received -cne $sample) { throw 'The target did not receive the exact synthetic text.' }
        Wait-FixtureFile 'Assistant.passed'
        [IO.File]::WriteAllText("$State/Target.passed", 'passed')
    }
}
catch {
    [IO.File]::WriteAllText("$State/$Role.error", $_.Exception.Message)
    throw
}
