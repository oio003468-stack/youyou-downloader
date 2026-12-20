' YouYou Downloader - silent launcher
' Usage: wscript //nologo launch.vbs [start|tray|stop|restart|status|open]
Option Explicit
Dim sh, fso, root, i, args
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
root = fso.GetParentFolderName(WScript.ScriptFullName)
args = ""
For i = 0 To WScript.Arguments.Count - 1
  args = args & " """ & WScript.Arguments(i) & """"
Next
If Len(args) = 0 Then args = " ""start"""
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & root & "\launcher.ps1""" & args, 0, False