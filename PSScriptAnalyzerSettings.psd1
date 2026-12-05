@{
    Severity = @(
        'Error'
        'Warning'
    )

    ExcludeRules = @()

    Rules = @{
        PSUseCompatibleSyntax = @{
            Enable = $true
            TargetVersions = @(
                '7.4'
            )
        }

        PSUseConsistentWhitespace = @{
            Enable = $true
        }

        PSUseConsistentIndentation = @{
            Enable = $true
            IndentationSize = 4
            Kind = 'space'
        }

        PSAlignAssignmentStatement = @{
            Enable = $true
            CheckHashtable = $true
        }
    }
}
