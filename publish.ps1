# SeekSheep 发布脚本
#
# 用法：
#   $env:GH_TOKEN="ghp_xxxx"
#   $env:GH_OWNER="你的GitHub用户名"
#   .\publish.ps1 -Version 0.1.1 -Message "修复洞内开箱"
#
# 作用：
#   1. 改 csproj 版本号
#   2. 重新编译
#   3. 提交并推送仓库
#   4. 创建 GitHub Release 并上传 latest.zip
#   5. 更新 pluginmaster.json 里的版本与 changelog
#
param(
    [Parameter(Mandatory = $true)][string]$Version,
    [Parameter(Mandatory = $true)][string]$Message
)

$ErrorActionPreference = 'Stop'

$root  = Split-Path -Parent $MyInvocation.MyCommand.Path
$proj  = Join-Path $root '..'
$repo  = Join-Path $proj 'repo'

# ── 校验环境变量 ─────────────────────────────────────────────
$token = $env:GH_TOKEN
$owner = $env:GH_OWNER

if (-not $token) { throw '缺少 GH_TOKEN 环境变量' }
if (-not $owner) { throw '缺少 GH_OWNER 环境变量' }

$repoName = 'SeekSheep'
$fullName = "$owner/$repoName"

# ── 1. 更新 csproj 版本 ─────────────────────────────────────
$csproj = Join-Path $proj 'SeekSheep.csproj'
$text   = Get-Content $csproj -Raw
$text   = $text -replace '<Version>[^<]*</Version>', "<Version>$Version</Version>"
Set-Content $csproj $text -NoNewline
Write-Host "版本号已改为 $Version"

# ── 2. 编译 ─────────────────────────────────────────────────
Push-Location $proj
try {
    $env:DOTNET_ROOT = 'C:/Users/66439/.dotnet-sdk'
    $env:PATH        = "$env:DOTNET_ROOT;$env:PATH"

    dotnet build SeekSheep.csproj -c Release --no-restore
    if ($LASTEXITCODE -ne 0) { throw '编译失败' }

    $zip = Join-Path $proj 'bin\Release\SeekSheep\latest.zip'
    if (-not (Test-Path $zip)) { throw "找不到产物：$zip" }
    Write-Host "编译完成：$zip"
}
finally {
    Pop-Location
}

# ── 3. 更新 pluginmaster.json ───────────────────────────────
$masterPath = Join-Path $repo 'pluginmaster.json'
$master     = Get-Content $masterPath -Raw | ConvertFrom-Json

$master.AssemblyVersion    = "$Version.0"
$master.TestingAssemblyVersion = "$Version.0"
$master.RepoUrl            = "https://github.com/$fullName"
$master.IconUrl            = "https://raw.githubusercontent.com/$fullName/main/Images/icon.png"
$master.DownloadLinkInstall = "https://github.com/$fullName/releases/latest/download/latest.zip"
$master.DownloadLinkUpdate  = "https://github.com/$fullName/releases/latest/download/latest.zip"
$master.DownloadLinkTesting = "https://github.com/$fullName/releases/latest/download/latest.zip"
$master.Changelog          = $Message

$master | ConvertTo-Json -Depth 10 | Set-Content $masterPath -Encoding UTF8
Write-Host 'pluginmaster.json 已更新'

# 单插件库：pluginmaster.json 本身是对象，包成数组也兼容 —— 这里保持对象格式。

# ── 4. 提交推送 ─────────────────────────────────────────────
Push-Location $repo
try {
    git add -A
    git commit -m "v$Version - $Message" 2>$null
    git push
}
finally {
    Pop-Location
}

# ── 5. 创建 Release 并上传 ──────────────────────────────────
$headers = @{
    Authorization          = "Bearer $token"
    Accept                 = 'application/vnd.github+json'
    'X-GitHub-Api-Version' = '2022-11-28'
}

$body = @{
    tag_name = "v$Version"
    name     = "v$Version"
    body     = $Message
    draft    = $false
} | ConvertTo-Json

$release = Invoke-RestMethod -Method Post `
    -Uri "https://api.github.com/repos/$fullName/releases" `
    -Headers $headers -Body $body -ContentType 'application/json'

Write-Host "Release 已创建：$($release.html_url)"

$uploadUrl = $release.upload_url -replace '\{.*\}', ''
$zipPath   = Join-Path $proj 'bin\Release\SeekSheep\latest.zip'

Invoke-RestMethod -Method Post `
    -Uri "$uploadUrl?name=latest.zip" `
    -Headers @{ Authorization = "Bearer $token"; Accept = 'application/vnd.github+json' } `
    -ContentType 'application/zip' `
    -InFile $zipPath | Out-Null

Write-Host 'latest.zip 已上传'
Write-Host ''
Write-Host "完成！朋友们用这个地址更新："
Write-Host "https://raw.githubusercontent.com/$fullName/main/pluginmaster.json"
