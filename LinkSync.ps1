<#
.SYNOPSIS
LinkSync - Windows 目录 Junction 链接同步管理工具
.DESCRIPTION
支持批量创建、同步、清理、列出、清空一级目录 Junction 链接，支持 ~ 路径、预览模式、严格校验
.EXAMPLE
.\LinkSync.ps1 -SyncNow -Src "~\.xin\skills" -Dst "~\.agents\skills" -WhatIf
#>
param(
    [Parameter(Mandatory = $false)]
    [ValidateSet("create", "clean", "list", "prune", "sync")]
    [string]$Action,

    [string]$Src,
    [string]$Dst,

    [switch]$WhatIf,
    [switch]$Help,
    [switch]$NoColor,
    [switch]$SyncBack,
    [switch]$AllowCrossDrive,
    [switch]$Strict,
    [switch]$SyncNow
)

# 脚本基础信息
$script:ScriptVersion = "1.0.8"
$script:ScriptDir     = Split-Path -Parent $MyInvocation.MyCommand.Definition
$script:HadError      = $false

# ===================== 配置区：可自行修改 =====================
$script:LOG_FILE_NAME = "link_log.txt"
$script:LOG_MAX_SIZE_BYTES = 10MB  # 单日志文件最大 10MB，超过则滚动
# 配色
$script:COLOR_INFO    = [ConsoleColor]::Gray
$script:COLOR_SUCCESS = [ConsoleColor]::Green
$script:COLOR_SKIP    = [ConsoleColor]::Yellow
$script:COLOR_PREVIEW = [ConsoleColor]::Cyan
$script:COLOR_DELETE  = [ConsoleColor]::Red
$script:COLOR_GOOD    = [ConsoleColor]::DarkGreen
$script:COLOR_BROKEN  = [ConsoleColor]::DarkRed
$script:COLOR_ERROR   = [ConsoleColor]::Red
$script:COLOR_NORMAL  = [ConsoleColor]::White
$script:COLOR_DIR     = [ConsoleColor]::Gray
$script:COLOR_MOVE    = [ConsoleColor]::Magenta
# ================================================================

# 日志滚动初始化：超过大小则备份旧日志，新建空日志
function Initialize-LogFile {
    $logPath = Join-Path -Path $script:ScriptDir $script:LOG_FILE_NAME
    $oldLogPath = Join-Path -Path $script:ScriptDir "link_log.old.txt"

    if (Test-Path -LiteralPath $logPath) {
        $file = Get-Item -LiteralPath $logPath
        if ($file.Length -ge $script:LOG_MAX_SIZE_BYTES) {
            # 备份旧日志，覆盖已有备份
            Move-Item -LiteralPath $logPath -Destination $oldLogPath -Force
            New-Item -Path $logPath -ItemType File -Force | Out-Null
        }
    }
    else {
        New-Item -Path $logPath -ItemType File -Force | Out-Null
    }
    return $logPath
}

# 解析 ~ 为用户目录，兼容 ~/.xxx 、~\.xxx 写法
function Resolve-TildePath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $Path }
    $homePath = [Environment]::GetFolderPath("UserProfile")
    $Path = $Path -replace "^~(?=[\\/.]|$)", $homePath
    $Path = [System.IO.Path]::GetFullPath($Path)
    try {
        return (Resolve-Path -LiteralPath $Path -ErrorAction Stop).Path
    }
    catch {
        return $Path
    }
}

# 读取 Junction 真实目标路径
function Get-JunctionTarget {
    param([string]$Path)
    try {
        $item = Get-Item -LiteralPath $Path -ErrorAction Stop
        if ($item.LinkType -eq 'Junction') {
            return $item.Target
        }
        return $null
    }
    catch {
        return $null
    }
}

# 统一日志输出：控制台带颜色，文件纯文本 UTF-8
function Write-Log {
    param(
        [Parameter(Mandatory = $true)]
        [string]$msg,
        [ConsoleColor]$FgColor,
        [switch]$SkipLog
    )
    $line = "$(Get-Date -Format 'HH:mm:ss') $msg"
    if ($script:NoColor) {
        Write-Host $line
    }
    else {
        Write-Host $line -ForegroundColor $FgColor
    }
    if (-not $SkipLog -and $script:logPath) {
        $line | Out-File -FilePath $script:logPath -Append -Encoding utf8
    }
}

# 检查是否管理员权限
function Test-IsAdmin {
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# 归一化为带结尾分隔符的绝对路径（用于比较嵌套关系）
function Get-NormalizedDirPath {
    param([string]$Path)
    $p = [System.IO.Path]::GetFullPath($Path)
    $sep = [System.IO.Path]::DirectorySeparatorChar.ToString()
    if (-not $p.EndsWith($sep)) { $p += $sep }
    return $p
}

# 判断两个路径是否相同或互相嵌套：Src/Dst 套娃会造出指向自身的链接环
function Test-PathsOverlap {
    param([string]$A, [string]$B)
    $a = Get-NormalizedDirPath $A
    $b = Get-NormalizedDirPath $B
    $cmp = [System.StringComparison]::OrdinalIgnoreCase
    return ($a.Equals($b, $cmp) -or $a.StartsWith($b, $cmp) -or $b.StartsWith($a, $cmp))
}

# 收尾提示：预览模式下不谎报"已完成"
function Write-Completion {
    param([string]$What)
    if ($script:WhatIf) {
        Write-Log "===== 预览结束：${What}未执行 =====" -FgColor $script:COLOR_PREVIEW -SkipLog
    }
    else {
        Write-Log "===== ${What}完成 =====" -FgColor $script:COLOR_NORMAL
    }
}

# 删除 Junction / 目录符号链接：只删链接本身，绝不递归、绝不触碰目标内容
function Remove-LinkEntry {
    param([string]$Path)
    try {
        [System.IO.Directory]::Delete($Path, $false)
        return $true
    }
    catch {
        Write-Log "DEL_FAIL : $Path 删除失败：$_" -FgColor $script:COLOR_ERROR
        $script:HadError = $true
        return $false
    }
}

# 输出帮助文本
function Show-HelpText {
    $lines = @()
    $lines += 'LinkSync.ps1 v' + $script:ScriptVersion
    $lines += 'LinkSync - Windows 目录 Junction 链接同步管理工具'
    $lines += ''
    $lines += '用法：'
    $lines += '  .\LinkSync.ps1 -Action <create|clean|list|prune|sync> [-Src "源路径"] -Dst "目标路径" [可选参数]'
    $lines += '  .\LinkSync.ps1 -SyncNow -Src "源路径" -Dst "目标路径" [可选参数]'
    $lines += ''
    $lines += '核心参数：'
    $lines += '  -Action         动作类型'
    $lines += '                  create  批量创建源目录一级子文件夹的 Junction 链接到目标（跳过已存在）'
    $lines += '                  sync    差集同步：源新增则建链接，源删除则删对应链接'
    $lines += '                  clean   仅删除目标目录内失效的 Junction 链接'
    $lines += '                  prune   删除目标目录内全部 Junction 链接（真实目录保留）'
    $lines += '                  list    列出目标目录内所有条目，区分正常链接/失效链接/真实目录/文件'
    $lines += '  -SyncNow        快捷模式：等价 -Action sync -SyncBack'
    $lines += '  -Src            源目录（create / sync 必填）；支持 ~ 指代用户目录，如 ~\.xin\skills'
    $lines += '  -Dst            目标目录（所有动作必填）；支持 ~ 指代用户目录'
    $lines += ''
    $lines += '可选参数：'
    $lines += '  -WhatIf         预览模式，只打印不执行，不写入日志'
    $lines += '  -NoColor        关闭控制台彩色输出，适合管道/重定向'
    $lines += '  -SyncBack       sync 专属：目标内同名真实目录自动移动到源，原地创建 Junction'
    $lines += '  -AllowCrossDrive配合 -SyncBack：允许跨盘符移动（默认禁止，跨盘为复制+删除，风险高）'
    $lines += '  -Strict         sync 专属：SyncBack 完成后，目标仍有无关真实目录则直接退出'
    $lines += '  -Help           打印本帮助'
    $lines += ''
    $lines += '示例：'
    $lines += '  # 预览同步（推荐先跑）'
    $lines += '  .\LinkSync.ps1 -SyncNow -Src "~\.xin\skills" -Dst "~\.agents\skills" -WhatIf'
    $lines += '  # 执行同步+回移+严格校验'
    $lines += '  .\LinkSync.ps1 -SyncNow -Src "D:\src" -Dst "D:\dst" -Strict'
    $lines += '  # 列出链接状态'
    $lines += '  .\LinkSync.ps1 -Action list -Dst "D:\dst"'
    $lines += ''
    $lines += '说明：'
    $lines += '  1. 所有删除操作仅移除 Junction 链接本身，绝不会删除源目录内的真实文件'
    $lines += '  2. SyncBack 移动目录遇同名冲突自动跳过，不会覆盖源数据'
    $lines += '  3. 仅遍历一级目录，不会递归操作子目录'
    $lines += '  4. 日志文件 link_log.txt 生成在脚本所在目录，单文件最大 10MB，超出自动滚动备份'
    $lines += '  5. -Src 与 -Dst 不能相同或互相嵌套，避免创建指向自身的链接环'
    $lines += '  6. 仅识别 Junction；目录符号链接不归本工具管理，不会被删除或搬动'
    Write-Host ($lines -join "`n")
}

# ===================== 主逻辑入口 =====================

# 初始化日志（脚本目录，自动滚动）
$script:logPath = Initialize-LogFile

# 快捷模式转换
if ($SyncNow) {
    if ($Action -and $Action -ne "sync") {
        Write-Log "INFO: -SyncNow 生效，覆盖 -Action=$Action => sync" -FgColor $script:COLOR_INFO
    }
    $Action = "sync"
    $SyncBack = $true
}

# 无参数 / 帮助 直接输出
if ($Help -or (-not $Action)) {
    Show-HelpText
    exit 0
}

# 展开波浪路径
if ($Src) { $Src = Resolve-TildePath $Src }
if ($Dst) { $Dst = Resolve-TildePath $Dst }

# 必填参数校验
$pathValid = $true
if (($Action -eq "create" -or $Action -eq "sync") -and [string]::IsNullOrWhiteSpace($Src)) {
    Write-Log "ERROR: Action=$Action 必须指定 -Src 参数" -FgColor $script:COLOR_ERROR
    $pathValid = $false
}
if ([string]::IsNullOrWhiteSpace($Dst)) {
    Write-Log "ERROR: 必须指定 -Dst 参数" -FgColor $script:COLOR_ERROR
    $pathValid = $false
}
if (-not $pathValid) {
    Show-HelpText
    exit 1
}

# 源与目标不得相同或互相嵌套：否则会把目录链接成自己的子目录，形成无限递归
if (($Action -eq "create" -or $Action -eq "sync") -and (Test-PathsOverlap $Src $Dst)) {
    Write-Log "ERROR: -Src 与 -Dst 不能相同或互相嵌套：$Src / $Dst" -FgColor $script:COLOR_ERROR
    exit 1
}

# 非预览模式下管理员权限提示
if (($Action -eq "create" -or $Action -eq "sync") -and (-not $WhatIf) -and (-not (Test-IsAdmin))) {
    Write-Log "WARNING: 当前非管理员权限，创建 Junction 可能失败，建议以管理员终端运行" -FgColor $script:COLOR_PREVIEW
}

# 目标目录不存在时自动创建（仅 create/sync）
if (-not (Test-Path -LiteralPath $Dst)) {
    if ($Action -eq "create" -or $Action -eq "sync") {
        $null = New-Item -ItemType Directory -Path $Dst -Force
        Write-Log "INFO: 自动创建目标目录 $Dst" -FgColor $script:COLOR_INFO
    }
    else {
        Write-Log "ERROR: 目标目录不存在：$Dst" -FgColor $script:COLOR_ERROR
        exit 1
    }
}

# 动作分发
switch ($Action) {
    "create" {
        if (-not (Test-Path -LiteralPath $Src)) {
            Write-Log "ERROR: 源目录不存在：$Src" -FgColor $script:COLOR_ERROR
            exit 1
        }
        if ($WhatIf) {
            Write-Log "===== [预览模式] 将要创建一级目录 Junction =====" -FgColor $script:COLOR_PREVIEW -SkipLog
        }
        else {
            Write-Log "===== 开始批量创建一级目录 Junction =====" -FgColor $script:COLOR_NORMAL
        }

        foreach ($dir in @(Get-ChildItem -LiteralPath $Src -Directory)) {
            $linkPath = Join-Path -Path $Dst $dir.Name
            if (-not (Test-Path -LiteralPath $linkPath)) {
                if ($WhatIf) {
                    Write-Log "PREVIEW : $linkPath -> $($dir.FullName)" -FgColor $script:COLOR_PREVIEW -SkipLog
                }
                else {
                    cmd /c mklink /J "`"$linkPath`"" "`"$($dir.FullName)`""
                    if ($LASTEXITCODE -ne 0) {
                        Write-Log "CREATE_FAIL : $linkPath -> $($dir.FullName) (退出码 $LASTEXITCODE)" -FgColor $script:COLOR_ERROR
                        $script:HadError = $true
                    }
                    else {
                        Write-Log "CREATE : $linkPath -> $($dir.FullName)" -FgColor $script:COLOR_SUCCESS
                    }
                }
            }
            else {
                Write-Log "SKIP : $linkPath 已存在" -FgColor $script:COLOR_SKIP
            }
        }
        Write-Completion "创建任务"
    }

    "clean" {
        if ($WhatIf) {
            Write-Log "===== [预览模式] 将要清理失效 Junction（仅第一层） =====" -FgColor $script:COLOR_PREVIEW -SkipLog
        }
        else {
            Write-Log "===== 开始清理失效 Junction（仅第一层） =====" -FgColor $script:COLOR_NORMAL
        }
        foreach ($item in @(Get-ChildItem -LiteralPath $Dst)) {
            $target = Get-JunctionTarget $item.FullName
            if ($null -ne $target) {
                if (-not (Test-Path -LiteralPath $target)) {
                    if ($WhatIf) {
                        Write-Log "PREVIEW_DEL_BROKEN : $($item.FullName) -> $target" -FgColor $script:COLOR_PREVIEW -SkipLog
                    }
                    else {
                        if (Remove-LinkEntry $item.FullName) {
                            Write-Log "DEL_BROKEN : $($item.FullName) -> $target" -FgColor $script:COLOR_DELETE
                        }
                    }
                }
                else {
                    Write-Log "OK : $($item.FullName) -> $target" -FgColor $script:COLOR_GOOD
                }
            }
        }
        Write-Completion "清理任务"
    }

    "list" {
        Write-Log "===== 列出所有条目状态（仅第一层，只读） =====" -FgColor $script:COLOR_NORMAL
        foreach ($item in @(Get-ChildItem -LiteralPath $Dst)) {
            $target = Get-JunctionTarget $item.FullName
            if ($null -ne $target) {
                if (Test-Path -LiteralPath $target) {
                    Write-Log "LIST_OK : $($item.FullName) -> $target" -FgColor $script:COLOR_GOOD
                }
                else {
                    Write-Log "LIST_BROKEN : $($item.FullName) -> $target" -FgColor $script:COLOR_BROKEN
                }
            }
            else {
                if ($item -is [System.IO.DirectoryInfo]) {
                    if ($item.LinkType) {
                        Write-Log "LIST_SYMLINK : $($item.FullName) -> $($item.Target) [目录符号链接，不归本工具管理]" -FgColor $script:COLOR_SKIP
                    }
                    else {
                        Write-Log "LIST_DIR : $($item.FullName) [真实目录]" -FgColor $script:COLOR_DIR
                    }
                }
                else {
                    Write-Log "LIST_FILE : $($item.FullName) [普通文件]" -FgColor $script:COLOR_NORMAL
                }
            }
        }
        Write-Log "===== 清单输出完成 =====" -FgColor $script:COLOR_NORMAL
    }

    "prune" {
        if ($WhatIf) {
            Write-Log "===== [预览模式] 将要删除全部 Junction（真实目录保留） =====" -FgColor $script:COLOR_PREVIEW -SkipLog
        }
        else {
            Write-Log "===== 开始删除全部 Junction（真实目录保留） =====" -FgColor $script:COLOR_NORMAL
        }
        foreach ($item in @(Get-ChildItem -LiteralPath $Dst)) {
            $target = Get-JunctionTarget $item.FullName
            if ($null -ne $target) {
                if ($WhatIf) {
                    Write-Log "PREVIEW_DEL : $($item.FullName) -> $target" -FgColor $script:COLOR_PREVIEW -SkipLog
                }
                else {
                    if (Remove-LinkEntry $item.FullName) {
                        Write-Log "DEL_ALL : $($item.FullName) -> $target" -FgColor $script:COLOR_DELETE
                    }
                }
            }
        }
        Write-Completion "清空任务"
    }

    "sync" {
        if (-not (Test-Path -LiteralPath $Src)) {
            Write-Log "ERROR: 源目录不存在：$Src" -FgColor $script:COLOR_ERROR
            exit 1
        }
        if ($WhatIf) {
            Write-Log "===== [预览模式] 同步 Junction：新增 + 清理 =====" -FgColor $script:COLOR_PREVIEW -SkipLog
        }
        else {
            Write-Log "===== 开始同步 Junction：新增 + 清理 =====" -FgColor $script:COLOR_NORMAL
        }

        # 第一步：SyncBack 回移真实目录
        if ($SyncBack) {
            Write-Log "----- SyncBack 启用：回移目标真实目录到源 -----" -FgColor $script:COLOR_MOVE -SkipLog:$WhatIf
            foreach ($dstItem in @(Get-ChildItem -LiteralPath $Dst)) {
                if ($dstItem -isnot [System.IO.DirectoryInfo]) { continue }
                # Junction 由本工具管理，跳过；其它链接（目录符号链接）不搬动
                if ($dstItem.LinkType -eq 'Junction') { continue }
                if ($dstItem.LinkType) {
                    Write-Log "SYNCBACK_SKIP_LINK : 非 Junction 链接，跳过：$($dstItem.FullName) [$($dstItem.LinkType)]" -FgColor $script:COLOR_SKIP -SkipLog:$WhatIf
                    continue
                }

                $name = $dstItem.Name
                $dstFull = $dstItem.FullName
                $srcFull = Join-Path -Path $Src $name

                if (Test-Path -LiteralPath $srcFull) {
                    Write-Log "SYNCBACK_CONFLICT : 源已存在同名目录，跳过：$dstFull" -FgColor $script:COLOR_ERROR -SkipLog:$WhatIf
                    continue
                }

                $srcDrive = [System.IO.Path]::GetPathRoot($srcFull)
                $dstDrive = [System.IO.Path]::GetPathRoot($dstFull)
                if ($srcDrive -ne $dstDrive -and -not $AllowCrossDrive) {
                    Write-Log "SYNCBACK_CROSSDRIVE : 跨盘移动已禁止，跳过：$dstFull -> $srcFull" -FgColor $script:COLOR_ERROR -SkipLog:$WhatIf
                    continue
                }

                if ($WhatIf) {
                    Write-Log "SYNCBACK_PREVIEW : $dstFull ==> $srcFull ，原地创建链接" -FgColor $script:COLOR_PREVIEW -SkipLog
                }
                else {
                    try {
                        Move-Item -LiteralPath $dstFull -Destination $srcFull -ErrorAction Stop
                        Write-Log "SYNCBACK_MOVE : $dstFull ==> $srcFull" -FgColor $script:COLOR_MOVE
                        cmd /c mklink /J "`"$dstFull`"" "`"$srcFull`""
                        if ($LASTEXITCODE -ne 0) {
                            Write-Log "SYNCBACK_LINK_FAIL : $dstFull -> $srcFull (退出码 $LASTEXITCODE)" -FgColor $script:COLOR_ERROR
                            $script:HadError = $true
                        }
                        else {
                            Write-Log "SYNCBACK_LINK : $dstFull -> $srcFull" -FgColor $script:COLOR_SUCCESS
                        }
                    }
                    catch {
                        Write-Log "SYNCBACK_FAIL : $dstFull 操作失败：$_" -FgColor $script:COLOR_ERROR
                        $script:HadError = $true
                    }
                }
            }
        }

        # 刷新源目录列表（SyncBack 移动后更新，空目录安全）
        $srcDirList = @(Get-ChildItem -LiteralPath $Src -Directory)
        if ($srcDirList.Count -gt 0) {
            $srcNamesLower = $srcDirList.Name | ForEach-Object { $_.ToLowerInvariant() }
        }
        else {
            $srcNamesLower = @()
        }

        # Strict 后置校验
        if ($Strict) {
            Write-Log "----- Strict 校验：检查无关真实目录 -----" -FgColor $script:COLOR_INFO -SkipLog:$WhatIf
            $badDirs = @()
            foreach ($item in @(Get-ChildItem -LiteralPath $Dst)) {
                if ($item -isnot [System.IO.DirectoryInfo]) { continue }
                if ($null -ne (Get-JunctionTarget $item.FullName)) { continue }
                if ($item.Name.ToLowerInvariant() -notin $srcNamesLower) {
                    $badDirs += $item.FullName
                }
            }
            if ($badDirs.Count -gt 0) {
                Write-Log "STRICT_ERROR : 发现无关真实目录：$($badDirs -join ', ')" -FgColor $script:COLOR_ERROR
                exit 1
            }
            Write-Log "STRICT_OK : 无无关真实目录" -FgColor $script:COLOR_SUCCESS -SkipLog:$WhatIf
        }

        # 第二步：源新增 -> 目标建链接
        foreach ($dir in $srcDirList) {
            $linkPath = Join-Path -Path $Dst $dir.Name
            if (-not (Test-Path -LiteralPath $linkPath)) {
                if ($WhatIf) {
                    Write-Log "SYNC_PREVIEW_ADD : $linkPath -> $($dir.FullName)" -FgColor $script:COLOR_PREVIEW -SkipLog
                }
                else {
                    cmd /c mklink /J "`"$linkPath`"" "`"$($dir.FullName)`""
                    if ($LASTEXITCODE -ne 0) {
                        Write-Log "SYNC_ADD_FAIL : $linkPath -> $($dir.FullName) (退出码 $LASTEXITCODE)" -FgColor $script:COLOR_ERROR
                        $script:HadError = $true
                    }
                    else {
                        Write-Log "SYNC_ADD : $linkPath -> $($dir.FullName)" -FgColor $script:COLOR_SUCCESS
                    }
                }
            }
            else {
                Write-Log "SYNC_SKIP : $linkPath 已存在" -FgColor $script:COLOR_SKIP
            }
        }

        # 第三步：目标多余链接 -> 删除
        foreach ($item in @(Get-ChildItem -LiteralPath $Dst)) {
            $target = Get-JunctionTarget $item.FullName
            if ($null -ne $target) {
                if ($item.Name.ToLowerInvariant() -notin $srcNamesLower) {
                    if ($WhatIf) {
                        Write-Log "SYNC_PREVIEW_DEL : $($item.FullName) -> $target (源中无同名目录)" -FgColor $script:COLOR_PREVIEW -SkipLog
                    }
                    else {
                        if (Remove-LinkEntry $item.FullName) {
                            Write-Log "SYNC_DEL : $($item.FullName) -> $target (源中无同名目录)" -FgColor $script:COLOR_DELETE
                        }
                    }
                }
            }
        }

        Write-Completion "同步任务"
    }
}

# 有链接创建/删除失败时返回非 0，方便脚本与 CI 判断
if ($script:HadError) { exit 1 }
exit 0
