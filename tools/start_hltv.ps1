param(
    [System.Net.IPAddress]$GameAddress = '127.0.0.1',
    [ValidateRange(1, 65535)][int]$GamePort = 27015,
    [System.Net.IPAddress]$ListenAddress = '127.0.0.1',
    [ValidateRange(1, 65535)][int]$ListenPort = 27020
)

$ErrorActionPreference = 'Stop'
if ($GameAddress.AddressFamily -ne 'InterNetwork' -or $ListenAddress.AddressFamily -ne 'InterNetwork') {
    throw 'HLTV requires IPv4 addresses.'
}
if ($GamePort -eq $ListenPort) {
    throw 'Use different UDP ports for HLDS and HLTV.'
}

$root = Split-Path -Parent $PSScriptRoot
$gameEndpoint = '{0}:{1}' -f $GameAddress, $GamePort
$spectatorEndpoint = '{0}:{1}' -f $ListenAddress, $ListenPort
Write-Host "HLDS $gameEndpoint | CS 1.6 spectator console: connect $spectatorEndpoint"

$hltvArgs = @('-nodns', '-ip', $ListenAddress.ToString(), '-port', $ListenPort, '+nomaster', '1', '+connect', $gameEndpoint)
$proxy = Start-Process -FilePath (Join-Path $root 'hltv.exe') -ArgumentList $hltvArgs -WorkingDirectory $root -Wait -PassThru
exit $proxy.ExitCode
