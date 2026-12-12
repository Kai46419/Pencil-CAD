#ifndef PCKCrash_h
#define PCKCrash_h

// Build 162 (Kai: „lege dir einen Speicher für Abstürze an, den du selbst auslesen kannst“): Signal-Fänger. Stürzt die
// App ab (Speicherzugriff, Abbruch im Geometriekern, Swift-Falle), schreibt er Signal und Aufrufliste in eine vorher
// geöffnete Datei und gibt das Signal dann an das System weiter – der normale Absturzbericht entsteht wie bisher.
// Beim nächsten Start liest CrashLog.swift die Datei und macht daraus einen Bericht.

/// Einmal beim Start aufrufen; path = Datei für Signal und Aufrufliste (wird geleert).
void pck_crash_install(const char *path);

#endif
