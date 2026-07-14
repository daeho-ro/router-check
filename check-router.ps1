# check-router.ps1 - Detect double-router (NAT behind NAT) setups and
#                    guess the router's MAC address. (Windows)

$Target = "168.126.63.1"   # KT DNS (kns.kornet.net)
$MaxHops = 5   # home routers only appear at the start of the path

# Korean strings are stored as Base64(UTF-8) so this file stays pure ASCII:
# no BOM needed, and it parses identically via 'irm | iex',
# 'powershell -File' (Windows PowerShell 5.1) and PowerShell 7.
function K($b64) { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64)) }

Write-Host "== Tracing route to $Target (max $MaxHops hops)... ==" -ForegroundColor Cyan

# Default gateway from the routing table: the 1st router is found here
# instantly and reliably, even when it ignores traceroute probes.
$gateway = $null
try {
    $gateway = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
        Sort-Object RouteMetric | Select-Object -First 1).NextHop
} catch { }

$traceOut = tracert -d -w 1000 -h $MaxHops $Target 2>$null

# Take the last IP-looking token on each hop line (locale-independent)
$ipRegex = '(\d{1,3}\.){3}\d{1,3}'
$hops = @()
foreach ($line in $traceOut) {
    if ($line -match '^\s*(\d+)\s') {
        $m = [regex]::Matches($line, $ipRegex)
        if ($m.Count -gt 0) { $hops += $m[$m.Count - 1].Value }
        else { $hops += "*" }
    }
}
if ($hops.Count -eq 0) {
    Write-Host (K 'dHJhY2VydCDsi6Ttlokg6rKw6rO866W8IOydveyngCDrqrvtlojsirXri4jri6Qu') -ForegroundColor Red  # tracert output could not be read
    exit 1
}

# Home-router private ranges: 192.168.0.0/16, 172.16.0.0/12
# (10.x is private too, but usually the ISP's internal network.)
function Test-RouterIp($ip) {
    if ($ip -match '^192\.168\.') { return $true }
    if ($ip -match '^172\.(1[6-9]|2[0-9]|3[0-1])\.') { return $true }
    return $false
}

function Get-RouterMac($ip) {
    try {
        $n = Get-NetNeighbor -IPAddress $ip -ErrorAction Stop |
            Where-Object { $_.LinkLayerAddress -and $_.LinkLayerAddress -ne '00-00-00-00-00-00' } |
            Select-Object -First 1
        if ($n) { return $n.LinkLayerAddress.ToLower() }
    } catch { }
    $arpLine = arp -a 2>$null | Select-String -SimpleMatch " $ip " | Select-Object -First 1
    if (-not $arpLine) { $arpLine = arp -a 2>$null | Select-String ('^\s*' + [regex]::Escape($ip) + '\s') | Select-Object -First 1 }
    if ($arpLine -and $arpLine.Line -match '([0-9a-fA-F]{2}-){5}[0-9a-fA-F]{2}') { return $Matches[0].ToLower() }
    return $null
}

$border = "+-----+-----------------+-------------------+--------------------+"
$rowFmt = "| {0,3} | {1,-15} | {2,-17} | {3,-18} |"

Write-Host ""
Write-Host $border
Write-Host ($rowFmt -f "Hop", "IP Address", "MAC Address", "Type")
Write-Host $border

$routers = @()
$macs = @()
$count = 0
$n = 1
foreach ($ip in $hops) {
    # Hop 1 unresponsive? Fall back to the routing table's gateway.
    if ($n -eq 1 -and $ip -eq "*" -and $gateway) { $ip = $gateway }
    $mac = "-"
    $type = "Public"
    $color = $null
    if ($ip -eq "*") {
        $type = "No response"
        $color = "DarkGray"
    }
    elseif (Test-RouterIp $ip) {
        $count++
        $type = "Router $count (private)"
        $routers += $ip
        $m = Get-RouterMac $ip
        if ($m) { $mac = $m } else { $m = "-" }
        $macs += $m
        $color = "Yellow"
    }
    elseif ($ip -match '^10\.') {
        $type = "ISP internal"
        $color = "DarkGray"
    }
    $row = $rowFmt -f $n, $ip, $mac, $type
    if ($color) { Write-Host $row -ForegroundColor $color } else { Write-Host $row }
    $n++
}
Write-Host $border

# ---- Korean summary ----
Write-Host ""
Write-Host (K 'PT0g7JqU7JW9ID09') -ForegroundColor White  # == summary ==
if ($count -eq 0) {
    Write-Host (K '7IKs7ISkIElQIOuMgOyXreydmCDqs7XsnKDquLDqsIAg6rCQ7KeA65CY7KeAIOyViuyVmOyKteuLiOuLpC4=')  # no private-range router detected
}
elseif ($count -eq 1) {
    Write-Host (K '64uo7J28IOqzteycoOq4sCDtmZjqsr3snoXri4jri6Qu') -ForegroundColor Green  # single router environment
}
else {
    # double router environment! (N routers detected)
    Write-Host ((K '7J207KSRIOqzteycoOq4sCDtmZjqsr3snoXri4jri6QhICjqs7XsnKDquLAg') + $count + (K '6rCcIOqwkOyngCk=')) -ForegroundColor Red
}

for ($i = 0; $i -lt $routers.Count; $i++) {
    $label = "  - " + ($i + 1) + (K '7LCoIOqzteycoOq4sDog') + $routers[$i]  # Nth router:
    if ($macs[$i] -ne "-") { $label += " (MAC $($macs[$i]))" }
    Write-Host $label -ForegroundColor Yellow
}

if ($count -ge 2) {
    Write-Host (K '7Y+s7Yq4IO2PrOybjOuUqeydgCDrqqjrk6Ag6rO17Jyg6riw7JeQ7IScIOqwgeqwgSDshKTsoJXtlbTslbwg7ZWp64uI64ukLg==')  # forward ports on EACH router
}
if ($count -ge 1) {
    Write-Host ""
    # * MAC is for the adapter facing you; ARP only knows the 1st router
    Write-Host (K 'KiBNQUPsnYAg64K0IOy7tO2TqO2EsOyZgCDsl7DqsrDrkJwg7Ja064yR7YSwIOq4sOykgOydtOupsCwgQVJQIO2KueyEseyDgSAx7LCoIOqzteycoOq4sOunjCDsobDtmozrkKnri4jri6Qu') -ForegroundColor DarkGray
    # * label MAC may differ by 1-2 in the last digits (WAN/LAN/WLAN)
    Write-Host (K 'KiDqs7XsnKDquLAg652867Ko7J2YIE1BQ+qzvOuKlCDrgZ3snpDrpqzqsIAgMX4yIOygleuPhCDri6Trpbwg7IiYIOyeiOyKteuLiOuLpCAoV0FOL0xBTi9XTEFOIOyWtOuMke2EsCku') -ForegroundColor DarkGray
}
