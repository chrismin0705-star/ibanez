<#
.SYNOPSIS
    바탕화면의 앱 바로가기(.lnk, .url) 중 최근 N개월(기본 3개월)간 사용하지 않은
    항목을 찾아 승인 후 "정리된_아이콘" 폴더로 이동합니다.

.DESCRIPTION
    판단 기준 (가장 최근 기록 1개를 채택):
      1. Windows Prefetch (C:\Windows\Prefetch\*.pf) - 실행 파일의 마지막 실행 시각
         (관리자 권한으로 실행 시에만 조회 가능)
      2. UserAssist 레지스트리 - 탐색기를 통해 실행된 프로그램/바로가기의 마지막 실행 시각
      3. .url(웹 바로가기)은 파일의 마지막 액세스 시각으로 판단

    안전 장치:
      - 앱 바로가기만 대상: .lnk는 대상이 .exe 인 경우만 후보가 됩니다.
        폴더 바로가기, 문서 바로가기(.docx, .pdf 등), 실제 파일/폴더는 절대 건드리지 않습니다.
      - 삭제하지 않습니다. 바탕화면의 "정리된_아이콘" 폴더로 이동만 합니다.
      - 이동 전 반드시 후보 목록 표를 보여주고 승인(Y)을 받습니다.
      - 이동 내역을 정리된_아이콘\이동내역.csv 에 기록하여 되돌리기가 가능합니다.

.PARAMETER Months
    미사용 판단 기준 개월 수. 기본값 3.

.PARAMETER ReportOnly
    후보 목록만 출력하고 이동하지 않습니다.

.PARAMETER IncludePublicDesktop
    공용 바탕화면(C:\Users\Public\Desktop)도 검사에 포함합니다.
    (이동하려면 관리자 권한 필요)

.EXAMPLE
    # 후보만 확인 (아무것도 이동하지 않음)
    .\Cleanup-DesktopShortcuts.ps1 -ReportOnly

.EXAMPLE
    # 기본 실행: 표 확인 -> Y 입력 시 "정리된_아이콘" 폴더로 이동
    .\Cleanup-DesktopShortcuts.ps1

.EXAMPLE
    # 관리자 PowerShell에서 실행하면 Prefetch 기록까지 반영되어 더 정확합니다
    Start-Process powershell -Verb RunAs -ArgumentList "-File `"$PWD\Cleanup-DesktopShortcuts.ps1`""
#>
[CmdletBinding()]
param(
    [int]$Months = 3,
    [switch]$ReportOnly,
    [switch]$IncludePublicDesktop
)

$ErrorActionPreference = 'Stop'
$Cutoff = (Get-Date).AddMonths(-$Months)

Write-Host ""
Write-Host "=== 바탕화면 앱 바로가기 정리 (기준: $($Cutoff.ToString('yyyy-MM-dd')) 이후 미사용) ===" -ForegroundColor Cyan
Write-Host ""

# ------------------------------------------------------------------
# 1. 검사 대상 바탕화면 경로 수집
# ------------------------------------------------------------------
$desktops = @([Environment]::GetFolderPath('Desktop'))
if ($IncludePublicDesktop) {
    $pub = [Environment]::GetFolderPath('CommonDesktopDirectory')
    if ($pub -and (Test-Path $pub)) { $desktops += $pub }
}

# ------------------------------------------------------------------
# 2. Prefetch 에서 실행 파일별 마지막 실행 시각 수집 (읽을 수 있는 경우만)
#    파일명 형식: NOTEPAD.EXE-D8414F97.pf / LastWriteTime = 마지막 실행 시각
# ------------------------------------------------------------------
$prefetch = @{}
$prefetchAvailable = $false
try {
    Get-ChildItem 'C:\Windows\Prefetch\*.pf' -ErrorAction Stop | ForEach-Object {
        if ($_.Name -match '^(.+\.EXE)-[0-9A-F]{8}\.pf$') {
            $exe = $Matches[1].ToUpperInvariant()
            if (-not $prefetch.ContainsKey($exe) -or $prefetch[$exe] -lt $_.LastWriteTime) {
                $prefetch[$exe] = $_.LastWriteTime
            }
        }
    }
    $prefetchAvailable = $true
}
catch {
    Write-Host "[안내] Prefetch 폴더를 읽을 수 없습니다 (관리자 권한 아님)." -ForegroundColor Yellow
    Write-Host "       UserAssist 레지스트리 기록만으로 판단합니다. 더 정확한 결과를 원하면" -ForegroundColor Yellow
    Write-Host "       관리자 PowerShell에서 다시 실행하세요." -ForegroundColor Yellow
    Write-Host ""
}

# ------------------------------------------------------------------
# 3. UserAssist 레지스트리에서 마지막 실행 시각 수집
#    값 이름은 ROT13 인코딩, 바이너리 데이터의 offset 60 에 FILETIME(마지막 실행)
# ------------------------------------------------------------------
function ConvertFrom-Rot13([string]$s) {
    -join ($s.ToCharArray() | ForEach-Object {
        $c = [int]$_
        if    ($c -ge 65 -and $c -le 90)  { [char]((($c - 65 + 13) % 26) + 65) }
        elseif ($c -ge 97 -and $c -le 122) { [char]((($c - 97 + 13) % 26) + 97) }
        else { $_ }
    })
}

$userAssist = @{}   # key: 소문자 전체 경로 또는 파일명 -> 마지막 실행 DateTime
$uaGuids = @(
    '{CEBFF5CD-ACE2-4F4F-9178-9926F41749EA}',  # 실행 파일
    '{F4E57C4B-2036-45F0-A9AB-443BCFE33D9F}'   # 바로가기(.lnk)
)
foreach ($guid in $uaGuids) {
    $key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\UserAssist\$guid\Count"
    if (-not (Test-Path $key)) { continue }
    $item = Get-Item $key
    foreach ($valName in $item.GetValueNames()) {
        $data = $item.GetValue($valName)
        if ($data -isnot [byte[]] -or $data.Length -lt 68) { continue }
        $ft = [BitConverter]::ToInt64($data, 60)
        if ($ft -le 0) { continue }
        try { $lastRun = [DateTime]::FromFileTime($ft) } catch { continue }
        if ($lastRun.Year -lt 2000) { continue }

        $decoded = (ConvertFrom-Rot13 $valName).ToLowerInvariant()
        # KnownFolder GUID 접두어를 실제 경로 비교가 쉽도록 파일명 기준으로도 저장
        foreach ($k in @($decoded, [IO.Path]::GetFileName($decoded))) {
            if ([string]::IsNullOrWhiteSpace($k)) { continue }
            if (-not $userAssist.ContainsKey($k) -or $userAssist[$k] -lt $lastRun) {
                $userAssist[$k] = $lastRun
            }
        }
    }
}

# ------------------------------------------------------------------
# 4. 바로가기 검사
# ------------------------------------------------------------------
function Get-LastRun([string]$exePath, [string]$lnkPath) {
    $dates = @()

    $exeName = [IO.Path]::GetFileName($exePath).ToUpperInvariant()
    if ($exeName -and $prefetch.ContainsKey($exeName)) { $dates += $prefetch[$exeName] }

    foreach ($k in @($exePath.ToLowerInvariant(),
                     [IO.Path]::GetFileName($exePath).ToLowerInvariant(),
                     $lnkPath.ToLowerInvariant(),
                     [IO.Path]::GetFileName($lnkPath).ToLowerInvariant())) {
        if ($k -and $userAssist.ContainsKey($k)) { $dates += $userAssist[$k] }
    }

    if ($dates.Count -gt 0) { return ($dates | Measure-Object -Maximum).Maximum }
    return $null
}

$shell = New-Object -ComObject WScript.Shell
$candidates = @()
$skipped = @()

foreach ($desktop in $desktops) {
    foreach ($file in Get-ChildItem -LiteralPath $desktop -File -ErrorAction SilentlyContinue) {
        $ext = $file.Extension.ToLowerInvariant()

        if ($ext -eq '.lnk') {
            $target = $null
            try { $target = $shell.CreateShortcut($file.FullName).TargetPath } catch { }

            # 대상 해석 불가(제어판 등 특수 바로가기) -> 안전하게 제외
            if ([string]::IsNullOrWhiteSpace($target)) {
                $skipped += [pscustomobject]@{ 이름 = $file.Name; 사유 = '대상 해석 불가(특수 바로가기)' }
                continue
            }
            # 폴더 바로가기 제외
            if (Test-Path -LiteralPath $target -PathType Container) {
                $skipped += [pscustomobject]@{ 이름 = $file.Name; 사유 = '폴더 바로가기' }
                continue
            }
            # 앱(.exe) 바로가기만 대상 - 문서 바로가기 제외
            if ([IO.Path]::GetExtension($target).ToLowerInvariant() -ne '.exe') {
                $skipped += [pscustomobject]@{ 이름 = $file.Name; 사유 = "문서/기타 바로가기 ($([IO.Path]::GetExtension($target)))" }
                continue
            }

            $lastRun = Get-LastRun $target $file.FullName
            $unused = if ($null -eq $lastRun) { $true } else { $lastRun -lt $Cutoff }
            if ($unused) {
                $candidates += [pscustomobject]@{
                    이름       = $file.Name
                    종류       = '앱(.lnk)'
                    대상       = $target
                    마지막실행 = if ($lastRun) { $lastRun.ToString('yyyy-MM-dd HH:mm') } else { '기록 없음' }
                    경로       = $file.FullName
                }
            }
        }
        elseif ($ext -eq '.url') {
            # 웹 바로가기: 실행 기록이 남지 않으므로 파일 마지막 액세스 시각으로 판단
            $lastUse = $file.LastAccessTime
            if ($lastUse -lt $Cutoff) {
                $candidates += [pscustomobject]@{
                    이름       = $file.Name
                    종류       = '웹(.url)'
                    대상       = (Select-String -LiteralPath $file.FullName -Pattern '^URL=(.+)' |
                                  Select-Object -First 1 | ForEach-Object { $_.Matches[0].Groups[1].Value })
                    마지막실행 = "$($lastUse.ToString('yyyy-MM-dd HH:mm')) (액세스 시각 기준)"
                    경로       = $file.FullName
                }
            }
        }
        # .lnk / .url 외의 파일(문서, 이미지 등)과 폴더는 어떤 경우에도 건드리지 않음
    }
}

# ------------------------------------------------------------------
# 5. 결과 표 출력
# ------------------------------------------------------------------
if ($skipped.Count -gt 0) {
    Write-Host "-- 보호되어 제외된 항목 (건드리지 않음) --" -ForegroundColor DarkGray
    $skipped | Format-Table -AutoSize | Out-String | Write-Host
}

if ($candidates.Count -eq 0) {
    Write-Host "최근 $Months개월간 사용하지 않은 앱 바로가기가 없습니다. 정리할 항목이 없습니다." -ForegroundColor Green
    return
}

Write-Host "== 삭제(이동) 후보: 최근 $Months개월간 사용 기록 없는 앱 바로가기 $($candidates.Count)개 ==" -ForegroundColor Cyan
$candidates | Format-Table 이름, 종류, 마지막실행, 대상 -AutoSize | Out-String -Width 200 | Write-Host

if (-not $prefetchAvailable) {
    Write-Host "※ Prefetch 미조회 상태입니다. '기록 없음' 항목은 실제로는 다른 방식(자동 시작 등)으로" -ForegroundColor Yellow
    Write-Host "  실행되고 있을 수 있으니 목록을 한 번 더 확인하세요." -ForegroundColor Yellow
    Write-Host ""
}

if ($ReportOnly) {
    Write-Host "[ReportOnly] 목록만 출력했습니다. 아무것도 이동하지 않았습니다." -ForegroundColor Green
    return
}

# ------------------------------------------------------------------
# 6. 승인 후 "정리된_아이콘" 폴더로 이동 (삭제하지 않음)
# ------------------------------------------------------------------
$answer = Read-Host "위 $($candidates.Count)개 바로가기를 바탕화면의 '정리된_아이콘' 폴더로 이동할까요? 삭제되지 않습니다. (Y/N)"
if ($answer -notmatch '^[yY]') {
    Write-Host "취소했습니다. 아무것도 변경하지 않았습니다." -ForegroundColor Yellow
    return
}

$archiveDir = Join-Path ([Environment]::GetFolderPath('Desktop')) '정리된_아이콘'
if (-not (Test-Path $archiveDir)) { New-Item -ItemType Directory -Path $archiveDir | Out-Null }

$logPath = Join-Path $archiveDir '이동내역.csv'
$moved = 0
foreach ($c in $candidates) {
    try {
        $dest = Join-Path $archiveDir ([IO.Path]::GetFileName($c.경로))
        $i = 1
        while (Test-Path -LiteralPath $dest) {
            $base = [IO.Path]::GetFileNameWithoutExtension($c.경로)
            $ext2 = [IO.Path]::GetExtension($c.경로)
            $dest = Join-Path $archiveDir "$base ($i)$ext2"
            $i++
        }
        Move-Item -LiteralPath $c.경로 -Destination $dest
        [pscustomobject]@{
            이동시각 = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            원래위치 = $c.경로
            이동위치 = $dest
            마지막실행 = $c.마지막실행
        } | Export-Csv -LiteralPath $logPath -Append -NoTypeInformation -Encoding UTF8
        $moved++
        Write-Host "  이동됨: $($c.이름)" -ForegroundColor Green
    }
    catch {
        Write-Host "  실패:   $($c.이름) - $($_.Exception.Message)" -ForegroundColor Red
    }
}

Write-Host ""
Write-Host "완료: $moved/$($candidates.Count)개를 '$archiveDir' 로 이동했습니다." -ForegroundColor Cyan
Write-Host "되돌리려면 해당 폴더에서 바로가기를 바탕화면으로 다시 끌어다 놓으면 됩니다. (이동내역.csv 참고)"
