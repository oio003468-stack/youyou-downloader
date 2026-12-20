param(
    [string]$Start = '',
    [string]$Out = ''
)

Add-Type -AssemblyName System.Windows.Forms | Out-Null

$dlg = New-Object System.Windows.Forms.FolderBrowserDialog
$dlg.Description = '选择视频下载保存目录'
$dlg.ShowNewFolderButton = $true
if ($Start -and (Test-Path -LiteralPath $Start)) { $dlg.SelectedPath = $Start }

$res = $dlg.ShowDialog()
if ($res -eq [System.Windows.Forms.DialogResult]::OK -and $Out) {
    [System.IO.File]::WriteAllText($Out, $dlg.SelectedPath, (New-Object System.Text.UTF8Encoding($false)))
}
