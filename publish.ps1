# SeekSheep 一键发布脚本
#
# 用法（在 SeekSheep\repo 目录下运行）：
#   $env:GH_TOKEN = "ghp_你的token"
#   .\publish.ps1 -Version 0.1.1 -Message "修复洞内开箱"
#
# 它会自动完成：
#   1. 修改 SeekSheep.csproj 的版本号
#   2. 重新编译插件
#   3. 更新 pluginmaster.json（版本、下载链接、更新日志）
#   4. 推送到 GitHub
#   5. 创建 Release 并上传 latest.zip
#
# 朋友们只需在游戏里 /xlplugins 点「更新」即可拿到新版本。

param(
    [Parameter(Mandatory = $true)][string]$Version,
    [Parameter(Mandatory = $true)][string]$Message
)

$ErrorActionPreference = 'Stop'

$repoDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projDir = Split-Path -Parent $repoDir

$token    = $env:GH_TOKEN
$owner    = 'StarOracleyeah'
$repoName = 'gugugu'
$fullName = "$owner/$repoName"

if (-not $token) { throw '请先设置环境变量 GH_TOKEN' }

Write-Host "=== 发布 SeekSheep v$Version ===" -ForegroundColor Cyan

# ── 1. 改版本号 ────────────────────────────────────────────
$csproj = Join-Path $projDir 'SeekSheep.csproj'
$text   = Get-Content $csproj -Raw
$text   = $text -replace '<Version>[^<]*</Version>', "<Version>$Version</Version>"
Set-Content $csproj $text -NoNewline -Encoding UTF8
Write-Host "1/5 版本号 → $Version"

# ── 2. 编译 ────────────────────────────────────────────────
Push-Location $projDir
try {
    $env:DOTNET_ROOT = 'C:/Users/66439/.dotnet-sdk'
    $env:PATH        = "$env:DOTNET_ROOT;$env:PATH"

    dotnet build SeekSheep.csproj -c Release --no-restore | Out-Null
    if ($LASTEXITCODE -ne 0) { throw '编译失败' }

    $zip = Join-Path $projDir 'bin\Release\SeekSheep\latest.zip'
    if (-not (Test-Path $zip)) { throw "找不到产物：$zip" }

    $sizeMB = [math]::Round((Get-Item $zip).Length / 1MB, 1)
    Write-Host "2/5 编译完成（$sizeMB MB）"
}
finally { Pop-Location }

# ── 3. 更新 pluginmaster.json ──────────────────────────────
$masterPath = Join-Path $repoDir 'pluginmaster.json'
$master     = Get-Content $masterPath -Raw | ConvertFrom-Json

$master.AssemblyVersion    = "$Version.0"
$master.TestingAssemblyVersion = "$Version.0"
$master.RepoUrl            = "https://github.com/$fullName"
$master.IconUrl            = "https://fastly.jsdelivr.net/gh/$fullName@main/Images/icon.png"
$master.DownloadLinkInstall = "https://github.com/$fullName/releases/latest/download/latest.zip"
$master.DownloadLinkUpdate  = "https://github.com/$fullName/releases/latest/download/latest.zip"
$master.DownloadLinkTesting = "https://github.com/$fullName/releases/latest/download/latest.zip"
$master.Changelog          = $Message

$master | ConvertTo-Json -Depth 10 | Set-Content $masterPath -Encoding UTF8
Write-Host '3/5 pluginmaster.json 已更新'

# ── 4. 推送（用 API，避免 git 网络不稳）────────────────────
$headers = @{
    Authorization          = "Bearer $token"
    Accept                 = 'application/vnd.github+json'
    'X-GitHub-Api-Version' = '2022-11-28'
}

$content = [Convert]::ToBase64String(
    [IO.File]::ReadAllBytes($masterPath)
)

$sha = $null
try {
    $cur = Invoke-RestMethod -Headers $headers `
        -Uri "https://api.github.com/repos/$fullName/contents/pluginmaster.json"
    $sha = $cur.sha
}
catch { }

$body = @{
    message = "v$Version - $Message"
    content = $content
    branch  = 'main'
}
if ($sha) { $body.sha = $sha }

Invoke-RestMethod -Method Put -Headers $headers `
    -Uri "https://api.github.com/repos/$fullName/contents/pluginmaster.json" `
    -Body ($body | ConvertTo-Json) -ContentType 'application/json' | Out-Null

Write-Host '4/5 已推送到 GitHub'

# ── 5. 创建 Release 并上传 ─────────────────────────────────
$relBody = @{
    tag_name = "v$Version"
    name     = "v$Version"
    body     = $Message
    draft    = $false
} | ConvertTo-Json

$release = Invoke-RestMethod -Method Post -Headers $headers `
    -Uri "https://api.github.com/repos/$fullName/releases" `
    -Body $relBody -ContentType 'application/json'

$uploadUrl = $release.upload_url -replace '\{.*\}', ''

Invoke-RestMethod -Method Post `
    -Uri "$uploadUrl?name=latest.zip" `
    -Headers @{
        Authorization = "Bearer $token"
        Accept        = 'application/vnd.github+json'
    } `
    -ContentType 'application/zip' `
    -InFile (Join-Path $projDir 'bin\Release\SeekSheep\latest.zip') | Out-Null

Write-Host '5/5 Release 已发布' -ForegroundColor Green
Write-Host ''
Write-Host "完成：$($release.html_url)" -ForegroundColor Green
Write-Host ''
Write-Host '刷新 jsdelivr 缓存...'
try {
    Invoke-RestMethod -Uri "https://purge.jsdelivr.net/gh/$fullName@main/pluginmaster.json" | Out-Null
    Write-Host '缓存已刷新'
}
catch { Write-Host '（缓存刷新失败，稍等几分钟会自动生效）' }
