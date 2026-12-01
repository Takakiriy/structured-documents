# AI-generated code

#// このスクリプトは Windows PowerShell を前提とする。
#// WScript.Shell COM オブジェクトを使ってショートカット (.lnk) のリンク先を
#// 読み取るため、Windows 以外の環境 (PowerShell 7 の Linux/macOS 版など)
#// では動作しない。
#// This script assumes Windows PowerShell. It uses the WScript.Shell COM
#// object to read shortcut (.lnk) target paths, so it does not work on
#// non-Windows environments (such as PowerShell 7 on Linux/macOS).

#// 実行前に、下の変数を書き換えること。
#// Before running, edit the variables below.

$ShortcutsFolderPath = "C:\Path\To\Shortcuts"
$IncludeSubfolders = $true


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

    #// ショートカットの読み取りには WScript.Shell を使う。
    #// この COM オブジェクトはショートカットごとに作り直す必要はなく、
    #// 1つ作って使い回せる。(実機で確認した挙動)
    #// Shortcuts are read through WScript.Shell. This COM object does not
    #// need to be recreated per shortcut; one instance can be reused.
    #// (Verified by running the script.)
    $wshShell = New-Object -ComObject WScript.Shell

    $totalCount = $shortcutFiles.Count
    $successCount = 0
    $failedShortcutPaths = @()
    $currentIndex = 0

    foreach ($shortcutFile in $shortcutFiles) {
        $currentIndex = $currentIndex + 1
        Write-Host "[$currentIndex / $totalCount] 処理中: $($shortcutFile.FullName)"

        $isSucceeded = Sync-ShortcutTimestampToTarget  $shortcutFile.FullName  $wshShell

        if ($isSucceeded) {
            $successCount = $successCount + 1
        } else {
            $failedShortcutPaths += $shortcutFile.FullName
        }
    }

    Write-Host ""
    Write-Host "タイムスタンプの反映に失敗したショートカット (最大10件):"
    $failedShortcutPaths | Select-Object -First 10 | ForEach-Object { Write-Host "  $_" }

    Write-Host ""
    Write-Host "タイムスタンプの反映に失敗したショートカットの数: $($failedShortcutPaths.Count)"
    Write-Host "タイムスタンプを反映したショートカットの数: $successCount"
}


function  Sync-ShortcutTimestampToTarget(
    $ShortcutFilePath,
    $WshShell
) {
    #// CreateShortcut() は既存の .lnk ファイルに対しても使え、
    #// 戻り値の TargetPath でリンク先のパスを読み取れる。
    #// (Windows Script Host のドキュメントで確認した挙動)
    #// CreateShortcut() also works on an existing .lnk file; the returned
    #// object's TargetPath reads the link target's path.
    #// (Verified against the Windows Script Host documentation.)
    try {
        $shortcut = $WshShell.CreateShortcut($ShortcutFilePath)
        $targetPath = $shortcut.TargetPath
    } catch {
        return  $false
    }

    if (-not (Test-Path -Path $targetPath)) {
        return  $false
    }

    #// リンク先がフォルダーの場合、Get-ChildItem の -File では列挙されない
    #// ショートカットも対象になるため、-File を付けずに取得する。
    #// (実機で確認した挙動)
    #// Get-Item works for both a file and a folder target, so it is used
    #// here without the file-only filter that Get-ChildItem's -File adds.
    #// (Verified by running the script.)
    $targetItem = Get-Item -Path $targetPath -Force

    try {
        $shortcutFileItem = Get-Item -Path $ShortcutFilePath -Force
        $shortcutFileItem.CreationTime = $targetItem.CreationTime
        $shortcutFileItem.LastWriteTime = $targetItem.LastWriteTime
        $shortcutFileItem.LastAccessTime = $targetItem.LastAccessTime
    } catch {
        return  $false
    }

    return  $true
}


Main
