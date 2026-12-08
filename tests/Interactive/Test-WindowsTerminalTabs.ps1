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
        Write-Host 'Two live Windows Terminal tabs passed origin blocking and exact synthetic input.'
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
        [IO.File]::WriteAllText("$State/Assistant.ready", 'ready')
        Wait-FixtureFile 'Target.ready'
        $tab = $reader.Invoke($window)
        if (-not $tab) { throw 'The sibling tab did not expose a focused terminal pane.' }
        $password = ConvertTo-SecureString $sample -AsPlainText -Force
        try { Send-PAPassword -Password $password -TerminalWindow $window -ExpectedWindow $window -TabReader $reader -ExpectedTab $tab }
        finally { $password.Dispose() }
        [IO.File]::WriteAllText("$State/Assistant.passed", 'passed')
    }
    else {
        [IO.File]::WriteAllText("$State/Target.ready", 'ready')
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
