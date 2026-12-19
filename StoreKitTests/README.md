# StoreKit-Kompatibilitätstest

Das Schema `aXTimes-StoreKit-Tests` aktiviert die lokale Konfiguration `PremiumTest.storekit`. Sie enthält ausschließlich ein fiktives Testprodukt und darf nicht für App-Store-Builds verwendet werden. Das normale Schema `aXTimes` bleibt unverändert.

Nur auf einem isolierten Simulator ausführen. Die Tests löschen vor und nach jedem Fall die lokalen StoreKit-Testtransaktionen. Für Freischaltungen verwenden sie eigene, temporäre Einstellungen.

## Prüffälle

- Ein Testkauf über die alte Schnittstelle wird mit der neuen Wiederherstellungsfunktion ausgelesen.
- Ein Kauf über StoreKit 2 setzt den bisherigen Schlüssel und benachrichtigt die Oberfläche. Mit leeren lokalen Einstellungen prüfen wir sowohl die automatische Berechtigungsabfrage als auch die manuelle Wiederherstellung.
- Ohne Kauf bleibt der Zugriff gesperrt. Eine vorhandene lokale Freischaltung bleibt bei einer leeren Antwort erhalten und verhindert einen erneuten Kauf.
- Eine bestätigte Rückerstattung nach einem Neustart entfernt nur die zugehörige StoreKit-2-Freischaltung. Ein älterer lokaler Kauf ohne Transaktionskennung bleibt erhalten.
- Eine ausstehende Kaufanfrage schaltet erst nach bestätigter Genehmigung frei.
- Die Unit-Tests prüfen zusätzlich Fehler und Abbruch der Synchronisierung sowie die Anzeige bei fehlenden Produktinformationen.

## Offene Prüfung mit Apples Sandbox

Für einen aussagekräftigen Test werden Apples [Sandbox-Umgebung](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-sandbox), die zur App passende Bundle-ID und Produkt-ID, ein Sandbox-Testkonto und ein geeignetes Testgerät beziehungsweise TestFlight benötigt. Vor einem Test auf einem iPhone mit vorhandenen Daten muss die Installation so geplant werden, dass die bestehende App und ihre Daten geschützt bleiben. Sandbox-Käufe sind simuliert; sie belegen nicht die Übernahme eines echten Kaufs aus dem normalen App Store. Die Übernahme des echten Kaufstatus und der Daten bei einem Update bleibt vor der Veröffentlichung gesondert zu prüfen.
