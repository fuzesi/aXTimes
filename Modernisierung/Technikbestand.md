# Technischer Bestand und nächste Schritte

Stand: 16. Dezember 2026. Grundlage sind der aktuelle App-Quellcode und die bisherigen Simulator- und TestFlight-Prüfungen. Diese Liste ist eine Arbeitsgrundlage, keine vollständige Sicherheitsprüfung.

## Direkt eingebundener Code

- **JTCalendar**: Aus dem App-Build entfernt und durch eigene UIKit-Kalenderansichten ersetzt. Auswahl, Monats- und Wochenwechsel, Tagesfarben und Projektpunkte sind automatisiert geprüft. Eine isolierte Prüfung mit einer Backup-Kopie deckte 30 Tage mit Projektpunkten, 100 Stichproben zu Tagesmarkierungen und 336 Projektfarben ab; sie ist keine vollständige Prüfung aller Datenkombinationen. Die ursprünglichen Quelldateien liegen weiterhin im Repository.
- **DDCalendar / OBDragDrop**: Tages- und Zeitleistenansicht sowie zugehörige Gesten. Der Zeitachsen-Controller ist im Projekt vorhanden; seine Umschaltung ist in der aktuellen Detailansicht nicht aktiv. Vor Änderungen prüfen, welche Funktionen benötigt und wie sie erreichbar gemacht werden sollen.
- **RESideMenu**: Navigation und Seitenmenü. Die veraltete appweite Berührungssperre während Menüanimationen wurde durch eine auf das Menü begrenzte Sperre ersetzt. Die Menüposition verwendet die Ausrichtung der zugehörigen Fenster-Szene beziehungsweise die Ansicht, wenn keine Szene vorliegt; Größenänderungen verwenden den aktuellen UIKit-Übergangsmechanismus. Nicht mehr benötigte iOS-7-Abfragen wurden entfernt. Ein vollständiger Austausch der Komponente und die Prüfung der Navigation zwischen allen Hauptansichten stehen noch aus.
- **SKSTableView**: Projektfilter, Projektauswahl und alle vier Reportansichten verwenden UIKit-Tabellen. Die nicht mehr verwendete Tabellenklasse, ihre einfache Tabellenzelle und ihre Indexklasse wurden aus Projekt und App-Build entfernt. Die verbleibenden Projekt- und Berichtszellen verwenden ein eigenes, auf tatsächlich genutzte Funktionen verkleinertes Protokoll und eine eigene Aufklappmarkierung; ungenutzte Schnittstellen wurden entfernt. Isolierte Tests prüfen Hierarchien, Auswahl und Berichtswerte; die drei Zeiträume und die Navigation wurden mit Testdaten im Simulator geprüft.
- **UAAppReviewManager**: Aus dem App-Build entfernt. In den Einstellungen bleiben der vorhandene Support-Link und ein direkter App-Store-Bewertungslink verfügbar. Der ursprüngliche Quellcode liegt noch im Repository. Es wird keine automatische Bewertungsaufforderung ausgelöst; der Bewertungslink öffnet den App Store auf Wunsch der Nutzerin oder des Nutzers.
- **IAPHelper / ursprüngliche StoreKit-API**: In-App-Käufe und Wiederherstellung. Die bestehende Projektfreischaltung nutzt die Kennung `com.aximilate.axtimespro.projects` und einen lokal gespeicherten Status. Isolierte Tests prüfen dessen Erhalt, das Speichern und die Benachrichtigung. Dies simuliert keine echte StoreKit-Transaktion und beweist keine Wiederherstellung aus dem App Store. Vor der Umstellung auf die aktuelle API müssen Kauf und Wiederherstellung zusätzlich mit StoreKit-Test beziehungsweise Sandbox-Konto geprüft werden.

Diese Quelltextkopien haben keine im Projekt zuverlässig ausgewiesene Paketversion. Es darf daher nicht angenommen werden, dass sie dem aktuellen Stand ihres jeweiligen Ursprungsprojekts entsprechen.

## Erscheinungsbild

Die App verwendet vorerst auch bei aktiviertem iOS-Dunkelmodus das helle Erscheinungsbild, da viele vorhandene Ansichten feste helle Hintergründe verwenden. Ein vollständig abgestimmter Dunkelmodus mit geeigneten Farben und Kontrasten bleibt eine eigene Modernisierungsaufgabe.

## Swift-6-Prüfung

Der App-Target verwendet Swift-Sprachmodus 5. Ein isolierter Debug-Simulator-Build mit Xcode 27.2, Swift-Compiler 6.4.2 und `SWIFT_STRICT_CONCURRENCY=complete` im bestehenden Sprachmodus war erfolgreich. Er erzeugte 237 unterschiedliche nebenläufigkeitsbezogene Diagnosezeilen an 18 Swift-Dateien. Die Zahl ist eine Momentaufnahme und kein Maß für die Anzahl tatsächlicher Fehler.

Betroffen sind unter anderem UI-Isolation, gemeinsam genutzte Zustände in Datenweitergabe, In-App-Käufen und Watch-Anbindung sowie Objective-C/Swift-Protokolle. Diagnose für Diagnose prüfen, das korrekte Threading herstellen und jeweils Tests ausführen. Nicht allein durch Unterdrücken der Warnungen oder pauschales Wechseln des Sprachmodus als abgeschlossen betrachten.

## Daten und Freigabe

Die Bestandsaufnahme und die technische Umstellung können unabhängig vom laufenden iPhone-Backup erfolgen. Bevor die bestehende Installation ersetzt oder eine Version ausgeliefert wird, sind der konkrete Update-Pfad von aXTimes Pro 1.0.6 Build 135, seine Daten und die App-Identität separat zu prüfen. Siehe [README.md](README.md).

## StoreKit-Teststand

Das getrennte Schema `aXTimes-StoreKit-Tests` verwendet ein lokales Testprodukt. Drei Tests prüfen die Sichtbarkeit eines über die alte Schnittstelle ausgelösten Testkaufs in StoreKit 2, die Wiederherstellung eines leeren lokalen Status aus einer simulierten Berechtigung und den Fall ohne Kauf. Sie ersetzen keinen Sandbox-Test und belegen nicht die Übernahme eines echten App-Store-Kaufs. Die TestFlight-Original-App zeigte bei einem Test eine erfolgreiche Wiederherstellung. Ein vollständiger Nachweis für bestehende Käufe und eine Umstellung auf StoreKit 2 stehen noch aus; die getrennte Test-App besitzt eine eigene App-Identität. Einzelheiten stehen in [StoreKitTests/README.md](../StoreKitTests/README.md).
