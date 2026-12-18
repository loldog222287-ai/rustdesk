[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $RepoPath,
    [Parameter(Mandatory)] [string] $Server,
    [Parameter(Mandatory)] [string] $PubKey,
    [Parameter(Mandatory)] [ValidateSet('normal', 'admin')] [string] $Tur
)

$ErrorActionPreference = 'Stop'

if ($Server -notmatch '^[A-Za-z0-9.-]+$') { throw "Gecersiz sunucu adi: $Server" }
if ($Server -match 'rustdesk\.com$') { throw 'Sunucu rustdesk.com olamaz.' }
if ($PubKey -notmatch '^[A-Za-z0-9+/]{43}=$') { throw 'PubKey 44 karakterlik base64 olmali.' }

$RepoPath = (Resolve-Path $RepoPath).Path
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Edit-Source {
    param([string] $File, [string] $Pattern, [string] $Replacement, [int] $Expected = 1)
    $path = Join-Path $RepoPath $File
    $text = [System.IO.File]::ReadAllText($path)
    $rx = [regex]::new($Pattern, [System.Text.RegularExpressions.RegexOptions]::Multiline)
    $count = $rx.Matches($text).Count
    if ($count -ne $Expected) { throw "$File : '$Pattern' icin $Expected eslesme bekleniyordu, $count bulundu." }
    $new = $rx.Replace($text, [System.Text.RegularExpressions.MatchEvaluator] { param($m) $Replacement })
    [System.IO.File]::WriteAllText($path, $new, $utf8)
}

$cfg = 'libs/hbb_common/src/config.rs'

Edit-Source $cfg 'pub static ref PROD_RENDEZVOUS_SERVER: RwLock<String> = RwLock::new\(""\.to_owned\(\)\);' `
    "pub static ref PROD_RENDEZVOUS_SERVER: RwLock<String> = RwLock::new(`"$Server`".to_owned());"

Edit-Source $cfg 'pub const RENDEZVOUS_SERVERS: &\[&str\] = &\["rs-ny\.rustdesk\.com"\];' `
    "pub const RENDEZVOUS_SERVERS: &[&str] = &[`"$Server`"];"

Edit-Source $cfg 'pub const RS_PUB_KEY: &str = "[A-Za-z0-9+/=]+";' `
    "pub const RS_PUB_KEY: &str = `"$PubKey`";"

Edit-Source $cfg 'pub static ref OVERWRITE_SETTINGS: RwLock<HashMap<String, String>> = Default::default\(\);' `
    'pub static ref OVERWRITE_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(["custom-rendezvous-server", "relay-server", "api-server", "key", "rendezvous-servers", "ice-servers", "allow-websocket"].iter().map(|k| (k.to_string(), String::new())).collect());'

Edit-Source $cfg '(?<=OPTION_ALLOW_HOSTNAME_AS_ID, v\)\)\r?\n\s+)\.unwrap_or\(false\);' '.unwrap_or(true);'

Edit-Source $cfg 'Ok\(h\) => Some\(h\.replace\(" ", "-"\)\),' `
    'Ok(h) => { let h: String = h.replace(" ", "-").to_uppercase().chars().take(15).collect(); Some(if h.len() < 6 { format!("PC-{h:0>3}") } else { h }) }'

Edit-Source $cfg '(?<=pub fn get_socks\(\) -> Option<Socks5Server> \{)\r?$' "`n        if true { return None; }"

Edit-Source $cfg '(?<=pub fn get_network_type\(\) -> NetworkType \{)\r?$' "`n        if true { return NetworkType::Direct; }"

if ($Tur -eq 'normal') {
    Edit-Source $cfg 'pub static ref HARD_SETTINGS: RwLock<HashMap<String, String>> = Default::default\(\);' `
        'pub static ref HARD_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(HashMap::from([("conn-type".to_owned(), "incoming".to_owned())]));'
}

Edit-Source 'libs/hbb_common/src/lib.rs' 'const URL: &str = "https://api\.rustdesk\.com/version/latest";' `
    'const URL: &str = "http://127.0.0.1:1/";'

Edit-Source 'libs/hbb_common/src/webrtc.rs' `
    '"stun:stun\.(cloudflare\.com:3478|l\.google\.com:19302|antisip\.com:3478|nextcloud\.com:443)"' `
    "`"stun:$($Server):3478`"" -Expected 4

$common = 'src/common.rs'

Edit-Source $common '(?<=pub fn check_software_update\(\) \{\r?\n)    if is_custom_client\(\) \{' '    if true {'

Edit-Source $common '(?<=pub async fn do_check_software_update\(\) -> hbb_common::ResultType<\(\)> \{)\r?$' `
    "`n    if true { return Ok(()); }"

Edit-Source $common '(?<=pub fn get_api_server\(api: String, custom: String\) -> String \{)\r?$' `
    "`n    if true { return `"`".to_owned(); }"

Edit-Source $common '^    "https://admin\.rustdesk\.com"\.to_owned\(\)\r?$' '    "".to_owned()'

Edit-Source $common '(?<=pub async fn test_ipv6\(\) -> Option<tokio::task::JoinHandle<\(\)>> \{)\r?$' `
    "`n    if true { return None; }"

Edit-Source $common '(?<=pub fn read_custom_client\(config: &str\) \{)\r?$' "`n    if true { return; }"

Edit-Source 'src/client.rs' 'if hbb_common::is_ip_str\(peer\) \{' 'if false && hbb_common::is_ip_str(peer) {'

Edit-Source 'src/client.rs' 'if hbb_common::is_domain_port_str\(peer\) \{' 'if false && hbb_common::is_domain_port_str(peer) {'

Edit-Source 'src/platform/windows.rs' '(?<=pub fn get_license_from_exe_name\(\) -> ResultType<CustomServer> \{)\r?$' `
    "`n    if true { bail!(`"disabled`"); }"

Edit-Source 'src/client.rs' '(?<=let mut id = id;\r?\n)        if id\.contains\("@"\) \{' '        if false && id.contains("@") {'

$kalmamali = @(
    @{ File = $cfg; Pattern = 'rs-ny\.rustdesk\.com|OeVuKk5nlHiXp' },
    @{ File = 'libs/hbb_common/src/lib.rs'; Pattern = 'api\.rustdesk\.com' },
    @{ File = 'libs/hbb_common/src/webrtc.rs'; Pattern = 'stun\.(cloudflare|l\.google|antisip|nextcloud)' },
    @{ File = $common; Pattern = '^    "https://admin\.rustdesk\.com"\.to_owned\(\)' }
)
foreach ($c in $kalmamali) {
    if (Select-String -Path (Join-Path $RepoPath $c.File) -Pattern $c.Pattern) { throw "Dogrulama basarisiz: $($c.File) / $($c.Pattern)" }
}
Write-Host "Yama tamam: tur=$Tur"
