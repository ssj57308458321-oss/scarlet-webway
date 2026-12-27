$ErrorActionPreference = 'Stop'
$RootDir = $PSScriptRoot
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -Path (Join-Path $RootDir '界面\骨骼编辑器.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing, System.Web.Extensions
$assetDir = Join-Path $RootDir '界面素材\856\无翼'
$form = New-Object Scarlet.Rig.BoneEditorForm($assetDir)
[System.Windows.Forms.Application]::Run($form)