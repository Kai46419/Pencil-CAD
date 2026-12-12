// Build 151 (Kai: „simulierte Belastbarkeitsprüfung“): Rechenkern der Belastungsprüfung.
// Lineare Elastizität auf einem regelmäßigen Quadergitter (Voxel mit eigener Kantenlänge je Achse):
// - pck_stress_voxelize: Dreiecksnetz des Körpers → Füllgrad je Zelle (0…1)
// - pck_stress_solve: Verschiebungen und Vergleichsspannung (von Mises) an den Gitterknoten
// Elemente: 8-Knoten-Quader mit 9 inkompatiblen Moden (Wilson/Taylor) – biegt auch mit wenigen Lagen über die
// Dicke richtig, ohne die Schubversteifung einfacher Quader. Löser: vorkonditionierte konjugierte Gradienten,
// matrixfrei (alle Zellen haben dieselbe Elementmatrix).
// Einheiten: mm, N, MPa. Reines C, damit sich der Kern außerhalb der App gegen bekannte Lösungen prüfen lässt
// (Tests/Stress/stress_test.c).

#ifndef PCK_STRESS_H
#define PCK_STRESS_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    /// Zellen je Achse
    int nx, ny, nz;
    /// Ecke mit den kleinsten Koordinaten
    double ox, oy, oz;
    /// Kantenlängen einer Zelle
    double hx, hy, hz;
} PCKStressGrid;

/// Füllgrad je Zelle aus einem geschlossenen Dreiecksnetz. tris: je Dreieck 9 Werte (x, y, z dreier Punkte).
/// alpha: nx·ny·nz Werte, Zelle (i, j, k) bei i + nx·(j + ny·k). Rückgabe: Zahl der Zellen mit Füllgrad > 0.
int pck_stress_voxelize(const float *tris, int triCount, const PCKStressGrid *grid, float *alpha);

/// Löst K·u = f. Knoten (i, j, k) bei i + (nx+1)·(j + (ny+1)·k).
/// alpha: Füllgrad je Zelle (Zellen unter minAlpha zählen nicht). fixed: je Knoten 1 = festgehalten.
/// force: je Knoten 3 Werte (N). E in MPa, nu Querkontraktionszahl.
/// u: je Knoten 3 Verschiebungen (mm). vonMises: je Knoten Vergleichsspannung (MPa), Knoten ohne Material −1.
/// cancel: zeigt auf einen Wert, der von außen auf 1 gesetzt werden kann (Abbruch); darf NULL sein.
/// Rückgabe: Zahl der Iterationen; −1 = abgebrochen, −2 = nichts festgehalten bzw. keine Last, −3 = zu wenig Speicher.
int pck_stress_solve(const PCKStressGrid *grid, const float *alpha, float minAlpha, const unsigned char *fixed,
                     const double *force, double E, double nu, int maxIterations, double tolerance,
                     double *u, double *vonMises, const int *cancel, double *residualOut);

#ifdef __cplusplus
}
#endif

#endif
