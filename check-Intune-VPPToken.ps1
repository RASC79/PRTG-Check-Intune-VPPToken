<#
.SYNOPSIS
    Ueberwacht das Ablaufdatum von Apple VPP Tokens in Microsoft Intune.

.DESCRIPTION
    Dieses Script authentifiziert sich per Application Registration gegen Microsoft Entra ID,
    ruft ueber Microsoft Graph die vorhandenen Apple VPP Tokens ab und wertet deren Ablaufdaten aus.

    Die Ausgabe erfolgt im JSON-Format fuer einen PRTG EXE/Script Advanced Sensor.
    Ueberwacht werden insbesondere:
        - Tage bis zum fruehesten Ablauf
        - Stunden bis zum fruehesten Ablauf
        - Anzahl vorhandener Tokens
        - Anzahl Tokens im Warning-, Critical- oder Expired-Status
        - Optional: Tage seit letztem Sync
        - Optional: Tage seit letzter Token-Aktualisierung

.PURPOSE
    Fruehzeitige Erkennung ablaufender oder abgelaufener Apple VPP Tokens, um
    Probleme bei der App-Bereitstellung ueber Apple Business Manager / Apple School Manager
    in Intune zu vermeiden.

.AUTHOR
    RASC79

.COMPANY
    <Company Name>

.VERSION
    1.0.0

.DATE
    2026-03-25

.REQUIREMENTS
    - PRTG Network Monitor mit EXE/Script Advanced Sensor
    - PowerShell auf dem Probe- oder Core-Server
    - Internetzugriff auf login.microsoftonline.com und graph.microsoft.com
    - Microsoft Entra App Registration
    - Microsoft Graph Application Permission:
        DeviceManagementServiceConfig.Read.All
    - Admin Consent fuer die App Registration
    - Aktiver Microsoft Intune Tenant

.NOTES
    Verwendet derzeit den Microsoft Graph beta Endpoint fuer vppTokens.
    Die JSON-Ausgabe ist bewusst ASCII-sicher aufbereitet, um Codepage-Probleme
    in PRTG zu vermeiden.

.CHANGELOG
    1.0.0 - Initiale produktive Version zur Ueberwachung von Intune VPP Tokens
#>

param(
    [string]$TenantId,
    [string]$ClientId,
    [string]$ClientSecret,
    [int]$WarningDays = 30,
    [int]$ErrorDays = 7
)

$ErrorActionPreference = 'Stop'

function Convert-ToPrtgSafeText {
    param(
        [string]$Text
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return ""
    }

    $Text = $Text -replace "`r|`n", ' '
    $Text = $Text -replace '[^\x20-\x7E]', '?'
    $Text = ($Text -replace '\s+', ' ').Trim()

    return $Text
}

function Write-PrtgResult {
    param(
        [string]$Text,
        [array]$Results
    )

    $Text = Convert-ToPrtgSafeText -Text $Text

    $output = @{
        prtg = @{
            text   = $Text
            result = $Results
        }
    }

    Write-Output ($output | ConvertTo-Json -Depth 10 -Compress)
    exit 0
}

function Write-PrtgError {
    param(
        [string]$Text
    )

    $Text = Convert-ToPrtgSafeText -Text $Text

    $output = @{
        prtg = @{
            error = 1
            text  = $Text
        }
    }

    Write-Output ($output | ConvertTo-Json -Depth 10 -Compress)
    exit 1
}

function Get-ErrorDetails {
    param(
        [System.Management.Automation.ErrorRecord]$Err
    )

    $message = $Err.Exception.Message

    try {
        $response = $Err.Exception.Response
        if ($null -ne $response) {
            $stream = $response.GetResponseStream()
            if ($null -ne $stream) {
                $reader = New-Object System.IO.StreamReader($stream)
                $body = $reader.ReadToEnd()

                if (-not [string]::IsNullOrWhiteSpace($body)) {
                    try {
                        $json = $body | ConvertFrom-Json

                        if ($json.error_description) {
                            return "$($json.error): $($json.error_description)"
                        }

                        if ($json.error.message) {
                            return $json.error.message
                        }

                        if ($json.error.code -and $json.error.message) {
                            return "$($json.error.code): $($json.error.message)"
                        }

                        return ($body -replace "`r|`n", ' ').Trim()
                    }
                    catch {
                        return ($body -replace "`r|`n", ' ').Trim()
                    }
                }
            }
        }
    }
    catch {
    }

    return ($message -replace "`r|`n", ' ').Trim()
}

function Get-GraphToken {
    param(
        [string]$TenantId,
        [string]$ClientId,
        [string]$ClientSecret
    )

    $tokenUri = "https://login.microsoftonline.com/$TenantId/oauth2/v2.0/token"

    $tokenBody = "client_id=$([uri]::EscapeDataString($ClientId))&" +
                 "client_secret=$([uri]::EscapeDataString($ClientSecret))&" +
                 "scope=$([uri]::EscapeDataString('https://graph.microsoft.com/.default'))&" +
                 "grant_type=client_credentials"

    Invoke-RestMethod `
        -Method Post `
        -Uri $tokenUri `
        -Body $tokenBody `
        -ContentType "application/x-www-form-urlencoded"
}

try {
    if ([string]::IsNullOrWhiteSpace($TenantId)) {
        Write-PrtgError "TenantId fehlt."
    }

    if ([string]::IsNullOrWhiteSpace($ClientId)) {
        Write-PrtgError "ClientId fehlt."
    }

    if ([string]::IsNullOrWhiteSpace($ClientSecret)) {
        Write-PrtgError "ClientSecret fehlt."
    }

    if ($WarningDays -lt 1) {
        Write-PrtgError "WarningDays muss groesser als 0 sein."
    }

    if ($ErrorDays -lt 1) {
        Write-PrtgError "ErrorDays muss groesser als 0 sein."
    }

    if ($ErrorDays -ge $WarningDays) {
        Write-PrtgError "ErrorDays muss kleiner als WarningDays sein."
    }

    $tokenResponse = Get-GraphToken -TenantId $TenantId -ClientId $ClientId -ClientSecret $ClientSecret

    if (-not $tokenResponse.access_token) {
        Write-PrtgError "Kein Access Token von Microsoft Entra erhalten."
    }

    $headers = @{
        Authorization = "Bearer $($tokenResponse.access_token)"
        Accept        = "application/json"
    }

    $uri = "https://graph.microsoft.com/beta/deviceAppManagement/vppTokens"
    $response = Invoke-RestMethod -Method Get -Uri $uri -Headers $headers

    if (-not $response.value) {
        Write-PrtgError "Keine VPP Tokens gefunden."
    }

    $nowUtc = (Get-Date).ToUniversalTime()
    $tokenObjects = @()

    foreach ($item in $response.value) {
        if (-not $item.expirationDateTime) {
            continue
        }

        $expiryUtc = [datetime]::Parse($item.expirationDateTime).ToUniversalTime()
        $daysLeft  = [math]::Floor(($expiryUtc - $nowUtc).TotalDays)
        $hoursLeft = [math]::Floor(($expiryUtc - $nowUtc).TotalHours)

        $lastSyncDays = $null
        if ($item.lastSyncDateTime) {
            $lastSyncUtc = [datetime]::Parse($item.lastSyncDateTime).ToUniversalTime()
            $lastSyncDays = [math]::Floor(($nowUtc - $lastSyncUtc).TotalDays)
        }

        $daysSinceLastModified = $null
        if ($item.lastModifiedDateTime) {
            $modifiedUtc = [datetime]::Parse($item.lastModifiedDateTime).ToUniversalTime()
            $daysSinceLastModified = [math]::Floor(($nowUtc - $modifiedUtc).TotalDays)
        }

        $tokenObjects += [pscustomobject]@{
            Id                    = $item.id
            DisplayName           = if ($item.displayName) { $item.displayName } else { 'n/a' }
            AppleId               = if ($item.appleId) { $item.appleId } else { 'n/a' }
            OrganizationName      = if ($item.organizationName) { $item.organizationName } else { 'n/a' }
            LocationName          = if ($item.locationName) { $item.locationName } else { 'n/a' }
            State                 = if ($item.state) { $item.state } else { 'unknown' }
            LastSyncStatus        = if ($item.lastSyncStatus) { $item.lastSyncStatus } else { 'unknown' }
            ExpiryUtc             = $expiryUtc
            DaysLeft              = $daysLeft
            HoursLeft             = $hoursLeft
            LastSyncDays          = $lastSyncDays
            DaysSinceLastModified = $daysSinceLastModified
        }
    }

    if (-not $tokenObjects -or $tokenObjects.Count -eq 0) {
        Write-PrtgError "Tokens gefunden, aber kein expirationDateTime verfuegbar."
    }

    $sorted = $tokenObjects | Sort-Object DaysLeft
    $worstToken = $sorted | Select-Object -First 1

    $expiredCount  = ($tokenObjects | Where-Object { $_.DaysLeft -lt 0 }).Count
    $warningCount  = ($tokenObjects | Where-Object { $_.DaysLeft -ge 0 -and $_.DaysLeft -le $WarningDays }).Count
    $criticalCount = ($tokenObjects | Where-Object { $_.DaysLeft -ge 0 -and $_.DaysLeft -le $ErrorDays }).Count
    $tokenCount    = $tokenObjects.Count

    $statusPrefix = if ($worstToken.DaysLeft -lt 0) {
        "VPP token expired"
    }
    elseif ($worstToken.DaysLeft -le $ErrorDays) {
        "VPP token critical"
    }
    elseif ($worstToken.DaysLeft -le $WarningDays) {
        "VPP token warning"
    }
    else {
        "VPP token OK"
    }

    $statusText = "{0}: earliest expiry in {1} days | Apple ID: {2} | Token: {3} | Org: {4} | Location: {5} | Expiry: {6} UTC | State: {7} | Sync: {8} | Total tokens: {9} | Warning: {10} | Critical: {11} | Expired: {12}" -f `
        $statusPrefix,
        $worstToken.DaysLeft,
        $worstToken.AppleId,
        $worstToken.DisplayName,
        $worstToken.OrganizationName,
        $worstToken.LocationName,
        $worstToken.ExpiryUtc.ToString("yyyy-MM-dd HH:mm:ss"),
        $worstToken.State,
        $worstToken.LastSyncStatus,
        $tokenCount,
        $warningCount,
        $criticalCount,
        $expiredCount

    $results = @(
        @{
            channel         = "Days Until Earliest Expiry"
            value           = $worstToken.DaysLeft
            unit            = "Count"
            float           = 0
            LimitMode       = 1
            LimitMinWarning = $WarningDays
            LimitMinError   = $ErrorDays
        },
        @{
            channel = "Hours Until Earliest Expiry"
            value   = $worstToken.HoursLeft
            unit    = "Count"
            float   = 0
        },
        @{
            channel = "VPP Token Count"
            value   = $tokenCount
            unit    = "Count"
            float   = 0
        },
        @{
            channel = "Tokens In Warning"
            value   = $warningCount
            unit    = "Count"
            float   = 0
        },
        @{
            channel = "Tokens Critical"
            value   = $criticalCount
            unit    = "Count"
            float   = 0
        },
        @{
            channel = "Tokens Expired"
            value   = $expiredCount
            unit    = "Count"
            float   = 0
        }
    )

    if ($null -ne $worstToken.LastSyncDays) {
        $results += @{
            channel = "Days Since Last Sync"
            value   = $worstToken.LastSyncDays
            unit    = "Count"
            float   = 0
        }
    }

    if ($null -ne $worstToken.DaysSinceLastModified) {
        $results += @{
            channel = "Days Since Token Update"
            value   = $worstToken.DaysSinceLastModified
            unit    = "Count"
            float   = 0
        }
    }

    Write-PrtgResult -Text $statusText -Results $results
}
catch {
    $details = Get-ErrorDetails -Err $_
    Write-PrtgError $details
}