# SUNANSTOCK-LAUNCHER（GitHub版）
# 起動: 最新版が導入済みならローカルexeを即起動。初回/更新時だけ GitHub の Releases から ZIP を1個ダウンロード→ローカル展開。
# 更新情報は GitHub Pages の desktop/version.json（version・url）。インターネットにつながらないときは今の本体で起動する。
# 既に起動しているときは更新せず、その画面を前に出すだけ（起動中に本体フォルダへ触ると「アクセスが拒否されました」になり壊れる）。
# 更新は別フォルダ(app_next)に展開してから入れ替える（途中で失敗しても今の本体は残る）。
# 展開は「エントリー毎」に行う（\→/ を正規化・ロック時は再試行）。
#   Windows PowerShell(.NET Framework)の ZipFile.CreateFromDirectory は区切りに \ を使うため、
#   ZipFile.ExtractToDirectory では本体(exe)が展開されないバグがある。その回避。
$root = Join-Path $env:LOCALAPPDATA 'SunanStock'
New-Item -ItemType Directory -Force -Path $root | Out-Null
$log = Join-Path $root 'launch.log'
$site = 'https://kquestjyouka-dotcom.github.io/sunanstock/desktop/'
function Log($m) { $line = ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $m); Write-Host $line; try { Add-Content -LiteralPath $log -Value $line -Encoding UTF8 } catch {} }
function Fail($m) { Log ('ERROR: ' + $m); try { (New-Object -ComObject WScript.Shell).Popup($m, 120, '水質在庫管理 起動エラー', 16) | Out-Null } catch {}; exit 1 }
function Run($exe, $dir) {
    Log ('launch ' + $exe); Start-Process -FilePath $exe -WorkingDirectory $dir; Log 'started'
    Get-ChildItem -LiteralPath $root -Directory -Filter 'app_old_*' -ErrorAction SilentlyContinue |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    exit 0
}
function Get-AppProcess {
    Get-Process -Name SunanStock -ErrorAction SilentlyContinue |
        Where-Object { try { $_.Path -and $_.Path.StartsWith($root, [StringComparison]::OrdinalIgnoreCase) } catch { $false } } |
        Select-Object -First 1
}
function Activate-App($p) {
    try {
        Add-Type -Namespace SunanWin -Name User32 -MemberDefinition (
            '[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);' +
            '[DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int c);' +
            '[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);')
        $h = $p.MainWindowHandle
        if ($h -ne [IntPtr]::Zero) {
            if ([SunanWin.User32]::IsIconic($h)) { [void][SunanWin.User32]::ShowWindowAsync($h, 9) }   # 最小化を戻す
            [void][SunanWin.User32]::SetForegroundWindow($h)
        }
    } catch { Log ('前に出せません: ' + $_.Exception.Message) }
}
function New-Web {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $wc = New-Object System.Net.WebClient
    $wc.Encoding = [System.Text.Encoding]::UTF8
    $wc.Headers['Cache-Control'] = 'no-cache'
    $wc.Headers['User-Agent'] = 'SunanStock-launcher'
    return $wc
}
function Fresh($url) { return $url + '?t=' + [DateTime]::UtcNow.Ticks }    # 古い控え（キャッシュ）を読まない

function Expand-ZipRobust($zipPath, $destDir) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (Test-Path $destDir) { Remove-Item -LiteralPath $destDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    $bs = [char]92; $fs = [char]47
    $za = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        foreach ($e in $za.Entries) {
            $rel = $e.FullName.Replace($bs, $fs)
            if ($rel.EndsWith($fs)) { continue }            # ディレクトリエントリ
            $target = Join-Path $destDir $rel
            $dir = Split-Path $target -Parent
            if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
            $done = $false
            for ($t = 0; $t -lt 4 -and -not $done; $t++) {
                try { [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $target, $true); $done = $true }
                catch { Start-Sleep -Milliseconds 400 }
            }
            if (-not $done) { throw ('展開失敗(ロック): ' + $e.FullName) }
        }
    } finally { $za.Dispose() }
}

try {
    # ランチャー自己更新: GitHub の launch.ps1 が今のものと違えば取り込んで再実行（無限ループ防止つき）
    try {
        $self = $MyInvocation.MyCommand.Path
        if ($self -and (-not $env:SUNAN_LAUNCH_REEXEC)) {
            $tmpL = Join-Path $root '_launch_new.ps1'
            (New-Web).DownloadFile((Fresh ($site + 'launch.ps1')), $tmpL)
            $txt = [System.IO.File]::ReadAllText($tmpL, [System.Text.Encoding]::UTF8)
            if ($txt.Contains('SUNANSTOCK-LAUNCHER') -and $txt.Contains('Expand-ZipRobust')) {
                $h1 = (Get-FileHash -LiteralPath $tmpL -Algorithm MD5).Hash
                $h2 = (Get-FileHash -LiteralPath $self -Algorithm MD5).Hash
                if ($h1 -ne $h2) {
                    Log 'ランチャーを更新して再実行します'
                    Copy-Item -LiteralPath $tmpL -Destination $self -Force
                    Remove-Item -LiteralPath $tmpL -Force -ErrorAction SilentlyContinue
                    $env:SUNAN_LAUNCH_REEXEC = '1'
                    & powershell -NoProfile -ExecutionPolicy Bypass -File $self
                    exit $LASTEXITCODE
                }
            }
            Remove-Item -LiteralPath $tmpL -Force -ErrorAction SilentlyContinue
        }
    } catch { Log ('ランチャーの更新確認をスキップ: ' + $_.Exception.Message) }

    # 2回続けて押しても、更新の処理がぶつからないように1つだけ進める
    $mx = New-Object System.Threading.Mutex($false, 'Local\SunanStock-launch')
    try { if (-not $mx.WaitOne(0)) { Log '別の起動処理が動いています'; exit 0 } } catch [System.Threading.AbandonedMutexException] {}

    $running = Get-AppProcess
    if ($running) {
        Log ('起動中のため更新せず画面を前に出します pid=' + $running.Id)
        Activate-App $running
        exit 0
    }

    $app = Join-Path $root 'app'
    $next = Join-Path $root 'app_next'
    $localExe = Join-Path $app 'SunanStock.exe'
    $instFile = Join-Path $root 'installed.txt'
    $cur = if (Test-Path $instFile) { (Get-Content -LiteralPath $instFile -Raw).Trim() } else { '' }
    $latest = ''; $url = ''
    try {
        $info = (New-Web).DownloadString((Fresh ($site + 'version.json'))) | ConvertFrom-Json
        $latest = [string]$info.version; $url = [string]$info.url
    } catch { Log ('更新情報を読めません: ' + $_.Exception.Message) }
    Log ("latest=" + $latest + " cur=" + $cur + " localExe=" + (Test-Path $localExe))
    if ($latest -ne '' -and $latest -eq $cur -and (Test-Path $localExe)) { Run $localExe $app }
    if ($latest -eq '' -or $url -eq '') {
        if (Test-Path $localExe) { Run $localExe $app }
        Fail ("更新情報を読めませんでした（インターネットにつながっているか確かめてください）:`n" + $site + "version.json")
    }
    try {
        Log ('初回/更新: ' + $latest + ' をダウンロード中...（1〜数分かかります）')
        $tmp = Join-Path $root '_dl.zip'
        if (Test-Path $tmp) { Remove-Item -LiteralPath $tmp -Force }
        (New-Web).DownloadFile($url, $tmp)
        if ((Get-Item -LiteralPath $tmp).Length -lt 10MB) { throw ('ダウンロードしたZIPが小さすぎます: ' + $url) }
        Log 'ZIP展開中...'
        Expand-ZipRobust $tmp $next
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path (Join-Path $next 'SunanStock.exe'))) {
            if (Test-Path $localExe) { throw '展開後に本体が見つかりません（ウイルス対策の可能性）' }
            Fail ("本体(SunanStock.exe)がウイルス対策ソフトに削除された可能性があります。`n`n" +
                  "ウイルス対策ソフトの例外（除外）に次のフォルダを追加してください:`n" +
                  $root + "`n`nその後もう一度起動してください。")
        }
        # 入れ替え（今の本体は名前を変えるだけ。戻せるよう、新しい本体が入ってから片付ける）
        $old = $null
        if (Test-Path $app) {
            $old = 'app_old_' + (Get-Date -Format 'yyyyMMddHHmmss')
            Rename-Item -LiteralPath $app -NewName $old -ErrorAction Stop
        }
        try { Rename-Item -LiteralPath $next -NewName 'app' -ErrorAction Stop }
        catch { if ($old) { Rename-Item -LiteralPath (Join-Path $root $old) -NewName 'app' -ErrorAction SilentlyContinue }; throw }
        Set-Content -LiteralPath $instFile -Value $latest -Encoding ASCII
        Log '展開完了'
    } catch {
        Log ('更新失敗: ' + $_.Exception.Message)
        if (Test-Path $localExe) { Run $localExe $app } else { Fail ("更新に失敗しました: " + $_.Exception.Message) }
    }
    if (-not (Test-Path $localExe)) { Fail ("本体が見つかりません:`n" + $localExe) }
    Run $localExe $app
} catch { Fail ('例外: ' + $_.Exception.Message) }
