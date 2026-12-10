# 各PCで一度だけ実行: ランチャーを GitHub から取得して配置＋ショートカット作成→初回起動（最新版をダウンロード）
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:LOCALAPPDATA 'SunanStock'
New-Item -ItemType Directory -Force -Path $root | Out-Null
$site = 'https://kquestjyouka-dotcom.github.io/sunanstock/desktop/'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$launcher = Join-Path $root 'launch.ps1'
try {
    $wc = New-Object System.Net.WebClient
    $wc.Headers['Cache-Control'] = 'no-cache'
    $wc.DownloadFile($site + 'launch.ps1?t=' + [DateTime]::UtcNow.Ticks, $launcher)
} catch {
    Write-Host ('ランチャーをダウンロードできません（インターネットにつながっているか確かめてください）: ' + $_.Exception.Message)
    Read-Host 'Enter で閉じる'; exit 1
}
Remove-Item -LiteralPath (Join-Path $root 'release_path.txt') -Force -ErrorAction SilentlyContinue   # 旧（Googleドライブ配布）の記録
$w = New-Object -ComObject WScript.Shell
$s = $w.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) '水質在庫管理.lnk'))
$s.TargetPath = 'powershell.exe'
$s.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $launcher + '"'
$s.WorkingDirectory = $root
$s.IconLocation = (Join-Path $root 'app\SunanStock.exe') + ',0'
$s.Save()
Write-Host '=== インストール完了。デスクトップ「水質在庫管理」から起動できます。 ==='
Write-Host '初回起動（最新版をダウンロード）します...'
& $launcher
