<#
.SYNOPSIS
    Retrouve l'adresse IP actuelle de la VM de formation, met à jour le raccourci
    RDP sur le Bureau Windows et ouvre la Connexion Bureau à distance.

.DESCRIPTION
    L'adresse du « Default Switch » de Hyper-V peut changer quand Windows redémarre :
    relancez ce script pour régénérer le raccourci avec la bonne adresse.
    Le presse-papiers est partagé dans les deux sens (texte, images, fichiers).

.EXAMPLE
    .\Connecter-VM.ps1

.EXAMPLE
    .\Connecter-VM.ps1 -VMName rocky-formation -NoLaunch
#>
[CmdletBinding()]
param(
    [string] $VMName = 'rocky-formation',
    [string] $User = 'formation',
    [int] $Width = 1600,
    [int] $Height = 900,
    [switch] $NoLaunch
)

$ErrorActionPreference = 'Stop'

$vm = Get-VM -Name $VMName -ErrorAction SilentlyContinue
if (-not $vm) { throw "VM '$VMName' introuvable (lancez ce script dans un PowerShell administrateur)." }
if ($vm.State -ne 'Running') {
    Write-Host "Démarrage de la VM $VMName..."
    Start-VM -Name $VMName
}

$ip = $null
$limite = (Get-Date).AddMinutes(5)
do {
    $ip = (Get-VMNetworkAdapter -VMName $VMName).IPAddresses |
          Where-Object { $_ -match '^\d{1,3}(\.\d{1,3}){3}$' } | Select-Object -First 1
    if (-not $ip) { Start-Sleep -Seconds 5 }
} while (-not $ip -and (Get-Date) -lt $limite)
if (-not $ip) { throw "Adresse IP de la VM introuvable. La VM a-t-elle fini de démarrer ?" }

$rdpFile = Join-Path ([Environment]::GetFolderPath('Desktop')) "$VMName.rdp"
$contenu = @(
    "full address:s:$($ip):3389"
    "username:s:$User"
    'prompt for credentials:i:1'
    'redirectclipboard:i:1'
    'authentication level:i:0'
    'screen mode id:i:1'
    "desktopwidth:i:$Width"
    "desktopheight:i:$Height"
    'smart sizing:i:1'
    'dynamic resolution:i:1'
    'session bpp:i:32'
    'audiomode:i:2'
)
Set-Content -LiteralPath $rdpFile -Value $contenu -Encoding Unicode

Write-Host "Adresse de la VM : $ip"
Write-Host "Raccourci RDP    : $rdpFile"
Write-Host "SSH              : ssh $User@$ip"

if (-not $NoLaunch) { Start-Process -FilePath mstsc.exe -ArgumentList "`"$rdpFile`"" }
