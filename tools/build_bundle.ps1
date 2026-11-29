<#
.SYNOPSIS
  Baut ein signiertes, optimiertes Release-Bundle (.aab) der Minimal-Todo-App.

.DESCRIPTION
  1. Sucht ein JDK (JAVA_HOME oder das JDK von Android Studio).
  2. Legt beim ersten Aufruf einen Signaturschlüssel an:
       %USERPROFILE%\.minimaltodo\minimaltodo-release.jks
     und schreibt Pfad und Passwort nach keystore.properties im Projektordner (nicht ins Git).
     WICHTIG: Schlüssel und keystore.properties sichern! Ohne denselben Schlüssel lassen sich
     spätere Versionen nicht als Update installieren/hochladen (Deinstallation = Daten weg).
  3. Führt die Unit-Tests aus und baut :app:bundleRelease (R8: Code- und Ressourcen-Verkleinerung).
     versionCode = Minuten seit 01.01.2026, steigt also mit jedem Build.
  4. Prüft die Signatur und legt das Bundle mit SHA-256 in dist\ ab.
  Mit -Apk wird zusätzlich ein signiertes APK zum direkten Installieren (Sideload) gebaut.

.EXAMPLE
  tools\build_bundle.cmd               (Doppelklick)
  tools\build_bundle.cmd -SkipTests
  tools\build_bundle.cmd -Apk
#>
param(
    [switch]$SkipTests,
    [switch]$Apk
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Fail($msg) { Write-Host "FEHLER: $msg" -ForegroundColor Red; exit 1 }

# --- JDK -------------------------------------------------------------------------------------
if (-not $env:JAVA_HOME -or -not (Test-Path (Join-Path $env:JAVA_HOME 'bin\java.exe'))) {
    $candidates = @(
        "$env:ProgramFiles\Android\Android Studio\jbr",
        "$env:LOCALAPPDATA\Programs\Android Studio\jbr",
        "${env:ProgramFiles(x86)}\Android\Android Studio\jbr"
    )
    $toolbox = Join-Path $env:LOCALAPPDATA 'JetBrains\Toolbox\apps'
    if (Test-Path $toolbox) {
        $candidates += Get-ChildItem $toolbox -Recurse -Directory -Filter jbr -ErrorAction SilentlyContinue | ForEach-Object FullName
    }
    $jdk = $candidates | Where-Object { $_ -and (Test-Path (Join-Path $_ 'bin\java.exe')) } | Select-Object -First 1
    if (-not $jdk) { Fail "Kein JDK gefunden. JAVA_HOME setzen oder Android Studio installieren." }
    $env:JAVA_HOME = $jdk
}
$keytool = Join-Path $env:JAVA_HOME 'bin\keytool.exe'
$jarsigner = Join-Path $env:JAVA_HOME 'bin\jarsigner.exe'
Write-Host "JDK: $env:JAVA_HOME"

# --- Signaturschlüssel ------------------------------------------------------------------------
$propsFile = Join-Path $root 'keystore.properties'
if (-not (Test-Path $propsFile)) {
    $dir = Join-Path $env:USERPROFILE '.minimaltodo'
    $jks = Join-Path $dir 'minimaltodo-release.jks'
    if (Test-Path $jks) {
        Fail "$jks existiert, aber keystore.properties fehlt. Datei aus deiner Sicherung zurücklegen (Passwort steht dort)."
    }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $bytes = New-Object byte[] 24
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $pw = ([Convert]::ToBase64String($bytes) -replace '[^A-Za-z0-9]', '')
    Write-Host "Lege Signaturschlüssel an: $jks"
    & $keytool -genkeypair -keystore $jks -storetype PKCS12 -alias minimaltodo -keyalg RSA -keysize 4096 `
        -validity 36500 -storepass $pw -keypass $pw -dname "CN=Minimal Todo, O=Privat" | Out-Null
    if ($LASTEXITCODE -ne 0) { Fail "keytool fehlgeschlagen" }
    $jksPath = $jks -replace '\\', '/'
    @(
        "# Signatur für Release-Builds (tools/build_bundle.ps1). NICHT ins Git, aber sicher aufbewahren!",
        "storeFile=$jksPath",
        "storePassword=$pw",
        "keyAlias=minimaltodo",
        "keyPassword=$pw"
    ) | Set-Content -Encoding ASCII $propsFile
    Write-Host ""
    Write-Host "Schlüssel angelegt. Bitte JETZT sichern (z. B. Passwortmanager/USB-Stick):" -ForegroundColor Yellow
    Write-Host "  $jks" -ForegroundColor Yellow
    Write-Host "  $propsFile" -ForegroundColor Yellow
    Write-Host ""
}

# --- Bauen ------------------------------------------------------------------------------------
$versionCode = [int][Math]::Floor(((Get-Date).ToUniversalTime() - [datetime]'2026-01-01').TotalMinutes)
$gradleText = Get-Content (Join-Path $root 'app\build.gradle.kts') -Raw
$versionName = if ($gradleText -match 'versionName\s*=\s*"([^"]+)"') { $Matches[1] } else { 'dev' }
$tasks = @(':app:bundleRelease')
if ($Apk) { $tasks += ':app:assembleRelease' }
if (-not $SkipTests) { $tasks = @(':app:testDebugUnitTest') + $tasks }
Write-Host "Baue Minimal Todo $versionName (versionCode $versionCode) ..."
& (Join-Path $root 'gradlew.bat') --console=plain @tasks "-PtodoVersionCode=$versionCode"
if ($LASTEXITCODE -ne 0) { Fail "Gradle-Build fehlgeschlagen" }

$aab = Get-ChildItem (Join-Path $root 'app\build\outputs\bundle\release') -Filter '*.aab' -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $aab) { Fail "Kein Bundle gefunden" }

# --- Signatur prüfen --------------------------------------------------------------------------
$check = & $jarsigner -verify $aab.FullName 2>&1 | Out-String
# Die Meldung ist sprachabhängig (de: "JAR verifiziert", en: "jar verified").
if ($check -notmatch '(?i)jar verifi' -or $check -match '(?i)unsigned|nicht signiert') { Fail "Bundle ist nicht signiert - keystore.properties pruefen.`n$check" }
Write-Host "Bundle-Signatur geprüft."

# --- Ablegen ----------------------------------------------------------------------------------
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmm'

function Publish($file, $ext) {
    $target = Join-Path $dist "Minimal-Todo-$versionName-$stamp.$ext"
    Copy-Item $file $target -Force
    $hash = (Get-FileHash $target -Algorithm SHA256).Hash.ToLower()
    "$hash  $(Split-Path -Leaf $target)" | Set-Content -Encoding ASCII "$target.sha256"
    $mb = [Math]::Round((Get-Item $target).Length / 1MB, 1)
    Write-Host "Fertig: $target ($mb MB)" -ForegroundColor Green
    Write-Host "SHA-256: $hash"
}
Publish $aab.FullName 'aab'

if ($Apk) {
    $apk = Get-ChildItem (Join-Path $root 'app\build\outputs\apk\release') -Filter '*.apk' |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $apk) { Fail "Kein APK gefunden" }
    if ($apk.Name -like '*unsigned*') { Fail "APK ist unsigniert - keystore.properties pruefen" }
    Publish $apk.FullName 'apk'
}
