<#
.SYNOPSIS
    Logs when the router's web interface changes its mind about whether one device is online (ID-165).

.DESCRIPTION
    The web interface's client list is filled from the router's `appGet.cgi?hook=get_clientlist()`,
    the same call the ASUS Router phone app makes. This logs in the way that app does, asks every few
    seconds, and prints a line only when the device's `isOnline` changes, with the time. Run it beside
    scripts/presence-probe.sh on the router, and the two logs say which router source follows the
    web interface, with nobody watching a screen.

    Reads only. Changes nothing on the router. The password is asked for when it starts and is never
    written anywhere.

    The router signs its own certificate, so nothing else vouches for it (ID-945). Give the script that
    certificate's SHA-256 fingerprint, and it sends the login only over a connection that presents it.
    Run it once without one and it prints the fingerprint it was offered, and stops before it asks for
    the login. Compare that with the one your browser shows (the padlock, then the certificate) while
    you're connected to the router by cable or your own Wi-Fi.

    Stop it with Ctrl+C. It logs out on the way.

.PARAMETER Router
    The web interface's address as you open it in a browser, e.g. https://192.168.1.1:8443. It must be
    https: over http the login would cross the network in the clear.

.PARAMETER Mac
    The device's MAC address, as DEVICES shows it.

.PARAMETER Thumbprint
    The SHA-256 fingerprint of the router's certificate, with or without colons. Without it the script
    prints the one it was offered and stops.

.PARAMETER Every
    Seconds between checks. Default 5.

.PARAMETER Log
    Where the log goes as well as the screen. Default: webui-presence.log in your temp folder, outside
    the repo, because it holds the device's MAC.

.EXAMPLE
    pwsh scripts/webui-presence.ps1 -Router https://192.168.1.1:8443 -Mac AA:BB:CC:DD:EE:FF -Thumbprint <fingerprint>
#>
param(
    [Parameter(Mandatory)] [string] $Router,
    [Parameter(Mandatory)] [string] $Mac,
    [string] $Thumbprint = '',
    [int] $Every = 5,
    [string] $Log = (Join-Path ([IO.Path]::GetTempPath()) 'webui-presence.log')
)

$ErrorActionPreference = 'Stop'
$Router = $Router.TrimEnd('/')
$Mac = $Mac.ToUpper()
if ($Mac -notmatch '^([0-9A-F]{2}:){5}[0-9A-F]{2}$') { throw "MAC must look like AA:BB:CC:DD:EE:FF, got '$Mac'" }

if ($Router -notmatch '^https://') { throw "The router's address must start with https://, got '$Router'" }
$Thumbprint = ($Thumbprint -replace '[:\s]', '').ToUpper()
if ($Thumbprint -and $Thumbprint -notmatch '^[0-9A-F]{64}$') { throw 'The thumbprint must be a SHA-256 fingerprint: 64 hexadecimal digits.' }

# Every request goes through this one client, and the certificate is compared on every connection it
# makes, the one that carries the login included: a match made on an earlier connection would say nothing
# about the next. It is compiled because a script block can't run on the thread .NET calls it from.
Add-Type -TypeDefinition @'
using System;
using System.Net.Http;
public static class RouterPin {
    public static string Offered = "";
    public static HttpClientHandler Handler(string expected) {
        var h = new HttpClientHandler();
        h.AllowAutoRedirect = false;
        h.ServerCertificateCustomValidationCallback = (request, certificate, chain, errors) => {
            Offered = certificate == null ? "" : certificate.GetCertHashString(System.Security.Cryptography.HashAlgorithmName.SHA256);
            return expected.Length == 64 && string.Equals(Offered, expected, StringComparison.OrdinalIgnoreCase);
        };
        return h;
    }
}
'@
$Handler = [RouterPin]::Handler($Thumbprint)
$Http = [Net.Http.HttpClient]::new($Handler)
$Http.Timeout = [TimeSpan]::FromSeconds(15)

# Connects and asks for nothing that needs a login, so that a wrong certificate stops the script before
# the name and password are even asked for.
try { $Http.GetAsync("$Router/").GetAwaiter().GetResult().Dispose() } catch {
    if (-not [RouterPin]::Offered) { throw "Nothing answered at ${Router}: $($_.Exception.InnerException.Message)" }
    if (-not $Thumbprint) {
        Write-Host "The certificate offered at $Router has this SHA-256 fingerprint:"
        Write-Host "  $([RouterPin]::Offered)"
        Write-Host 'Compare it with the one your browser shows for the same address (the padlock, then the certificate).'
        Write-Host 'If they match, run this again with -Thumbprint and that value. No login was asked for or sent.'
        exit 2
    }
    throw "The certificate at $Router is not the one you gave. It offered $([RouterPin]::Offered). No login was asked for or sent."
}

# The phone app's user agent. The router treats a login from it as the app's, and a web-browser
# login elsewhere is more likely to survive it.
$Agent = 'asusrouter-Android-DUTUtil-1.0.0.245'
$User = Read-Host 'Router web login name'
$Secure = Read-Host 'Router web password' -AsSecureString
$LoggedIn = $false

# One POST to the router, over the client above.
function Send-Router([string] $Path, [string] $Body) {
    $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Post, "$Router/$Path")
    $request.Content = [Net.Http.StringContent]::new($Body, [Text.Encoding]::ASCII, 'application/x-www-form-urlencoded')
    [void] $request.Headers.TryAddWithoutValidation('User-Agent', $Agent)
    $request.Headers.Referrer = [Uri] "$Router/"
    $response = $Http.SendAsync($request).GetAwaiter().GetResult()
    return $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
}

function Write-Line([string] $Text) {
    $line = "$(Get-Date -Format 'HH:mm:ss') $Text"
    Write-Host $line
    Add-Content -Path $Log -Value $line
}

function Connect-Router {
    $plain = [Net.NetworkCredential]::new('', $Secure).Password
    $auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${User}:$plain"))
    $plain = $null
    $answer = Send-Router 'login.cgi' "login_authorization=$auth"
    $json = $answer | ConvertFrom-Json -ErrorAction SilentlyContinue
    if (-not $json.asus_token) {
        # Several wrong passwords lock the web login for a few minutes, so stop at the first.
        throw "The router refused the login: $($answer.Trim()). Check the name and password; it does not retry."
    }
    $Handler.CookieContainer.Add([Net.Cookie]::new('asus_token', $json.asus_token, '/', ([Uri]$Router).Host))
    $script:LoggedIn = $true
}

# The device's isOnline as the web interface would show it, or 'not listed'. $null when the answer
# was not a client list at all, which is what an expired login returns.
function Get-Online {
    $json = Send-Router 'appGet.cgi' 'hook=get_clientlist()' | ConvertFrom-Json -ErrorAction SilentlyContinue
    $list = $json.get_clientlist
    if (-not $list) { return $null }
    $entry = $list.PSObject.Properties | Where-Object { $_.Name.ToUpper() -eq $Mac } | Select-Object -First 1
    if (-not $entry) { return 'not listed' }
    return "isOnline $($entry.Value.isOnline)"
}

Connect-Router
Write-Line "== $(Get-Date -Format 'yyyy-MM-dd') web interface presence for $Mac, every ${Every}s, logging to $Log"
$was = $null
try {
    while ($true) {
        $now = Get-Online
        if ($null -eq $now) {
            Write-Line 'login expired, logging in again'
            Connect-Router
            $now = Get-Online
            if ($null -eq $now) { throw 'The router is not answering with a client list after logging in again.' }
        }
        if ($now -ne $was) {
            Write-Line "webui: $(if ($was) { $was } else { '(start)' }) -> $now"
            $was = $now
        }
        Start-Sleep -Seconds $Every
    }
}
finally {
    if ($script:LoggedIn) {
        try { $Http.GetAsync("$Router/Logout.asp").GetAwaiter().GetResult().Dispose() } catch { }
    }
    $Http.Dispose()
}
