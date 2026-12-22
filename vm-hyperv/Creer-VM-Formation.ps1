#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Crée la VM Hyper-V de formation MongoDB / Hazelcast : Rocky Linux 10.3,
    bureau GNOME, Bureau à distance (RDP) avec copier-coller, Docker Engine.

.DESCRIPTION
    1. Prépare un petit disque OEMDRV contenant le kickstart (installation automatique).
    2. Crée une VM génération 2 : Secure Boot pour Linux, CPU de l'hôte (x86-64-v3),
       mémoire fixe, disque système, ISO Rocky Linux 10.3.
    3. Lance l'installation et attend que la VM s'éteigne.
    4. Retire l'ISO et le disque OEMDRV, redémarre la VM sur son disque.
    5. Attend le premier démarrage (mises à jour, Docker, VS Code, RDP),
       puis crée un raccourci RDP sur le Bureau Windows.

.PARAMETER IsoPath
    Chemin de l'ISO Rocky-10.3-x86_64-dvd1.iso (DVD complet).

.EXAMPLE
    .\Creer-VM-Formation.ps1 -IsoPath C:\ISO\Rocky-10.3-x86_64-dvd1.iso

.EXAMPLE
    .\Creer-VM-Formation.ps1 -IsoPath D:\ISO\Rocky-10.3-x86_64-dvd1.iso -VMRoot D:\Hyper-V -MemoryGB 16
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $IsoPath,

    [ValidatePattern('^[a-z0-9-]{1,63}$')]
    [string] $VMName = 'rocky-formation',

    [string] $VMRoot = 'C:\Hyper-V',

    [ValidateRange(2, 16)]
    [int] $CPU = 4,

    [ValidateRange(8, 64)]
    [int] $MemoryGB = 12,

    [ValidateRange(40, 500)]
    [int] $DiskGB = 60,

    [string] $SwitchName = 'Default Switch',

    [ValidatePattern('^[a-z][a-z0-9_-]{0,31}$')]
    [string] $User = 'formation',

    # Lettres, chiffres et ! @ % + = . _ - uniquement (repris tel quel dans le kickstart)
    [ValidatePattern('^[A-Za-z0-9!@%+=._-]{8,64}$')]
    [string] $Password = 'Formation2027!',

    [string] $KickstartPath = (Join-Path $PSScriptRoot 'ks\rocky10-formation.ks'),

    [int] $InstallTimeoutMinutes = 90,

    [int] $FirstBootTimeoutMinutes = 60
)

$ErrorActionPreference = 'Stop'

function Write-Etape([string] $Message) {
    Write-Host ''
    Write-Host ("==> {0}  {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message) -ForegroundColor Cyan
}

# -----------------------------------------------------------------------------
Write-Etape 'Vérification des prérequis'
# -----------------------------------------------------------------------------
if (-not (Get-Command New-VM -ErrorAction SilentlyContinue)) {
    throw ("Hyper-V n'est pas activé. Dans un PowerShell administrateur : " +
           "Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All, puis redémarrez Windows.")
}
if (-not (Test-Path -LiteralPath $IsoPath)) { throw "ISO introuvable : $IsoPath" }
if ((Split-Path $IsoPath -Leaf) -notmatch '^Rocky-10\.') {
    Write-Warning "L'ISO ne semble pas être une Rocky Linux 10 : $(Split-Path $IsoPath -Leaf)"
}
if (-not (Test-Path -LiteralPath $KickstartPath)) { throw "Kickstart introuvable : $KickstartPath" }
if (Get-VM -Name $VMName -ErrorAction SilentlyContinue) {
    throw "Une VM nommée '$VMName' existe déjà. Supprimez-la ou choisissez un autre nom (-VMName)."
}
if (-not (Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue)) {
    throw "Commutateur virtuel '$SwitchName' introuvable. Commutateurs disponibles : $((Get-VMSwitch).Name -join ', ')"
}

$vmDir  = Join-Path $VMRoot $VMName
$osVhd  = Join-Path $vmDir "$VMName.vhdx"
$oemVhd = Join-Path $vmDir "$VMName-oemdrv.vhdx"
New-Item -ItemType Directory -Force -Path $vmDir | Out-Null

$drive = Get-PSDrive -Name ((Resolve-Path $vmDir).Path.Substring(0, 1))
if ($drive.Free -lt (($DiskGB + 5) * 1GB)) {
    Write-Warning ("Espace libre faible sur {0}: : {1:N0} Go pour un disque de {2} Go." -f $drive.Name, ($drive.Free / 1GB), $DiskGB)
}

# -----------------------------------------------------------------------------
Write-Etape 'Préparation du disque OEMDRV avec le kickstart'
# -----------------------------------------------------------------------------
$ks = [IO.File]::ReadAllText((Resolve-Path $KickstartPath).Path)
$ks = $ks.Replace('@@HOSTNAME@@', $VMName).Replace('@@USER@@', $User).Replace('@@PASSWORD@@', $Password)
$ks = $ks -replace "`r`n", "`n"          # Anaconda attend des fins de ligne Linux

if (Test-Path -LiteralPath $oemVhd) { Remove-Item -LiteralPath $oemVhd -Force }
New-VHD -Path $oemVhd -SizeBytes 128MB -Dynamic | Out-Null
$disk = Mount-VHD -Path $oemVhd -Passthru | Get-Disk
try {
    Initialize-Disk -Number $disk.Number -PartitionStyle MBR
    $part = New-Partition -DiskNumber $disk.Number -UseMaximumSize -AssignDriveLetter
    Format-Volume -Partition $part -FileSystem FAT32 -NewFileSystemLabel 'OEMDRV' -Confirm:$false | Out-Null
    $letter = (Get-Partition -DiskNumber $disk.Number -PartitionNumber $part.PartitionNumber).DriveLetter
    [IO.File]::WriteAllText("$($letter):\ks.cfg", $ks, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "Kickstart copié sur le volume OEMDRV ($($letter):)."
}
finally {
    Dismount-VHD -Path $oemVhd
}

# -----------------------------------------------------------------------------
Write-Etape "Création de la VM $VMName"
# -----------------------------------------------------------------------------
New-VM -Name $VMName -Generation 2 -MemoryStartupBytes ($MemoryGB * 1GB) `
       -NewVHDPath $osVhd -NewVHDSizeBytes ($DiskGB * 1GB) `
       -SwitchName $SwitchName -Path $VMRoot | Out-Null

Set-VM -Name $VMName -AutomaticCheckpointsEnabled $false -AutomaticStopAction ShutDown
Set-VMMemory -VMName $VMName -DynamicMemoryEnabled $false                 # pas de ballooning
Set-VMProcessor -VMName $VMName -Count $CPU -CompatibilityForMigrationEnabled $false   # CPU de l'hôte : x86-64-v3
Set-VMFirmware -VMName $VMName -EnableSecureBoot On -SecureBootTemplate MicrosoftUEFICertificateAuthority

# Interface de services d'invité (nom traduit selon la langue de Windows)
Get-VMIntegrationService -VMName $VMName |
    Where-Object { $_.Name -match "Guest Service|services d.invit" } |
    Enable-VMIntegrationService -ErrorAction SilentlyContinue

Add-VMHardDiskDrive -VMName $VMName -Path $oemVhd
$dvd = Add-VMDvdDrive -VMName $VMName -Path $IsoPath -Passthru
Set-VMFirmware -VMName $VMName -FirstBootDevice $dvd

Write-Host ("VM créée : {0} vCPU, {1} Go de RAM fixe, disque de {2} Go, commutateur '{3}'." -f $CPU, $MemoryGB, $DiskGB, $SwitchName)

# -----------------------------------------------------------------------------
Write-Etape "Installation automatique de Rocky Linux (jusqu'à $InstallTimeoutMinutes min)"
# -----------------------------------------------------------------------------
Start-VM -Name $VMName
Start-Process -FilePath vmconnect.exe -ArgumentList 'localhost', $VMName
Write-Host "La fenêtre de la VM s'ouvre. Au menu de démarrage, choisissez « Install Rocky Linux 10.3 »"
Write-Host "pour éviter le test du DVD (sinon il démarre seul au bout de 60 s)."
Write-Host "L'installation se déroule ensuite sans intervention ; la VM s'éteint à la fin."

$limite = (Get-Date).AddMinutes($InstallTimeoutMinutes)
do {
    Start-Sleep -Seconds 20
    $etat = (Get-VM -Name $VMName).State
    Write-Host -NoNewline '.'
} while ($etat -ne 'Off' -and (Get-Date) -lt $limite)
Write-Host ''
if ($etat -ne 'Off') {
    throw ("La VM ne s'est pas éteinte dans le délai. Regardez sa console : si l'installateur " +
           "attend une réponse, le kickstart n'a pas été trouvé (voir le guide, section Dépannage).")
}

# -----------------------------------------------------------------------------
Write-Etape 'Retrait du DVD et du disque OEMDRV, démarrage sur le disque système'
# -----------------------------------------------------------------------------
Get-VMDvdDrive -VMName $VMName | Remove-VMDvdDrive
Get-VMHardDiskDrive -VMName $VMName | Where-Object { $_.Path -eq $oemVhd } | Remove-VMHardDiskDrive
Remove-Item -LiteralPath $oemVhd -Force        # contient le mot de passe en clair

$osDrive = Get-VMHardDiskDrive -VMName $VMName | Where-Object { $_.Path -eq $osVhd }
Set-VMFirmware -VMName $VMName -FirstBootDevice $osDrive
Start-VM -Name $VMName

# -----------------------------------------------------------------------------
Write-Etape "Premier démarrage : mises à jour, Docker, VS Code, Bureau à distance (jusqu'à $FirstBootTimeoutMinutes min)"
# -----------------------------------------------------------------------------
$limite = (Get-Date).AddMinutes($FirstBootTimeoutMinutes)
$ip = $null
$rdpOk = $false
do {
    Start-Sleep -Seconds 30
    $ip = (Get-VMNetworkAdapter -VMName $VMName).IPAddresses |
          Where-Object { $_ -match '^\d{1,3}(\.\d{1,3}){3}$' } | Select-Object -First 1
    if ($ip) {
        $client = New-Object System.Net.Sockets.TcpClient
        try {
            $rdpOk = $client.ConnectAsync($ip, 3389).Wait(3000) -and $client.Connected
        } catch { $rdpOk = $false } finally { $client.Dispose() }
    }
    Write-Host -NoNewline '.'
} while (-not $rdpOk -and (Get-Date) -lt $limite)
Write-Host ''

if (-not $ip) {
    Write-Warning "Adresse IP de la VM non remontée par Hyper-V. Vérifiez la VM dans sa console."
}
elseif (-not $rdpOk) {
    Write-Warning ("Le Bureau à distance ne répond pas encore sur $($ip):3389. Dans la console de la VM, " +
                   "connectez-vous et consultez /var/log/formation-firstboot.log, puis lancez " +
                   "« sudo /opt/formation/activer-rdp.sh ».")
}

# -----------------------------------------------------------------------------
Write-Etape 'Raccourci de connexion'
# -----------------------------------------------------------------------------
& (Join-Path $PSScriptRoot 'Connecter-VM.ps1') -VMName $VMName -User $User -NoLaunch

Write-Host ''
Write-Host 'VM de formation prête.' -ForegroundColor Green
Write-Host ("  Bureau à distance : double-cliquez sur {0}.rdp sur votre Bureau Windows" -f $VMName)
Write-Host ("  Identifiants      : {0} / (mot de passe choisi), deux fois : accès RDP puis écran GNOME" -f $User)
if ($ip) { Write-Host ("  SSH               : ssh {0}@{1}" -f $User, $ip) }
Write-Host  '  Pensez à changer le mot de passe par défaut si la VM sort du poste de formation.'
