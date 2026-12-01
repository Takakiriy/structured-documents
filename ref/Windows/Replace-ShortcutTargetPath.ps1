# AI-generated code

#// このスクリプトは Windows PowerShell を前提とする。
#// WScript.Shell COM オブジェクトを使ってショートカット (.lnk) のリンク先を
#// 読み書きするため、Windows 以外の環境 (PowerShell 7 の Linux/macOS 版など)
#// では動作しない。
#// This script assumes Windows PowerShell. It uses the WScript.Shell COM
#// object to read and write shortcut (.lnk) target paths, so it does not
#// work on non-Windows environments (such as PowerShell 7 on Linux/macOS).

#// 実行前に、下の変数を書き換えること。
#// Before running, edit the variables below.

$ShortcutsFolderPath = "C:\Path\To\Shortcuts"
$IncludeSubfolders = $true
$PathPrefixBeforeReplace = "C:\Old\Path"
$PathPrefixAfterReplaceCandidates = @("D:\New\Path", "E:\New\Path")  #// 先頭から順に試し、置き換え後のパスが実在する最初の候補を使う


function  Main() {
    if (-not (Test-Path -Path $ShortcutsFolderPath -PathType Container)) {
        Write-Host "ERROR: フォルダーが見つかりません: $ShortcutsFolderPath" -ForegroundColor Red
        return
    }

    if ($IncludeSubfolders) {
        $shortcutFiles = Get-ChildItem -Path $ShortcutsFolderPath -Filter "*.lnk" -File -Recurse
    } else {
        $shortcutFiles = Get-ChildItem -Path $ShortcutsFolderPath -Filter "*.lnk" -File
    }

    #// ショートカットの読み書きには WScript.Shell を使う。
    #// この COM オブジェクトはショートカットごとに作り直す必要はなく、
    #// 1つ作って使い回せる。(実機で確認した挙動)
    #// Shortcuts are read and written through WScript.Shell. This COM
    #// object does not need to be recreated per shortcut; one instance
    #// can be reused. (Verified by running the script.)
    $wshShell = New-Object -ComObject WScript.Shell

    $totalCount = $shortcutFiles.Count
    $successCount = 0
    $failedShortcutPaths = @()
    $currentIndex = 0

    foreach ($shortcutFile in $shortcutFiles) {
        $currentIndex = $currentIndex + 1
        Write-Host "[$currentIndex / $totalCount] 処理中: $($shortcutFile.FullName)"

        $updateResult = Update-ShortcutTargetPath  $shortcutFile.FullName  $wshShell  $PathPrefixBeforeReplace  $PathPrefixAfterReplaceCandidates

        #// $updateResult は "Succeeded" (リンク先または作業フォルダーを
        #// 変更した)、"Failed" (リンク切れ、またはリンク先の置き換え候補が
        #// 見つからなかった)、"Skipped" (リンク先も作業フォルダーも
        #// 変更の必要がなかった) のいずれか。
        #// Skipped is not counted in either success or failure.
        if ($updateResult -eq "Succeeded") {
            $successCount = $successCount + 1
        } elseif ($updateResult -eq "Failed") {
            $failedShortcutPaths += $shortcutFile.FullName
        }
    }

    Write-Host ""
    Write-Host "置き換えに失敗したショートカット (最大10件):"
    $failedShortcutPaths | Select-Object -First 10 | ForEach-Object { Write-Host "  $_" }

    Write-Host ""
    Write-Host "置き換えに失敗したショートカットの数: $($failedShortcutPaths.Count)"
    Write-Host "置き換えたショートカットの数: $successCount"
}


function  Update-ShortcutTargetPath(
    $ShortcutFilePath,
    $WshShell,
    $PathPrefixBeforeReplace,
    $PathPrefixAfterReplaceCandidates
) {
    #// CreateShortcut() は既存の .lnk ファイルに対しても使え、
    #// 戻り値の TargetPath / Save() でリンク先の読み取りと書き込みができる。
    #// (Windows Script Host のドキュメントで確認した挙動)
    #// CreateShortcut() also works on an existing .lnk file; the returned
    #// object's TargetPath and Save() read and write the link target.
    #// (Verified against the Windows Script Host documentation.)
    try {
        $shortcut = $WshShell.CreateShortcut($ShortcutFilePath)
        $currentTargetPath = $shortcut.TargetPath
    } catch {
        return  "Failed"
    }

    #// リンク先が $PathPrefixBeforeReplace で始まる場合は置き換え候補を探し、
    #// 始まらない場合は現在のリンク先をそのまま使う(置き換え対象外でも
    #// 作業フォルダーの同期は行うため)。
    if ($currentTargetPath.StartsWith($PathPrefixBeforeReplace, [System.StringComparison]::OrdinalIgnoreCase)) {
        $effectiveTargetPath = Find-ExistingReplacedTargetPath  $currentTargetPath  $PathPrefixBeforeReplace  $PathPrefixAfterReplaceCandidates

        if ($null -eq $effectiveTargetPath) {
            return  "Failed"
        }
    } else {
        #// 置き換え対象外でも、現在のリンク先がどこにも存在しない
        #// (リンク切れ) なら失敗として扱う。
        if (-not (Test-Path -Path $currentTargetPath)) {
            return  "Failed"
        }

        $effectiveTargetPath = $currentTargetPath
    }

    #// 採用したリンク先が現在のリンク先と同じ文字列なら、リンク先の置き換えは
    #// 発生していない。ただし作業フォルダーがリンク先のフォルダーと
    #// ずれている場合は、リンク先が変わらなくても合わせる。
    $isTargetPathChanged = ($effectiveTargetPath -ne $currentTargetPath)
    $newWorkingDirectory = Split-Path -Path $effectiveTargetPath -Parent
    $isWorkingDirectoryChanged = ($shortcut.WorkingDirectory -ne $newWorkingDirectory)

    if ((-not $isTargetPathChanged) -and (-not $isWorkingDirectoryChanged)) {
        return  "Skipped"
    }

    #// Save() は .lnk ファイル自体の作成日時・更新日時・アクセス日時を
    #// 現在時刻に書き換える。エクスプローラーの日時列でのソート順を
    #// 変えないため、Save() の前後でこれら3つを読み取り、書き戻す。
    #// (実機で確認した挙動。確認した条件: Windows 11、NTFS。
    #// 他のファイルシステムでは挙動が異なる可能性がある)
    #// Save() rewrites the .lnk file's own creation, last-write and
    #// last-access timestamps to the current time. To keep Explorer's
    #// sort order by a date column unchanged, read these three
    #// timestamps before Save() and restore them after.
    #// (Verified by running the script. Tested on: Windows 11, NTFS.
    #// Behavior may differ on other file systems.)
    $shortcutFileItem = Get-Item -Path $ShortcutFilePath -Force
    $originalCreationTime = $shortcutFileItem.CreationTime
    $originalLastWriteTime = $shortcutFileItem.LastWriteTime
    $originalLastAccessTime = $shortcutFileItem.LastAccessTime

    try {
        $shortcut.TargetPath = $effectiveTargetPath
        $shortcut.WorkingDirectory = $newWorkingDirectory
        $shortcut.Save()

        $shortcutFileItem.CreationTime = $originalCreationTime
        $shortcutFileItem.LastWriteTime = $originalLastWriteTime
        $shortcutFileItem.LastAccessTime = $originalLastAccessTime
    } catch {
        return  "Failed"
    }

    return  "Succeeded"
}


function  Find-ExistingReplacedTargetPath(
    $CurrentTargetPath,
    $PathPrefixBeforeReplace,
    $PathPrefixAfterReplaceCandidates
) {
    #// 置き換え後のパスの候補を先頭から順に試し、実際にファイルかフォルダーが
    #// 存在する最初の候補を返す。候補はリンク先のドライブ構成の違いなどを
    #// 吸収するためのもので、存在確認の結果は実行時のファイルシステムの
    #// 状態によって変わる。(実機で確認した挙動)
    #// Tries the candidate replacement path prefixes in order and returns
    #// the first one whose resulting file or folder actually exists. The
    #// candidates absorb differences such as drive letters, and whether
    #// each one exists depends on the file system state at run time.
    #// (Verified by running the script.)
    $pathSuffixAfterPrefix = $CurrentTargetPath.Substring($PathPrefixBeforeReplace.Length)

    foreach ($pathPrefixAfterReplaceCandidate in $PathPrefixAfterReplaceCandidates) {
        $candidateTargetPath = $pathPrefixAfterReplaceCandidate + $pathSuffixAfterPrefix

        if (Test-Path -Path $candidateTargetPath) {
            return  $candidateTargetPath
        }
    }

    return  $null
}


Main
