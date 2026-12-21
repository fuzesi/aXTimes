# Technischer Bestand und nächste Schritte

Stand nach Build 176. Grundlage sind der aktuelle App-Quellcode und die bisherigen Simulator- und TestFlight-Prüfungen. Diese Liste ist eine Arbeitsgrundlage, keine vollständige Sicherheitsprüfung.

## Direkt eingebundener Code

- **JTCalendar**: Aus dem App-Build entfernt und durch eigene UIKit-Kalenderansichten ersetzt. Auswahl, Monats- und Wochenwechsel, Tagesfarben und Projektpunkte sind automatisiert geprüft. Eine isolierte Prüfung mit einer Backup-Kopie deckte 30 Tage mit Projektpunkten, 100 Stichproben zu Tagesmarkierungen und 336 Projektfarben ab; sie ist keine vollständige Prüfung aller Datenkombinationen. Die früheren Quellen sind im Git-Stand von Build 176 verfügbar.
- **DDCalendar und OBDragDrop** wurden nach Build 167 zusammen mit dem ungenutzten Zeitleisten-Controller und seiner Ereigniszelle entfernt. Die Detailansicht zeigt die Tagesliste im Wochen- und Monatsmodus. Die alte Zeitleiste hatte keinen erreichbaren Einstieg und speicherte das Verschieben von Einträgen nicht. Die Liste bleibt beim Wechsel von Datum und Modus eingebunden.
- **RESideMenu**: Durch einen eigenen UIKit-Menücontainer ersetzt und aus dem App-Build entfernt. Filter, Öffnen und Schließen sowie Randgesten wurden im Simulator geprüft; Filter und Bearbeitungsabläufe wurden mit TestFlight-Build 163 auf dem iPhone bestätigt. Eine vollständige Prüfung aller möglichen Daten- und Navigationszustände steht noch aus.
- **SKSTableView**: Projektfilter, Projektauswahl und alle vier Reportansichten verwenden UIKit-Tabellen. Die nicht mehr verwendete Tabellenklasse, ihre einfache Tabellenzelle und ihre Indexklasse wurden aus Projekt und App-Build entfernt. Die verbleibenden Projekt- und Berichtszellen verwenden ein eigenes, auf tatsächlich genutzte Funktionen verkleinertes Protokoll und eine eigene Aufklappmarkierung; ungenutzte Schnittstellen wurden entfernt. Isolierte Tests prüfen Hierarchien, Auswahl und Berichtswerte; die drei Zeiträume und die Navigation wurden mit Testdaten im Simulator geprüft.
- **UAAppReviewManager**: Aus dem App-Build entfernt. In den Einstellungen bleiben der vorhandene Support-Link und ein direkter App-Store-Bewertungslink verfügbar. Es wird keine automatische Bewertungsaufforderung ausgelöst; der Bewertungslink öffnet den App Store auf Wunsch der Nutzerin oder des Nutzers.
- **In-App-Käufe** verwenden StoreKit 2. Die bestehende Freischaltung bleibt unter `com.aximilate.axtimespro.projects` gespeichert. Der App-Start prüft aktuelle Berechtigungen ohne Anmeldedialog. Nur „Wiederherstellen“ fordert über `AppStore.sync()` einen Abgleich mit Apple an. Die alte Schnittstelle dient im Simulator als Testquelle für Bestandskäufe.

Die historischen Quelltextkopien haben keine im Projekt zuverlässig ausgewiesene Paketversion. Es darf daher nicht angenommen werden, dass sie dem aktuellen Stand ihres jeweiligen Ursprungsprojekts entsprechen.

## Erscheinungsbild

Die App verwendet vorerst auch bei aktiviertem iOS-Dunkelmodus das helle Erscheinungsbild, da viele vorhandene Ansichten feste helle Hintergründe verwenden. Ein vollständig abgestimmter Dunkelmodus mit geeigneten Farben und Kontrasten bleibt eine eigene Modernisierungsaufgabe.

## Swift-6-Prüfung

Ab Build 164 verwendet das iOS-App-Target in Debug, Release und AdHoc den Swift-6-Sprachmodus. Seit Build 176 verwendet auch das Target `Unit Tests` Swift 6. Die folgenden Messungen dokumentieren die Vorbereitung im Swift-5-Modus. Ein isolierter Debug-Simulator-Build mit Xcode 27.2, Swift-Compiler 6.4.2 und `SWIFT_STRICT_CONCURRENCY=complete` im bestehenden Sprachmodus war erfolgreich. Er erzeugte 237 unterschiedliche nebenläufigkeitsbezogene Diagnosezeilen an 18 Swift-Dateien. Die Zahl ist eine Momentaufnahme und kein Maß für die Anzahl tatsächlicher Fehler.

Am 18. Dezember wurden das Zellprotokoll sowie die Protokolle für Zeiteinheit und Rundung als UI-Schnittstellen für den Hauptthread gekennzeichnet. Die zugehörigen Tabellen-Auswahlaktionen laufen auf dem Hauptthread. Im erneuten Vergleich mit vollständiger Nebenläufigkeitsprüfung verschwanden fünf dieser Diagnosen; die Zahl unterschiedlicher passender Warnungszeilen ging in diesem Build von 235 auf 230 zurück. Alle 41 Modernisierungstests bestanden. Bei drei Berichtszellen wird die synchrone Einrichtung beim Laden aus dem Nib jetzt ausdrücklich auf dem Hauptthread ausgeführt und zur Laufzeit geprüft. Im sauberen Vergleich sank die Zahl unterschiedlicher passender Warnungszeilen von 230 auf 144. Die 41 Modernisierungstests sowie die Simulatorprüfung von Wochen-, Monats- und Jahresberichten bestanden. Weitere sieben Tabellenzellen für Zeiteinträge, Projekte, Einstellungen und Käufe prüfen ihre synchrone Nib-Einrichtung ebenfalls auf dem Hauptthread. Die Zahl der unterschiedlichen passenden Warnungszeilen sank bei einem sauberen Build von 144 auf 59. 41 Modernisierungstests sowie ein Simulator-Oberflächentest des Projektfilters bestanden; nicht jede geänderte Zelle wurde dabei einzeln visuell geprüft. Tagesart-Auswahl, Einstempel-Projektauswahl sowie die Dialogsteuerung für Sicherung und Wiederherstellung sind als UI-Arbeit auf dem Hauptthread gekennzeichnet; die Nib-Einrichtung einer weiteren Farbzelle prüft dies zur Laufzeit. Im sauberen Prüfbuild blieben acht unterschiedliche passende Warnungszeilen (In-App-Käufe und Watch-Kommunikation), zuvor waren es 59. Die 41 Modernisierungstests bestanden, darunter Tests für Projektauswahl, Tagesarten und Sicherungsdaten. Ein vollständiger Wiederherstellungsvorgang mit echten Daten wurde dabei nicht durchgeführt. Der Sprachmodus war zu diesem Zeitpunkt Swift 5.

Nach der Umstellung der Kaufverwaltung auf den MainActor und der Synchronisierung der Watch-Delegates zeigte der App-Build mit vollständiger Nebenläufigkeitsprüfung keine der acht verbleibenden Diagnosen mehr. Auf dem isolierten Simulator bestanden 42 Funktionstests und drei lokale StoreKit-Tests. Der Testcode enthält weiterhin Nebenläufigkeitswarnungen. Eine gekoppelte Watch und echte Käufe waren nicht Bestandteil dieser Prüfung.

Betroffen sind unter anderem UI-Isolation, gemeinsam genutzte Zustände in Datenweitergabe, In-App-Käufen und Watch-Anbindung sowie Objective-C/Swift-Protokolle. Diagnose für Diagnose prüfen, das korrekte Threading herstellen und jeweils Tests ausführen. Nicht allein durch Unterdrücken der Warnungen oder pauschales Wechseln des Sprachmodus als abgeschlossen betrachten.

## Erste Swift-Migration nach Build 167

Die Countdown-Anzeige, die Ausgabe von Dezimalstunden als Stunden und Minuten und die Zusammenfassung der vorgefilterten Buchungen liegen in Swift 6. Die bisherigen Objective-C-Selektoren bleiben erreichbar. Die Sollzeit bezieht sich auf den gesamten Zeitraum, Überstunden und Durchschnitt auf die bis zum Stichtag berücksichtigten Arbeitstage. Bei leeren Listen bleiben die Summen ungesetzt.

Ein temporärer Vergleich im Simulator ergab für 8.008 Countdown-Werte, 6.001 Dezimalstundenwerte und 75 Berichtskombinationen keine Abweichungen. Die dauerhaften Tests prüfen unter anderem Stundenwechsel, negative Werte, Teilzeittage und fehlende Sollstunden. Die bisherige Rundung kann bei 1,999 Stunden weiterhin „1h 60m“ anzeigen.

## Arbeitstage und Sollzeit in Swift 6

AXCalculation berechnet Arbeitswochen und Monatswerte in Swift. Tagesmarkierungen haben Vorrang. Frühere Wochenpläne gelten einschließlich des hinterlegten Enddatums. Das Soll umfasst den gesamten Zeitraum. Für Überstunden zählt der heutige Tag erst bei einem Check-out am heutigen lokalen Datum. Im Jahresbericht zählen dafür nur Monate mit Einträgen.

Im Simulator stimmten 1.673 Vergleiche mit der bisherigen Berechnung überein. Darunter waren 36 Wochen-, Monats- und Jahresfälle mit je sieben Ergebnisfeldern und zwei Berichtswerten, 18 Prüfungen zur Check-out-Zeitzone sowie 1.331 Vergleiche der Gleitkommaergebnisse. Die dauerhaften Tests verwenden eine temporäre Datenbank.

## Datums- und Kalenderfunktionen in Swift 6

Die bisherigen Kategorien für NSDate und NSCalendar sind durch Swift-Erweiterungen mit denselben Objective-C-Selektoren ersetzt. Die Kalenderwoche beginnt am Montag und die erste Woche enthält mindestens vier Tage des neuen Jahres. Der Vergleich für den Jahresexport berücksichtigt weiterhin nur den Monat. Datumsvergleiche mit zwei Zeitzonen verwenden pro Zeitstempel die jeweilige lokale Kalenderzeit. Für unbekannte Zeitzonen verwendet die App den lokalen Kalender.

Die Abstände zwischen Tagesanfängen und zwischen lokalen Mittagszeiten sind getrennte Funktionen. Der direkte Vergleich mit dem ursprünglichen Objective-C-Code prüfte jeweils 13.009 Ergebnisse mit Berlin und New York als Standardzeitzone. Zusätzliche Tests decken unter anderem 23- und 25-Stunden-Tage, Schaltjahre, Monatsenden und ISO-Wochenjahre ab.

## Core Data in Build 167

Die iPhone-App öffnet weiterhin `Documents/aXTimes.sqlite` mit dem bestehenden Modell `DataModel_2.0.0`. Der `NSPersistentContainer` lädt synchron vor dem Aufbau der Oberfläche. Die bisherigen Optionen für automatische leichte Migration bleiben aktiv. Eine fehlende SQLite-Datei bei bekannter Installation, verwaiste Journaldateien oder ein fehlgeschlagener Start führen zur Fehleransicht. Die App legt in diesen Fällen keine Ersatzdatenbank an.

Der Export liest alle sieben Datengruppen mit Fehlerweitergabe. Die Wiederherstellung prüft die Anzahl der Datensätze und das Basisprojekt. Vorhandene ungespeicherte Änderungen blockieren das Ersetzen. Wenn die letzte Speicherung scheitert, verwirft die App die vorgemerkte Wiederherstellung und übernimmt keine Einstellungen aus dem Backup.

Zeitbuchungen, Kunden, Projekte und Teilprojekte verwenden eigene Bearbeitungskontexte auf der Hauptwarteschlange. Bei einem Validierungsfehler bleibt der Entwurf offen. Scheitert erst das Speichern im Hauptkontext, bleiben die Änderungen bis zum erneuten Versuch im Speicher. Ein Neustart kann sie verwerfen. Die App meldet auch Lesefehler bei Listenabfragen.

Die Tests verwenden getrennte temporäre Datenbanken mit synthetischen Daten. Vor einer Freigabe bleibt ein Vergleich mit einer Kopie der tatsächlich verwendeten Datenbank erforderlich.

## Daten und Freigabe

Die Bestandsaufnahme und die technische Umstellung können unabhängig vom laufenden iPhone-Backup erfolgen. Bevor die bestehende Installation ersetzt oder eine Version ausgeliefert wird, sind der konkrete Update-Pfad von aXTimes Pro 1.0.6 Build 135, seine Daten und die App-Identität separat zu prüfen. Siehe [README.md](README.md).

## StoreKit-Teststand

Das separate Schema `aXTimes-StoreKit-Tests` verwendet ein fiktives Produkt. Die Tests rufen dieselbe Kaufverwaltung auf wie die App. Für den Nachweis der Übernahme eines echten App-Store-Kaufs ist ein separater Test im Originalprodukt erforderlich. Die Test-App hat eine eigene App-Identität. Siehe [StoreKitTests/README.md](../StoreKitTests/README.md).

## Zahlenformatierung und Dezimaladdition in Swift 6

Die Swift-Erweiterungen von NSNumber und NumberFormatter behalten die bisherigen Objective-C-Selektoren bei. Die Anzeige verwendet zwei Nachkommastellen und kaufmännische Rundung. Summen werden weiterhin mit NSDecimalNumber ohne vorherige Anzeigerundung gebildet.

Der direkte Vergleich im Simulator ergab bei 5.005 Formatierungen (Systemformat und vier Regionsformate) und 5.005 Additionen keine Abweichungen. Der dauerhafte Test prüft unter anderem die getrennten Formatter-Instanzen, negative Rundungsgrenzen und die Dezimaladdition.

## Berichtszusammenfassungen und Anzeige in Swift 6

AXSummaryCalculationResult summiert die Werte der Teilprojekte einschließlich ihrer Tagesdurchschnitte. Fehlende Werte bleiben von Nullwerten unterscheidbar. Die Überstunden ergeben sich einmal je Gruppe aus der gesamten Nettozeit und den bis dahin zählenden Solltagen. AXSummaryDisplayInformation formatiert Zeiten, Tageszahlen, Einnahmen und Restbudgets und setzt die bisherigen Überstundenfarben.

Im Simulator stimmten 9.000 Vergleiche mit den bisherigen Objective-C-Klassen überein. Für 240 Einzelberichte und 120 Zusammenfassungen wurden jeweils neun Zahlenfelder und 16 Anzeigeeigenschaften geprüft. Die Fälle umfassten beide Zeitformate und 0, 7,5 sowie 8 Stunden pro Arbeitstag.

## Datumsformatierung, Texte und Farben in Swift 6

Die sieben Datumsformate behalten ihre bisherigen Muster und unterstützen gemeinsame oder unabhängige Instanzen. Der vollständige Zeitstempel verwendet wie bisher hh. Die Textfunktionen zählen CR und LF getrennt. Für Projekt- und Kundenfarben gelten RGB-Kurzform, RGB und RGBA mit Alpha am Ende. Fehlende Farben und Werte ohne lesbare Hexziffern ergeben Schwarz. Die separate Farbinterpretation von String.color bleibt unverändert.

Der Simulatorvergleich mit den bisherigen Objective-C-Kategorien ergab 672 identische Datumsanzeigen in vier Regionen und drei Zeitzonen, 300 identische Textergebnisse sowie 12.288 identische Farbwerte. Die dauerhaften Tests prüfen unter anderem Zeilenumbrüche, Transparenz und die Unabhängigkeit der Datumsformatierer.

## AXUtility und AXDayTypesCalculationResult in Swift 6

Die Swift-Klassen behalten die Objective-C-Selektoren und die bisherige Schreibweise pulicHolidaysDays für KVC bei. Tagesausnahmen berücksichtigen den historischen Wochenplan. Ein fehlgeschlagener Lesezugriff bricht die Änderung ab. Kommentaränderungen prüfen beide Zähler vor der ersten Änderung. Bei ausstehenden Schreibvorgängen bleibt der zentrale Wiederholungsdialog zuständig.

Der direkte Vergleich im Simulator umfasste 101 Ergebniszustände mit je sieben Zahlenfeldern und Beschreibung, zehn Spracheinstellungen, 56 Tageszustände, acht Kommentaränderungen, Warntexte und die Bestätigung eines gültigen Entwurfs. Die dauerhaften Tests prüfen zusätzlich das Entfernen von Tagesausnahmen und unveränderte Zähler bei reinen Leerzeichenänderungen.

## Auswahl von Zeiteinheit, Rundung und Dezimaltrennzeichen

Die drei Auswahllisten verwenden eine gemeinsame gruppierte UIKit-Tabelle in Swift 6. Die bisherigen Objective-C-Namen, Delegate-Protokolle und Rundungswerte bleiben für die Projektbearbeitung erhalten. Die aktuelle Auswahl bleibt auch nach dem Neuladen der Zellen sichtbar.

Im Simulator waren die gerenderten Tabellen vor und nach der Umstellung bei 390 × 380 Punkten bytegleich. Der Test prüft die lokalisierten Titel, elf Optionen, Häkchen, Delegate-Aufrufe und die gespeicherte Auswahl des Dezimaltrennzeichens.

## Standardkommentar, Arbeitswoche und Stundensatz

Die drei Editoren verwenden UIKit in Swift 6. Der Kommentar wird beim Löschen und beim Verlassen unverändert übergeben. Die Arbeitswoche beginnt mit Montag. Änderungen bleiben bis zur Übergabe an den bisherigen Bestätigungsdialog lokal. Beim Stundensatz bleibt die vorhandene Eingabezelle mit Tastaturleiste erhalten. Die Eingabe aktualisiert den Tageseintrag mit der bisherigen lokalisierten Rundung auf zwei Nachkommastellen.

Die im Simulator bei 390 × 550 Punkten gerenderten Inhalte aller drei Ansichten waren vor und nach der Umstellung bytegleich. Der Vergleich umfasst die Inhalte ohne Navigationsleiste und Bildschirmtastatur. Tests prüfen unter anderem mehrzeilige Kommentare, alle sieben Häkchen sowie leere und ungültige Betragseingaben.

## Einstellungsübersicht und Export

Die Übersicht und die Exportoptionen verwenden Swift 6 und UIKit. Die fünf Gruppen, der einmalige Willkommensdialog, die Support-, Teilen- und Bewertungsaktionen sowie der Versionshinweis bleiben erhalten. Die Exportansicht verwendet die bisherigen Eingabe- und Schalterzellen. Beim Wiederverwenden einer Zelle wird der Schalter ausschließlich mit der aktuellen Option verbunden.

Die gerenderten Tabelleninhalte bei 390 × 844 Punkten waren vor und nach der Migration im Simulator bytegleich. Die Tests prüfen die sieben Navigationsziele, E-Mail-Eingabe und Löschung, Sprache, Dezimaltrennzeichen sowie die getrennten Einstellungen für Stundensatz und Zeitzone. Externe Links und Teilen werden dabei nicht ausgelöst.

## Allgemeine Einstellungen und Standardpausen

Die allgemeinen Einstellungen, die Standardpause und ihre Wochentagsausnahmen verwenden Swift 6. Die bisherigen Eingabezellen und die statische Tabelle aus dem Storyboard bleiben erhalten. Die Arbeitswoche bietet weiterhin die Wahl zwischen einer Änderung ab heute und einer Änderung für den gesamten Kalender. Ein neuer Stundensatz wird nur nach Bestätigung auf einen laufenden Eintrag übertragen.

Der Pauseneditor verwendet dieselben Zeitfelder für die globale Vorgabe und die sieben Wochentage. Die Auswahl begrenzt den Abstand zwischen Beginn und Ende auf mindestens fünf Minuten. Wie bisher löscht „Zurücksetzen“ auch im Editor eines einzelnen Wochentags alle Pausenausnahmen. Nur das Zurücksetzen der globalen Vorgabe deaktiviert zusätzlich die Standardpause und setzt sie auf 12 bis 13 Uhr.

Die drei Tabelleninhalte wurden im Simulator bei 390 × 1100 Punkten mit der Objective-C-Version verglichen. Die Tests prüfen unter anderem Navigation, Zahlenformat, Schalter und Zeitgrenzen. Anlegen, Speichern, erneutes Laden, Deaktivieren und Zurücksetzen der Wochentagsausnahmen laufen in einer separaten In-Memory-Datenbank.

## Kundenübersicht und Kundenauswahl

Beide Tabellen verwenden Swift 6 und dieselbe bestehende Core-Data-Abfrage für aktive Kunden in alphabetischer Reihenfolge. Die Übersicht zeigt weiterhin die Farbmarkierungen und öffnet die Kundendetails. Die Projektauswahl verwendet den Bearbeitungskontext des Projekts und bietet „Kein Kunde“ in einem eigenen Abschnitt an. Beim Speichern neuer Kunden im übergeordneten Kontext wird die Auswahl aktualisiert.

Die gerenderten Tabelleninhalte im Simulator bei 390 × 550 Punkten waren für die Übersicht und die Auswahl mit und ohne Kundenzuordnung bytegleich mit Build 170. Die automatisierten Tests verwenden separate Datenbanken im Arbeitsspeicher.

## Kundenbearbeitung

Der Swift-6-Editor verwendet weiterhin die bestehenden UIKit-Zellen, den Farbwähler, das Beschreibungsfeld und die Projektliste. Name, Code, E-Mail und Telefon werden beim Bearbeiten an den Rändern getrimmt. Der Name bleibt ein Pflichtfeld. Notizen behalten Zeilenumbrüche und Leerzeichen. Die bisherige Adressinformation bleibt beim Bearbeiten erhalten.

Speichern und Löschen verwenden getrennte Bearbeitungskontexte. Die Farbfolge wird erst nach erfolgreichem Speichern weitergeschaltet. Die Tests verwenden temporäre SQLite-Datenbanken und prüfen auch Abbrechen, einen fehlgeschlagenen Speicherversuch mit Wiederholung sowie das Löschen eines Kunden unter Erhalt seines Projekts.

Im Simulator waren die gerenderten Tabellen für einen neuen und einen bestehenden Kunden bei 390 × 844 Punkten bytegleich mit den bisherigen Objective-C-Ansichten.

## Projektübersicht und Teilprojektanzeige

Die Projektübersicht in Swift 6 gruppiert die alphabetisch sortierten Hauptprojekte nach dem bisherigen Status „isRunning“. Sie verwendet dieselbe Gruppierung für Darstellung und Navigation. Das Basisprojekt bleibt ausgeblendet und zählt weiterhin bei der Prüfung der kostenlosen Projektgrenze mit. Teilprojekte zählen dabei nicht mit.

Die Teilprojektanzeige zeigt Name, Code und Beschreibung sowie bei aktivierter Budgetierung im Hauptprojekt das Budget und das Restbudget in Tagen. Die bisherigen Formatierungs- und Berechnungsfunktionen bleiben erhalten.

Die gerenderten Tabelleninhalte im Simulator bei 390 × 760 Punkten waren in vier Zuständen bytegleich mit den Objective-C-Ansichten. Verglichen wurden die leere und die gefüllte Übersicht sowie die Teilprojektanzeige mit und ohne Budget. Die Tests verwenden eine temporäre SQLite-Datenbank.

## Teilprojektbearbeitung

Der Swift-6-Editor verwendet weiterhin die bestehenden Eingabezellen und den Beschreibungseditor. Der Stundensatz kommt vom Hauptprojekt. Das Budget in Tagen ist nach dem ersten Speichern bei aktivierter Teilprojektbudgetierung bearbeitbar. Beim ersten Teilprojekt werden die vorhandenen Buchungen im Entwurf neu zugeordnet. Der bisherige Stundensatz der einzelnen Buchung bleibt erhalten.

Die Löschzeile öffnet jetzt auch bei ausgeblendeter Budgetzeile den Bestätigungsdialog. Bei vorhandenen Buchungen bleibt das Löschen gesperrt. Vor dem Löschen prüft der Editor die Zuordnung in einem separaten Kontext erneut.

Die Tabellenbilder für Neuanlage und Bearbeitung mit und ohne Budget waren bei 390 × 640 Punkten im Simulator bytegleich mit den bisherigen Objective-C-Ansichten. Die Speichertests verwenden temporäre SQLite-Datenbanken.

## Hauptprojektbearbeitung

Der Swift-6-Editor bearbeitet das Projekt und die Kundenzuordnung im selben Entwurf. Beim Wechsel zur Summe der Teilprojektbudgets bleibt das manuell eingegebene Budget erhalten. Der Editor übernimmt die Vorgaben des Basisprojekts bei der Neuanlage und ändert die Einstellungen für das Standardprojekt erst nach erfolgreichem Speichern.

Der Datumswähler setzt beim Wechsel zwischen Start und Ende beide Grenzen neu. Bei gesetztem Ende liegt der späteste wählbare Start einen Kalendertag davor. Ein offenes Ende bleibt zulässig. Das Öffnen des Editors verändert keine gespeicherten Datumswerte. Vor dem Löschen prüft ein separater Kontext die Buchungen des Projekts und seiner Teilprojekte erneut.

Die gerenderten Tabellen im Simulator bei 390 × 1300 Punkten waren für Neuanlage, eigenes Budget mit Enddatum und Teilprojektbudget ohne Enddatum bytegleich mit den Objective-C-Ansichten. Die Speichertests verwenden temporäre SQLite-Datenbanken.

## Notizen und Pausen

Die beiden Controller laufen in Swift 6. Die Notizansicht verwendet weiterhin das Storyboard und das vorhandene Delegate-Protokoll für die Objective-C-Aufrufer. Sie lädt häufige und alle Kommentare getrennt in Gruppen von 30 und übergibt den getrimmten Text beim Verlassen.

Eine neue Pause wird erst beim Bestätigen in den Kontext des Zeiteintrags eingefügt. Abbrechen oder Wegwischen hinterlässt damit keinen neuen Datensatz. Bestehende Pausen werden im Entwurf des Eintrags geändert oder gelöscht. Die Zeitgrenzen richten sich nach den benachbarten Pausen und dem Zeiteintrag. Das Öffnen eines vorhandenen Zeitwerts lässt dessen Zeitzone unverändert.

Die drei Notizansichten sowie neue und bestehende Pausen bei geschlossenem Zeitwähler wurden im Simulator bei 390 × 640 Punkten gerendert. Alle fünf Aufnahmen waren bytegleich mit den Objective-C-Ansichten. Temporäre SQLite-Datenbanken decken unter anderem das Nachladen, Abbrechen, laufende Pausen und das erneute Laden nach dem Löschen ab.

## Zeiteintragsbearbeitung

Der Swift-6-Editor verwendet weiterhin die gruppierte Tabelle, die bestehenden Zellen und die Zeitwahl mit Rollen. Projektauswahl, Notizen, Stundensatz und Pausen arbeiten mit dem Entwurf des Eintrags. Speichern übernimmt den Entwurf über den bisherigen Core-Data-Speicherablauf. Löschen verwendet einen separaten Kontext.

Die Zeitgrenzen berücksichtigen angrenzende Einträge sowie die erste und letzte Pause. Laufende Pausen sperren Check-out und weitere Pausen. Nur beim jüngsten Eintrag lässt sich der Check-out entfernen. Für die Suche nach Nachbareinträgen bleibt die ursprüngliche Startzeit einschließlich Sekunden verfügbar. Unveränderte Zeiten behalten ihre Zeitzone. Beim Neuanlegen ist der exakte Check-out des vorigen Eintrags als neuer Start zulässig.

Bei 390 × 900 Punkten waren die vier Simulatorbilder mit geschlossenem Zeitwähler bytegleich mit den Objective-C-Ansichten. Verglichen wurden Neuanlage, abgeschlossener Eintrag und offener Eintrag mit abgeschlossener oder laufender Pause. Die Tests verwenden temporäre SQLite-Datenbanken.

## Tagesliste und Zeiteintragsdetails

Beide Ansichten laufen in Swift 6. Die Tagesliste nutzt die vorhandenen Zellen für Tagesart, Projektfarbe, Zeitspanne, Kommentar und Nettozeit. Der Kalender liefert weiterhin die Einträge des gewählten Tages. Die Wischaktion prüft vor dem Löschen die Identität des Eintrags und verwendet den Speicherablauf für Bearbeitungskontexte. Vollständiges Durchwischen löst keine Löschung aus.

Die Detailansicht behält die bisherigen Zeit- und Einkommensberechnungen, die gefilterte Navigation und den Kopierdialog. Die laufende Anzeige wird für den jüngsten offenen Eintrag sekündlich aktualisiert. Beim Wechsel und beim Verlassen der Ansicht wird die Aktualisierung beendet. Die sichtbare Ansicht reagiert auch nach Änderungen im Bearbeitungsdialog auf das Speichern des Hauptkontexts.

Die gerenderten Simulatorbilder der leeren Tagesliste, der Liste mit abgeschlossenem und offenem Eintrag und der Details eines abgeschlossenen Eintrags waren bei 390 × 760 Punkten bytegleich mit den Objective-C-Ansichten.

## Kopieren und Projektauswahl beim Check-in

Die beiden Controller laufen in Swift 6. Für die Projektauswahl bleiben die Objective-C-Protokolle der aufrufenden Ansichten erhalten. Die Auswahl unterscheidet zwischen Standardprojekt, direktem Check-in, Zeiteintragsbearbeitung und Altdatenimport. Die Liste verwendet die vorhandenen Projektfarben, Aufklappschaltflächen und Auswahlhaken. Der direkte Check-in wird erst beim Bestätigen ausgelöst.

Der Kopierdialog schlägt wie bisher beim Aufruf aus den Details den Folgetag vor. Die Prüfung umfasst auch durch Filter ausgeblendete und laufende Einträge. Unvollständige Pausen werden beim Kopieren nicht stillschweigend weggelassen. Die Kopie entsteht im Bearbeitungskontext. Nach erfolgreichem Speichern und Schließen des Dialogs springt der Kalender zum kopierten Eintrag.

Im Simulator waren die Bilder der geöffneten und geschlossenen Projekthierarchie und des Kopierdialogs bei 390 × 760 Punkten bytegleich mit den bisherigen Ansichten. Die Speichertests prüfen unter anderem Dauer, Pausenabstände, Zeitzonen, Stundensatz, Kommentar und Projektzuordnung der Kopie in einer temporären SQLite-Datenbank.

## Letzte sieben iOS-Controller in Swift 6

Die Tab-Navigation, der Projektfilter, die Projektübersicht im Bericht, der Detailkalender, die gemeinsame Wischsteuerung, der Zeitraumbericht und die Live-Ansicht sind auf Swift 6 umgestellt. Das iOS-Target kompiliert damit keine Objective-C-ViewController mehr. Unter anderem die Datenbankzugriffe, die Anwesenheitserfassung und einzelne Tabellenzellen verwenden weiterhin Objective-C.

Der Detailkalender verwendet dieselbe Tagesliste beim Wechsel zwischen Woche und Monat. Die Berichte verwenden die bisherigen Berechnungs- und Exportklassen. Die Live-Ansicht nutzt weiterhin AXAttendanceRecorder für Check-in, Check-out und das Beenden von Pausen. Das Datenmodell bleibt unverändert.

Die Simulatorbilder von Zeitraumbericht, Projektbericht und Filter waren in den drei geprüften Zuständen bytegleich mit den Objective-C-Referenzen. Zusätzliche Tests prüfen die vier Seiten der Live-Ansicht sowie die Berichtsnavigation über den Jahreswechsel und den Wechsel in die Projektansicht und zurück.

## Tabellenzellen und Bedienelemente in Swift 6

Alle elf noch in Objective-C eingebundenen Tabellenzellen der iPhone-App sowie AXRoundButton, AXExpansionIndicatorView und das Protokoll AXExpandableCell sind in Swift umgesetzt. Die bisherigen XIB-Dateien und Bildressourcen bleiben erhalten. Die Zellen verwenden weiterhin die bevorzugten Schriftgrößen von UIKit. Die Zahlenfelder leiten die Fertig-Taste der Tastatur an die jeweilige Bearbeitungsansicht weiter.

Für den Vergleich mit dem vorherigen Stand wurden sieben Ansichten im Simulator gerendert. Die Bilder für den eingeklappten und aufgeklappten Zeitraumbericht, den Projektbericht, den Filter, den Stundensatz, die Exporteinstellungen und die Live-Ansicht waren jeweils bytegleich. Die Prüfung umfasst diese Zustände und keine vollständige Abnahme auf einem Gerät.

## Erweiterungen für Zahlen, Bilder und UIKit

Die Dezimalanzeige verwendet die bestehende Swift-Formatierung von NSNumber. Die bisherige, gleichnamige Objective-C-Methode für NSDecimalNumber wurde entfernt. Die sieben Vergleichswerte einschließlich positiver und negativer Rundungsgrenzen ergaben dieselben Zeichenketten.

Die Bildfunktionen verwenden UIGraphicsImageRenderer. Die feste Farbfläche für den Nachrichtenversand bleibt 20 × 20 Pixel groß. Skalierung und Einfärbung behalten die bisherigen Auflösungen. Bei neun einzeln geprüften PNGs waren Bilddaten und Abmessungen gleich, lediglich die EXIF-Metadaten wichen ab. Sieben gerenderte Simulatoransichten blieben bytegleich.

Die Auswahlhaken, die Einbettung von Kindansichten und die Aktionen für das Seitenmenü laufen in Swift. Die verwendeten Objective-C-Selektoren bleiben erreichbar. Die vollständig auskommentierten Dateien DayEntry+ObjectiveC wurden entfernt. Das Core-Data-Modell und die gespeicherten Daten bleiben unverändert.

## Berichte als CSV teilen

Die Berichtsauswahl und der CSV-Export verwenden weiterhin EntriesExport, EntriesYearExport und ProjectExport. ReportShare stellt die Datei, die Daten und den UTF-8-Text für das systemweite Teilen bereit. Die bisherigen Objective-C-Aktivitäten und die beiden Hilfsobjekte für Mail und Nachrichten sind durch Swift-Code ersetzt. AXSharing enthielt ausschließlich auskommentierten Code und wurde entfernt. Der JSON-Backup-Ablauf bleibt unverändert.

Jeder Export verwendet einen eigenen temporären Ordner. Der Teilen-Dialog räumt nur seinen eigenen Ordner auf. Die Wochenbezeichnung bleibt im Betreff und in der Ansicht beispielsweise 1/2024. Im Dateinamen steht 1-2024, da der bisherige Schrägstrich beim Schreiben einen Unterordner voraussetzte.

Mail verwendet die Empfängeradresse aus den Einstellungen, Betreff, Signatur und den CSV-Anhang. Nachrichten wird nur bei verfügbarer Text- und Anhangsfunktion angeboten. Die Farbe der Navigationsleiste wird direkt am Nachrichtenfenster gesetzt. Abbruch und Fehler gelten als nicht abgeschlossen, das Speichern eines Mailentwurfs als abgeschlossene Aktion.

Die Vergleichsläufe im Simulator ergaben für Woche, Monat, Jahr und Projekte dieselben CSV-Daten und Betreffzeilen. Beim Wochenbericht wurden die ursprünglichen Bytes vor dem gescheiterten Schreibvorgang verglichen. Die Aktivitätstitel und die beiden PNG-Symbole blieben gleich. Die Systemdialoge und der tatsächliche Versand müssen noch auf einem konfigurierten iPhone geprüft werden.

## Zeiterfassung in Swift 6

AXAttendanceRecorder läuft auf dem MainActor. Die vier Objective-C-Selektoren bleiben für die Watch-Aufrufe im AppDelegate verfügbar. Kurze Einträge werden im zugehörigen Bearbeitungskontext gelöscht. Das Datenmodell bleibt unverändert.

Der Simulatorvergleich mit dem Objective-C-Code aus Build 172 ergab bei 37 Fällen identische Ausgaben. Geprüft wurden Projekt und Kommentar, Minutenwechsel, Pausengrenzen und Überschneidungen sowie Wochentage mit einer Pausenausnahme und beiden Berliner Zeitumstellungstagen. Zwei dauerhafte Tests sichern die Minutengrenze, den geerbten Kommentar und die bisherige Pausenregel ab.

Beginnt eine manuelle Pause vor der Standardpause und endet innerhalb der Standardpause, können beide zählen. Beginnt sie innerhalb der Standardpause oder genau an deren Ende, entfällt die automatische Pause. Eine Änderung dieser Regel würde die berechnete Arbeitszeit verändern und sollte separat entschieden werden.

## App-Start und Watch-Kommunikation in Swift 6

Der Swift-Einstieg über @main ersetzt main.m. AXAppDelegate startet Core Data, Einstellungen, StoreKit und die Watch-Anbindung. AXTimesSceneDelegate öffnet das Hauptfenster oder bei fehlendem Datenzugriff die Fehleransicht. Die Szene übernimmt Dateiaufrufe beim Start und im laufenden Betrieb. Beim Verlassen speichert die App ausstehende Änderungen und beim Aktivieren wiederholt sie fehlgeschlagene Speicherversuche.

Watch-Befehle werden auf dem MainActor verarbeitet. Bei Änderungen stößt die App das Speichern direkt an. Der gemeinsame App-Container und die Watch nutzen dieselben elf Statusfelder. Unbeteiligte Einstellungen werden nicht an die Watch übertragen. Für fünf Beispielzustände stimmten die sortierten Antwortfelder mit der bisherigen Objective-C-Implementierung überein.

Die Simulatorprüfung umfasste Kaltstart, Rückkehr aus den Einstellungen, Neustart, Initialisierung des Basisprojekts, Fehleransicht, Hintergrundanfragen sowie Check-in, Pausen und Check-out mit erneuter Datenbankabfrage. Alle 140 Tests und beide iOS-Release-Builds waren erfolgreich. Die Prüfung mit einer gekoppelten Apple Watch steht aus.

## AXDataStore in Swift 6

AXDataStore verwaltet den Hauptkontext auf dem MainActor. Die App verwendet weiterhin DataModel.momd und Documents/aXTimes.sqlite mit automatischer Core-Data-Migration. Sie prüft beim Öffnen die SQLite-Kennung. Fehlt bei einer bekannten Installation die Datenbank oder liegen verwaiste SQLite-Begleitdateien vor, bricht das Öffnen ab. Die App löscht keine dieser Dateien.

Im Simulator erzeugte der Objective-C-Stand aus Commit 5175b21 zwei isolierte Testdatenbanken. Die Swift-Version öffnete sie mit deaktivierter Neuanlage. Für den größeren Bestand mit 1.000 Zeiteinträgen, 1.000 Pausen und elf Projekten waren der sortierte Backup-Export (1.120.744 Bytes) und alle 1.000 Zeiteintrags-URIs identisch. Der Vergleich verwendete synthetische Daten und prüfte keine produktive iPhone-Datenbank.

143 Tests bestanden einschließlich Wiederherstellung, gescheiterter Speichervorgänge mit erneutem Versuch, abgewiesener Bearbeitungskontexte, importierter Zeitstempel und beschädigter oder fehlender Dateien. Beide iOS-Varianten wurden lokal in der Release-Konfiguration gebaut. Im iPhone-Target verbleiben 15 Objective-C-Implementierungsdateien für die Core-Data-Entitäten.

## Core-Data-Entitäten nach Build 174

Alle acht Entitäten verwendeten bereits Swift-Klassen mit den im Datenmodell hinterlegten Laufzeitnamen. Die letzten 15 Objective-C-Implementierungsdateien und ihre 15 Header enthielten ausschließlich Kommentare. Sie und die zugehörigen Projektverweise wurden entfernt. Beide Release-Builds kompilieren im iPhone-Target keine Objective-C-Implementierungen mehr. Der aktive Bridging-Header bleibt für andere Typen und Protokolle erhalten.

Im Simulator erzeugte der Quellstand von Build 174 eine isolierte SQLite-Datei mit 2.025 synthetischen Objekten aus allen acht Entitäten. Nach der Bereinigung öffnete die App diese Datei mit deaktivierter Neuanlage. Objekt-URIs, Attribute, Beziehungen, Versionshashes und sortierter JSON-Export stimmten überein. Alle kompilierten Modellversionen waren in beiden Varianten bytegleich mit den Modellversionen der Archive von Build 174. Die Versionsinformationen waren inhaltlich identisch.

Zwei zusätzliche Tests prüfen die Zuordnung aller acht Entitäten zu Swift-Klassen und das erneute Laden der Beziehungen zwischen Kunde, Projekt, Zeiteintrag und Pause. Alle 145 Tests bestanden. Die Prüfung verwendete keine produktive iPhone-Datenbank.

## Swift-Deklarationen nach Build 175

Das iPhone-Target verwendet in Debug, Release und AdHoc keinen Objective-C-Bridging-Header mehr. Die sieben UI-Protokolle sind in Swift mit `@MainActor` deklariert. `@objc` erhält die bisherigen Selektoren. UIKit und Core Data werden direkt in den betroffenen Swift-Dateien importiert.

`RoundingBehaviour` und `SummaryUnit` behalten die bisherigen UInt-Werte. Ein zusätzlicher Test prüft deren Zuordnung. Alle 146 Unit- und StoreKit-Tests bestanden im isolierten Simulator. Beide unsignierten Release-Builds waren erfolgreich. Ihre kompilierten Core-Data-Modelle und Versionsinformationen stimmen mit den jeweiligen Archiven von Build 175 überein.

## Nebenläufigkeit und Unit-Tests nach Build 175

Die vier UI-Delegates für NSFetchedResultsController verwenden Main-Actor-isolierte Konformitäten. Die Watch-Antwort wird einmalig unter einer Sperre entnommen und außerhalb der Sperre auf der Hauptwarteschlange aufgerufen. Der von WCSession gelieferte Block ist nicht Sendable. Die Übergabe über OSAllocatedUnfairLock mit uncheckedState bleibt eine manuell abgesicherte Schnittstelle.

Für die synchronen UIKit-Aufrufe bleiben drei Laufzeitprüfungen mit MainActor.assumeIsolated erhalten. Sie betreffen die gemeinsame Initialisierung der Tabellenzellen aus NIBs, die Tab-Einrichtung im Root-Controller und die Präsentation beim Teilen von Berichten.

Das Target Unit Tests verwendet in Debug, Release und AdHoc Swift 6. Im isolierten iOS-Simulator liefen 141 Unit-Tests und sechs StoreKit-Tests erfolgreich. Der zusätzliche Test ruft die optionale WCSessionDelegate-Methode auf. Ein Test mit physischer Watch steht aus. Beide unsignierten Release-Builds gelangen mit unveränderten Datenmodellen gegenüber Build 175.

## Bereinigung nach Build 176

Entfernt wurden die 1.263 versionierten Dateien unter `Pods` einschließlich des alten CocoaPods-Projekts, JTCalendar, UAAppReviewManager und die übrigen ungenutzten Objective-C-Dateien im Ordner `aXTimes`. Außerdem entfielen sechs ungenutzte Swift-Dateien für die frühere Datenverarbeitung und zwei ungenutzte Zell-XIBs. Der [historische Wochenvergleich](README.md#historischer-wochenvergleich) kann die SwiftDate-Quellen aus Commit `cb36a54` beziehen.

Die Build-Phasen aller sechs Targets blieben unverändert. Im Xcode-Projekt entfielen veraltete Dateiverweise, Gruppen und die Prefix-Header-Einstellungen der iPhone-App. Das separate Objective-C-Testtarget `TestsA`, die Watch- und Widget-Quellen sowie alle Datenmodellversionen blieben erhalten.

Beide unsignierten Release-Builds gelangen ohne Pods. Die Swift-Dateilisten und die Dateinamen im App-Paket stimmten je Variante mit dem Archiv von Build 176 überein, abgesehen von Signatur und Provisionierungsprofil. Die kompilierten Datenmodelle waren bytegleich, die Versionsinformationen inhaltlich identisch. Im isolierten iOS-Simulator bestanden alle 147 Unit- und StoreKit-Tests.

## Build 177 · Datenschutz und Wartung

Die iPhone-App enthält in beiden Varianten `PrivacyInfo.xcprivacy`. Das Manifest deklariert lokale Einstellungen (CA92.1), App-Gruppen (1C8F.1) und Dateimetadaten im eigenen Container (C617.1). Für den geprüften App-Code sind kein Tracking und keine vom Entwickler erhobenen Daten angegeben. Vor Änderungen an den Datenflüssen die Angaben anhand der [Apple-Dokumentation](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons) erneut prüfen.

18 manuelle Aufrufe von `UserDefaults.synchronize()` entfielen. Der aktive Rundungsfall aus TestsA ist in der Swift-Testsuite enthalten. Das Objective-C-Testtarget und seine Schemaeinträge, die veralteten Skriptphasen und der Objective-C-Formatierer wurden entfernt. Die drei synchronen Main-Actor-Prüfungen beim Laden von Zellen, beim Einrichten der Tabs und beim Teilen von Berichten bleiben erhalten.

Die App registriert JSON-Dateien. Die Dateiauswahl unterstützt auch einfachen Text. Nur aXTimes Pro Test akzeptiert zusätzlich zur eigenen Sicherung eine Sicherung mit dem Namen aXTimes Pro und der Originalkennung. Beim Teilen einer lokalen JSON-Datei zwischen den Varianten bleibt die Bestätigung vor dem Wiederherstellen erhalten. Der Import ersetzt Daten in der Ziel-App. Name und Kennung dienen der Kompatibilitätsprüfung und belegen keine Authentizität.

Im isolierten Simulator bestanden 144 Unit-Tests und sechs StoreKit-Tests. Vier Prüfungen liefen zusätzlich unter der Beta-Kennung. Synthetische Dateien ohne Nutzdaten prüften die Erkennung der Quell-App vor der Datenübernahme. Ein vollständiger Wiederherstellungstest mit einem aktuellen Original-Backup auf dem iPhone steht aus. Die signierten Archive enthalten das geprüfte Manifest und gegenüber Build 176 unveränderte Datenmodelle.
