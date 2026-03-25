# Intune VPP Token Monitoring (PRTG)

Dieses PowerShell-Script überwacht die Ablaufdaten von **Apple VPP
(Volume Purchase Program) Tokens** in Microsoft Intune und gibt die
Ergebnisse im Format eines **PRTG EXE/Script Advanced Sensors** aus.

------------------------------------------------------------------------

## 🚀 Features

-   Überwachung aller VPP Tokens im Tenant
-   Ermittlung des **frühesten Ablaufdatums**
-   Anzeige von:
    -   Tage bis Ablauf
    -   Stunden bis Ablauf
    -   Anzahl Tokens (gesamt / warning / critical / expired)
-   Erweiterte Informationen:
    -   Apple ID
    -   Organisation
    -   Standort
    -   Token-Status
    -   Sync-Status
-   Optional:
    -   Tage seit letztem Sync
    -   Tage seit letzter Aktualisierung
-   **PRTG-kompatible JSON-Ausgabe**
-   **ASCII-sichere Ausgabe** (keine Encoding-Probleme)
-   Detaillierte Fehlerausgabe bei Graph/API-Problemen

------------------------------------------------------------------------

## 📋 Voraussetzungen

-   PRTG Network Monitor
-   PowerShell (auf Probe oder Core Server)
-   Internetzugriff auf:
    -   login.microsoftonline.com
    -   graph.microsoft.com
-   Microsoft Intune Tenant

### 🔐 Microsoft Entra App Registration

Erforderliche Einstellungen:

-   API Permission (Application): DeviceManagementServiceConfig.Read.All
-   Admin Consent: erforderlich
-   Authentifizierung:
    -   Client ID
    -   Client Secret (Value!)

------------------------------------------------------------------------

## ⚙️ Verwendung in PRTG

### Sensor-Typ

EXE/Script Advanced

### Parameter

-TenantId "%scriptplaceholder1" -ClientId "%scriptplaceholder2"
-ClientSecret "%scriptplaceholder3" -WarningDays 30 -ErrorDays 7

### Platzhalter

-   %scriptplaceholder1 = Tenant ID
-   %scriptplaceholder2 = Client ID
-   %scriptplaceholder3 = Client Secret

------------------------------------------------------------------------

## 📊 Sensor-Channels

-   Days Until Earliest Expiry -- Tage bis zum frühesten Ablauf
-   Hours Until Earliest Expiry -- Stunden bis zum frühesten Ablauf
-   VPP Token Count -- Anzahl aller Tokens
-   Tokens In Warning -- Tokens unter Warning-Schwelle
-   Tokens Critical -- Tokens unter Error-Schwelle
-   Tokens Expired -- Bereits abgelaufene Tokens
-   Days Since Last Sync -- optional
-   Days Since Token Update -- optional

------------------------------------------------------------------------

## 🔔 Schwellenwerte

Standard:

-   Warning: 30 Tage
-   Error: 7 Tage

------------------------------------------------------------------------

## 🧠 Funktionsweise

1.  Authentifizierung gegen Microsoft Entra ID (Client Credentials Flow)

2.  Abruf der VPP Tokens über Microsoft Graph:

    https://graph.microsoft.com/beta/deviceAppManagement/vppTokens

3.  Auswertung:

    -   Ablaufdatum (`expirationDateTime`)
    -   Sync-Status (`lastSyncStatus`)
    -   Token-Status (`state`)
    -   Metadaten (Organisation, Standort)

4.  Rückgabe im PRTG JSON-Format

------------------------------------------------------------------------

## ⚠️ Wichtiger Hinweis

-   Das Script nutzt aktuell den **Microsoft Graph `/beta` Endpoint**
-   Änderungen an der API sind möglich
-   VPP Tokens müssen **jährlich erneuert werden (365 Tage)**

------------------------------------------------------------------------

## 🛠 Troubleshooting

### Fehler: Encoding / Unicode

PE231 - No mapping for Unicode character

✔️ Gelöst durch ASCII-Normalisierung im Script

------------------------------------------------------------------------

### Fehler: Authentication (400 / 401)

Prüfen: - Client Secret korrekt (Value, nicht ID!) - Admin Consent
gesetzt - Richtige Permission (`DeviceManagementServiceConfig.Read.All`)

------------------------------------------------------------------------

### Fehler: Keine Daten

-   VPP Token existiert im Tenant?
-   Intune korrekt konfiguriert?

------------------------------------------------------------------------

## 📌 Empfehlung

-   Sensor-Intervall: **1x täglich**
-   Primary Channel: Days Until Earliest Expiry

------------------------------------------------------------------------

## 📄 Lizenz

Intern / Custom Use\
(ggf. anpassen)

------------------------------------------------------------------------

## 👤 Autor

Patrick
