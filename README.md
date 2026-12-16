# Nudge

Nudge ist eine persönliche iPhone-App für Bildschirmzeit. Eine Regel kann mehrere Apps und Websites zusammenfassen. Du bestimmst, wann und wo ein Limit gilt und wie du nach einer Sperre Zeit zurückbekommst.

[Offene Ideen](IDEEN.md) · [Prüfung auf dem iPhone](#auf-dem-iphone-prüfen)

## Die erste Regel

1. Öffne **Heute** und wähle eine Vorlage oder **Eigene Regel erstellen**.
2. Erlaube Bildschirmzeit. Wähle die Apps, Kategorien und Websites, die sich ein Limit teilen sollen. Eine manuell eingetragene Website wird mitgesperrt. Ihre Nutzung zählt nicht zum Minutenlimit.
3. Wähle ein tägliches Limit oder einen Wochenplan. Ein Ort ist optional. Für automatische Ortswechsel im Hintergrund ist die Standortfreigabe „Immer“ vorgesehen.
4. Lege unter **Freischalten** die Hürden fest. Speichere die Regel und prüfe sie unter **Heute**. Unter **Einrichtung** kannst du Mitteilungen für Vorwarnungen aktivieren, NFC-Tags anlernen, QR-Codes einrichten und Hürden ausprobieren.

## Wochenplan und Tagesbudget

Unter **Regeln → Regel öffnen → Ort & Zeit → Wochenplan** kannst du für dieselbe Auswahl mehrere Zeiträume hinterlegen. Ein Beispiel für eine gemeinsame Regel für YouTube, X und eine Website ist dieser Plan.

| Tage | Zeitraum | Gemeinsames Limit für die Auswahl |
| --- | --- | --- |
| Mo–Fr | 17–22 Uhr | 30 Minuten |
| Sa–So | 7–22 Uhr | 60 Minuten |
| Täglich | 22–7 Uhr | Sofort sperren, keine Freischaltung |

So bleibt die Nutzung werktags von 7 bis 17 Uhr frei. Jeder Zeitraum hat sein eigenes Limit. Bei einer Nacht zählt der Starttag. Zeiträume müssen mindestens 15 Minuten lang sein und dürfen sich nicht überschneiden. Wische nach rechts zum Kopieren und nach links zum Löschen.

**Sofort sperren** blockiert zu Beginn des Zeitraums. **Keine Freischaltung** schließt für diesen Zeitraum auch Lernboni aus. Außerhalb der Zeiträume greift diese Regel nicht. Andere Regeln können weiterhin sperren.

Das **Tagesbudget** unter **Regeln** verbindet mehrere Regeln. Es kann auch frühere Nutzung am selben Tag berücksichtigen. Lass „Zum Tagesbudget zählen“ für reine Abendlimits ausgeschaltet. Eine einzelne Verlängerung hebt ein aufgebrauchtes Tagesbudget nicht auf.

## Restzeit und Dynamic Island

Bei einer aktiven Regel mit messbarer Nutzung zeigt **Heute** die geschätzte Restzeit. Wenn das gemeinsame Tagesbudget knapper ist, zeigt Nudge diesen Wert. Mit **Live** erscheint die Anzeige auf dem Sperrbildschirm und in der Dynamic Island. **Beenden** blendet sie aus. Es gibt kein Home-Bildschirm-Widget.

Nudge verwendet die letzten von iOS gemeldeten Nutzungswerte. Bis 30 Minuten Limit liegen die Messpunkte eine Minute auseinander, bis 90 Minuten zwei Minuten und darüber fünf Minuten. Die letzten fünf Minuten werden einzeln erfasst. Meldungen können sich verzögern. Bei veralteten Daten erscheint „Stand prüfen“.

### Optional beim App-Wechsel ein- und ausblenden

Ohne Automation bleibt die manuell gestartete Anzeige beim Wechsel sichtbar. Für den automatischen Wechsel legst du in **Kurzbefehle → Automation → + → App** zwei persönliche Automationen an. Wähle jeweils dieselben Apps, **Sofort ausführen** und dieselbe Nudge-Regel.

| Auslöser | Nudge-Aktion |
| --- | --- |
| Wird geöffnet | Restzeit anzeigen |
| Wird geschlossen | Restzeit ausblenden |

Einzelne Websites lösen keine App-Automation aus. Die Anleitung steht auch unter **Einrichtung → Restzeit in der Dynamic Island**.

## Hürden und Lernen

**Schnelle Wiederholung erkennen** ist bei neuen Regeln standardmäßig aktiv. Wer innerhalb von zehn Minuten nach Ende einer Verlängerung erneut freischalten möchte, bekommt eine höhere Stufe. Bei 15 Minuten Bonus sinkt die Zeit auf 13 und dann auf 11 Minuten. Nach 30 Minuten Pause gilt wieder Stufe 1. Die optionale Wartezeit ist anfangs ausgeschaltet.

Je nach Auswahl beginnt die erste Stufe mit einem Zeichencode, die zweite enthält Emojis. Ab Stufe 3 können längere Codes, NFC-Tags und QR-Codes vorkommen. Ein Tagesmaximum für Hürden ist optional. Beim Lernen bleibt die eingestellte Belohnung erhalten.

| | Lernhürde | Tagesbonus |
| --- | --- | --- |
| Was zählt? | Neue Lernzeit seit der Sperre dieser Regel | Heute bereits gelernte Zeit aus allen aktiven Lernregeln. Dieselbe App zählt einmal. |
| Wie wird sie genutzt? | Automatisch beim Erreichen der eingestellten Lernzeit | Ab standardmäßig 15 Minuten einmal bis Mitternacht bei einer gesperrten Lernregel einlösen |
| Wie viel Zeit gibt es? | Die eingestellte Bonuszeit | Das volle Minutenlimit der Regel. Bei Sofortsperren gilt die eingestellte Bonuszeit. |

Aktiviere **Zeit durch Lernen verdienen** und wähle die Lern-Apps. Die Vorlage „Lernpause“ gibt nach 10 Minuten Lernen 15 Minuten frei. Unter **Regeln → Lernbonus** kannst du das Tagesziel ändern oder den Tagesbonus ausschalten. Er gilt für Regeln mit messbarer Bildschirmzeit-Auswahl. Nach Verbrauch startet die normale Lernhürde erneut. Ungenutzter Tagesbonus verfällt um Mitternacht.

**Verlauf** zeigt sieben Tage mit Lernzeit, erreichten Limits, Verlängerungen und geschafften Lernhürden. Die Lernzeit wird bis 15 Minuten in Einerschritten, bis 120 Minuten in Fünferschritten und bis 360 Minuten in Viertelstunden erfasst. Ein Strich steht für fehlende Daten. Die letzten 20 Ereignisse von heute lassen sich aufklappen. Für frühere Tage bleiben nur Summen erhalten.

## Eine Regel schützen

Prüfe zuerst, ob die gespeicherte Regel eingeschaltet ist. Tippe auf ihrer Karte unter **Regeln** auf **Schützen**. Wähle 12 Stunden, 1, 3 oder 7 Tage oder **Unbefristet**.

- Du kannst die geschützte Regel weder ändern noch abschalten oder löschen. Auch ihr Ort, die Teilnahme am Tagesbudget sowie verwendete QR-Codes und NFC-Tags bleiben fest. Später hinzugefügte Tags gelten erst nach Ende des Schutzes.
- Du kannst andere Regeln und Kopien weiter bearbeiten. Die gemeinsamen Einstellungen für Tagesbudget und Lernbonus bleiben separat einstellbar. Normale Freischaltungen bleiben möglich.
- Über **Mit Notfallcode entsperren** hebst du nur den gewählten Schutz auf. Dafür musst du standardmäßig 55 Zeichen abtippen. Das Schloss oben steuert die **Komplettsperre**. Sie hat Vorrang. Beim Aufheben bleiben einzelne Regelsperren bestehen.

## Auf dem iPhone prüfen

Die folgenden Abläufe brauchen noch einen Praxistest. Verwende dafür eine ungeschützte Testregel.

- [ ] Zwei Apps teilen sich ein Limit. Beim Wechsel sinkt die Live-Anzeige entsprechend der gemeldeten Nutzung. Beide Kurzbefehle funktionieren.
- [ ] Eine Verlängerung endet am Übergang zur strikten Nachtsperre. Am Wochenende gilt das eigene Limit.
- [ ] Nach 15 Minuten Lernen ist genau ein Tagesbonus verfügbar. Nach Verbrauch funktioniert die Lernhürde erneut.
- [ ] Ort, NFC-Tag und QR-Code funktionieren mit den gewählten Freigaben. Der Einzel- und der Gesamtschutz lassen sich unabhängig aufheben.

## Bauen und installieren

Das Projekt unterstützt iOS ab 18. Öffne `Nudge.xcodeproj` in Xcode. Das lokale Paket `Packages/NudgeCore` enthält die geteilte Logik. Neben der App gibt es vier Erweiterungen für Bildschirmzeit, Sperranzeige, Sperraktionen und Live-Anzeige. Änderungen an der Projektstruktur gehören in `project.yml`. Mit `xcodegen generate` erzeugst du das Xcode-Projekt neu.

Für einen reinen Build ohne Gerätestart oder Installation genügt auf dem Mac mit Xcode dieser Befehl.

```sh
xcodebuild -project Nudge.xcodeproj -scheme Nudge -destination 'generic/platform=iOS' -jobs 2 CODE_SIGNING_ALLOWED=NO build
```

Für die Installation müssen das Apple-Entwicklerkonto, die Signierung und die Berechtigungen für Bildschirmzeit, App-Gruppe und NFC eingerichtet sein. Wähle in Xcode das gekoppelte iPhone aus. Ersetze vorher `org.example` projektweit durch deinen eigenen Namensraum. Registriere eine eigene App-Gruppe für die App und ihre Bildschirmzeit-Erweiterungen und passe sie auch in `NudgeConstants.swift` an. Das optionale Skript `script/install_iphone.sh` erfordert XcodeGen und den Namen oder die Kennung des Zielgeräts in `NUDGE_DEVICE`.

Regeln und Tagesdaten liegen in der gemeinsamen lokalen App-Gruppe. Persönliche Xcode-Einstellungen, Gerätekennungen und Signierungsdateien gehören nicht ins Repository.

## Mitarbeit und Lizenz

Fehlerberichte und kleine Änderungen sind willkommen. Bitte beschreibe den Ablauf, die erwartete Wirkung und die verwendete Systemversion. Nutze erfundene Beispiele und entferne persönliche Daten aus Protokollen und Bildern.

Der Quellcode steht unter der [MIT-Lizenz](LICENSE). Abhängigkeiten behalten ihre jeweiligen Lizenzen. Diese öffentliche Fassung enthält die bereinigte Entwicklungsgeschichte von Nudge. Private Konfigurationen und interne Unterlagen wurden entfernt. Frühere Aufgaben- und PR-Nummern beziehen sich auf das ursprüngliche Projekt.
