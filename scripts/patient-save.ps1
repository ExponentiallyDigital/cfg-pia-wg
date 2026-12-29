# Saves over a file that another program is reading: on Windows such a save is refused, so it is tried again (ID-1331).
# scripts/patient_save.py says why. Dot-source this file, then: Save-Patiently { [IO.File]::WriteAllText($path, $text) }

function Save-Patiently {
    param([scriptblock]$Save, [double]$WaitSeconds = 5)
    $until = (Get-Date).AddSeconds($WaitSeconds)
    while ($true) {
        try {
            & $Save
            return
        } catch {
            # A .NET call's own error is inside the one PowerShell reports.
            $cause = $_.Exception.GetBaseException()
            $refused = $cause -is [System.IO.IOException] -or $cause -is [System.UnauthorizedAccessException]
            if (-not $refused -or (Get-Date) -ge $until) { throw }
        }
        Start-Sleep -Milliseconds 50
    }
}
