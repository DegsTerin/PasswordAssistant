@{
    Severity = @(
        'Error'
        'Warning'
    )

    ExcludeRules = @(
        # Write-Host is intentional for the interactive terminal interface.
        'PSAvoidUsingWriteHost'
    )

    Rules = @{
        PSUseCompatibleSyntax = @{
            Enable = $true
            TargetVersions = @(
                '7.4'
            )
        }
    }
}
