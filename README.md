# Nudge

Persönliche iOS-App für bewusstes Bildschirmzeit-Nudging – mit Standort-Zonen, Zeitfenstern, eskalierenden Hürden (fiese Zeichen-Codes, Emoji-Suche, NFC-Tags, QR-Code), gemeinsamem Tagesbudget, Einstellungs-Sperre und Lern-App-Freischaltung (z. B. Koreanisch lernen).

## Features
- **Regeln nach Ort & Zeit:** Apps & Websites über Apples Bildschirmzeit-API (`FamilyControls` / `ManagedSettings` / `DeviceActivity`) pro Ort (z. B. *Zuhause*, *Arbeit*) und optionalem Zeitfenster begrenzen oder sofort sperren.
- **Gemeinsames Tagesbudget:** Optionales Gesamtlimit über mehrere Regeln hinweg.
- **Positives Nudging („Zeit verdienen“):** z. B. 10 Min. in deiner Koreanisch-App nutzen → schaltet automatisch +15 Min. YouTube wieder frei.
- **Eskalierende Freischalt-Hürden:**
  1. Verlängerung #1: 12 fiese Sonderzeichen (Copy & Paste blockiert)
  2. Verlängerung #2: Gemisch aus fiesen Zeichen & schwer zu findenden Emojis
  3. Ab Verlängerung #3: Zufällige Mischung aus NFC-Tag scannen, QR-Code scannen und immer längeren Codes
- **Einstellungs-Sperre („Lock-In“):** Regeln für 12 Std. bis 7 Tage einloggen; vorzeitige Notfall-Entsperrung nur über 55 fiese Zeichen mit Warnung.
- **Vorwarnungen:** Sanfte Push-Mitteilung vor Ablauf des Limits.

## Auf iPhone installieren
1. `Nudge.xcodeproj` in Xcode öffnen (oder über `xcodegen generate` neu erzeugen).
2. Sicherstellen, dass dein Apple Developer Account in Xcode unter *Einstellungen → Accounts* angemeldet ist (Team `YOUR_TEAM` ist bereits für alle 4 Targets hinterlegt).
3. iPhone **iPhone** auswählen und **Play (⌘R)** drücken – Xcode erstellt die lokalen Development-Profile (inkl. *Family Controls* & *NFC*) automatisch.
4. Beim ersten Öffnen auf dem iPhone **Bildschirmzeit**, **Standort („Immer“)** und **Mitteilungen** erlauben.
