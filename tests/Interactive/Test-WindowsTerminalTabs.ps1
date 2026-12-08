#requires -Version 7.4
[CmdletBinding()]
param(
    [string] $TerminalExe,
    [ValidateSet('Controller','Assistant','Target','Switch')] [string] $Role = 'Controller',
    [string] $State,
    [switch] $SecondWindow
)

$ErrorActionPreference = 'Stop'
$sample = 'TabTest42'
function Wait-FixtureFile([string] $Name) {
    $deadline = [datetime]::UtcNow.AddSeconds(30)
    while (-not (Test-Path -LiteralPath (Join-Path $State $Name))) {
        foreach ($failure in 'Assistant.error','Target.error','Switch.error') {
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
        $roles = @('Assistant','Target')
        if ($SecondWindow) { $roles += 'Switch' }
        foreach ($child in $roles) {
            if ($child -eq 'Target' -and $SecondWindow) { $windowName = [guid]::NewGuid().ToString('N') }
            if ($child -eq 'Switch') { Wait-FixtureFile 'Target.received' }
            # Deliberately use identical titles. Every process exits on its own deadline.
            $command = '-w {0} new-tab --title Same --suppressApplicationTitle "{1}" -NoProfile -File "{2}" -Role {3} -State "{4}"' -f $windowName,$pwshPath,$PSCommandPath,$child,$State
            if ($SecondWindow) { $command += ' -SecondWindow' }
            Start-Process -FilePath $TerminalExe -ArgumentList $command
            Wait-FixtureFile "$child.ready"
        }
        Wait-FixtureFile 'Target.passed'
        Wait-FixtureFile 'Assistant.passed'
        if ($SecondWindow) { Wait-FixtureFile 'Switch.passed' }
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
        # Exercise the combination used by the normal menu on the isolated CI desktop.
        $listener = Start-PAGlobalHotkeyListener -Ids @(1) -Modifiers @(7) -VirtualKeys @(0x4C) -TabReader $reader -Confirm:$false
        try {
            [IO.File]::WriteAllText("$State/Assistant.ready", 'ready')
            Wait-FixtureFile 'Target.ready'
            $destination = Get-PAActiveWindow
            if (($destination -ne $window) -ne $SecondWindow.IsPresent) { throw 'Unexpected destination window.' }
            # The marker is written to the assistant console while the target is
            # in front. A new activation must not mistake the target for its origin.
            try {
                $null = Get-PATerminalTabReader -Window $destination
                throw 'An unverified terminal origin was accepted.'
            }
            catch [PasswordAssistant.Input.PasswordFocusException] { }
            if (-not $reader.Invoke($destination)) { throw 'The sibling tab did not expose a focused terminal pane.' }
            [IO.File]::WriteAllText("$State/Target.verified", 'verified')
            $deadline = [datetime]::UtcNow.AddSeconds(10)
            $id = 0
            $capturedWindow = [IntPtr]::Zero
            $tab = ''
            while (-not $listener.TryDequeue([ref]$id, [ref]$capturedWindow, [ref]$tab)) {
                if ([datetime]::UtcNow -gt $deadline) { throw 'The listener did not receive the test shortcut.' }
                Start-Sleep -Milliseconds 10
            }
            if ($id -ne 1 -or $capturedWindow -ne $destination -or -not $tab) { throw 'The shortcut did not capture the target tab.' }
            $password = ConvertTo-SecureString $sample -AsPlainText -Force
            try {
                Send-PAPassword -Password $password -TerminalWindow $window -ExpectedWindow $capturedWindow -TabReader $reader -ExpectedTab $tab -HotkeyActivation
            }
            finally { $password.Dispose() }
            if ($SecondWindow) {
                Wait-FixtureFile 'Switch.ready'
                $empty = [Security.SecureString]::new()
                try {
                    Send-PAPassword -Password $empty -TerminalWindow $window -ExpectedWindow $capturedWindow -TabReader $reader -ExpectedTab $tab
                    throw 'A different tab was accepted.'
                }
                catch [PasswordAssistant.Input.PasswordFocusException] {
                    if ((Get-PAActiveWindow) -ne $capturedWindow) { throw 'The test switched windows instead of tabs.' }
                }
                finally { $empty.Dispose() }
            }
        }
        finally { $listener.Dispose() }
        [IO.File]::WriteAllText("$State/Assistant.passed", 'passed')
    }
    elseif ($Role -eq 'Switch') {
        [IO.File]::WriteAllText("$State/Switch.ready", 'ready')
        Wait-FixtureFile 'Assistant.passed'
        [IO.File]::WriteAllText("$State/Switch.passed", 'passed')
    }
    else {
        Add-Type -Name TestShortcut -Namespace TabFixture -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern void keybd_event(byte key, byte scan, uint flags, System.UIntPtr extra);
'@
        [IO.File]::WriteAllText("$State/Target.ready", 'ready')
        Wait-FixtureFile 'Target.verified'
        foreach ($key in 0x11,0x12,0x10,0x4C) { [TabFixture.TestShortcut]::keybd_event($key, 0, 0, [UIntPtr]::Zero) }
        try {
            $received = ''
            $deadline = [datetime]::UtcNow.AddSeconds(20)
            while ($received.Length -lt $sample.Length -and [datetime]::UtcNow -lt $deadline) {
                if ([Console]::KeyAvailable) { $received += [Console]::ReadKey($true).KeyChar }
                else { Start-Sleep -Milliseconds 20 }
            }
            if ($received -cne $sample) { throw 'The target did not receive the exact synthetic text before the shortcut was released.' }
        }
        finally {
            foreach ($key in 0x4C,0x10,0x12,0x11) {
                [TabFixture.TestShortcut]::keybd_event($key, 0, 2, [UIntPtr]::Zero)
            }
        }
        [IO.File]::WriteAllText("$State/Target.received", 'received')
        Wait-FixtureFile 'Assistant.passed'
        [IO.File]::WriteAllText("$State/Target.passed", 'passed')
    }
}
catch {
    [IO.File]::WriteAllText("$State/$Role.error", $_.Exception.Message)
    throw
}
