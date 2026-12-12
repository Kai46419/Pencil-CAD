// Prüfung des Rechenkerns der Belastungsprüfung gegen die Balkentheorie (außerhalb der App):
//   gcc -O2 -I App/Kernel Tests/Stress/stress_test.c App/Kernel/PCKStress.c -lm -o /tmp/stress_test && /tmp/stress_test
#include "PCKStress.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#ifndef TOL
#define TOL 1e-6
#endif

static int addQuad(float *t, int n, const double a[3], const double b[3], const double c[3], const double d[3]) {
    const double *v[6] = {a, b, c, a, c, d};
    for (int k = 0; k < 6; k++) for (int m = 0; m < 3; m++) t[n * 9 + k % 3 * 3 + m + (k / 3) * 9] = (float)v[k][m];
    return n + 2;
}

static int boxMesh(float *t, double x0, double y0, double z0, double x1, double y1, double z1) {
    double p[8][3];
    for (int n = 0; n < 8; n++) { p[n][0] = (n & 1) ? x1 : x0; p[n][1] = (n & 2) ? y1 : y0; p[n][2] = (n & 4) ? z1 : z0; }
    int n = 0;
    n = addQuad(t, n, p[0], p[2], p[3], p[1]);
    n = addQuad(t, n, p[4], p[5], p[7], p[6]);
    n = addQuad(t, n, p[0], p[1], p[5], p[4]);
    n = addQuad(t, n, p[2], p[6], p[7], p[3]);
    n = addQuad(t, n, p[0], p[4], p[6], p[2]);
    n = addQuad(t, n, p[1], p[3], p[7], p[5]);
    return n;
}

/// Kragbalken L×b×h entlang X, bei x = 0 eingespannt, Kraft F nach −Z am freien Ende
static void cantilever(const char *name, double L, double b, double h, int nx, int ny, int nz, double E, double nu, double F,
                       double pad) {
    PCKStressGrid g;
    g.nx = nx; g.ny = ny; g.nz = nz;
    g.hx = (L + 2 * pad) / nx; g.hy = (b + 2 * pad) / ny; g.hz = (h + 2 * pad) / nz;
    g.ox = -pad; g.oy = -pad; g.oz = -pad;
    float tris[12 * 9];
    int count = boxMesh(tris, 0, 0, 0, L, b, h);
    long cells = (long)nx * ny * nz, nodes = (long)(nx + 1) * (ny + 1) * (nz + 1);
    float *alpha = malloc(sizeof(float) * cells);
    int filled = pck_stress_voxelize(tris, count, &g, alpha);
    double volume = 0;
    for (long e = 0; e < cells; e++) volume += alpha[e] * g.hx * g.hy * g.hz;
    unsigned char *fixed = calloc(nodes, 1);
    double *force = calloc(nodes * 3, sizeof(double));
    double *u = calloc(nodes * 3, sizeof(double));
    double *vm = calloc(nodes, sizeof(double));
    // Knoten mit Material
    unsigned char *used = calloc(nodes, 1);
    for (int k = 0; k < nz; k++) for (int j = 0; j < ny; j++) for (int i = 0; i < nx; i++) {
        if (alpha[i + (long)nx * (j + (long)ny * k)] < 0.1f) continue;
        for (int n = 0; n < 8; n++) used[(i + (n & 1)) + (long)(nx + 1) * ((j + ((n >> 1) & 1)) + (long)(ny + 1) * (k + ((n >> 2) & 1)))] = 1;
    }
    int imin = nx + 1, imax = -1;
    for (int k = 0; k <= nz; k++) for (int j = 0; j <= ny; j++) for (int i = 0; i <= nx; i++) {
        if (!used[i + (long)(nx + 1) * (j + (long)(ny + 1) * k)]) continue;
        if (i < imin) imin = i;
        if (i > imax) imax = i;
    }
    int tip = 0;
    for (int k = 0; k <= nz; k++) for (int j = 0; j <= ny; j++) {
        long a = imin + (long)(nx + 1) * (j + (long)(ny + 1) * k), c = imax + (long)(nx + 1) * (j + (long)(ny + 1) * k);
        if (used[a]) fixed[a] = 1;
        if (used[c]) tip++;
    }
    for (int k = 0; k <= nz; k++) for (int j = 0; j <= ny; j++) {
        long c = imax + (long)(nx + 1) * (j + (long)(ny + 1) * k);
        if (used[c]) force[c * 3 + 2] = -F / tip;
    }
    double residual = 0;
    clock_t start = clock();
    int iterations = pck_stress_solve(&g, alpha, 0.1f, fixed, force, E, nu, 20000, TOL, u, vm, NULL, &residual);
    double seconds = (double)(clock() - start) / CLOCKS_PER_SEC;
    double deflection = 0, peak = 0;
    for (long n = 0; n < nodes; n++) {
        if (!used[n]) continue;
        if (fabs(u[n * 3 + 2]) > deflection) deflection = fabs(u[n * 3 + 2]);
    }
    // Höchste Spannung ohne die Knoten direkt an Einspannung und Last (dort stört die Randbedingung)
    for (int k = 0; k <= nz; k++) for (int j = 0; j <= ny; j++) for (int i = imin + 1; i <= imax - 2; i++) {
        long n = i + (long)(nx + 1) * (j + (long)(ny + 1) * k);
        if (used[n] && vm[n] > peak) peak = vm[n];
    }
    double Lg = (imax - imin) * g.hx;
    double I = b * h * h * h / 12;
    double exact = F * Lg * Lg * Lg / (3 * E * I);
    double xs = Lg - g.hx;   // Abstand des ersten ausgewerteten Querschnitts von der Last
    double sigma = F * xs * (h / 2) / I;
    printf("%-34s %3d×%2d×%2d  Zellen %6d  Vol %.0f (soll %.0f)  Iter %5d  %.2fs  Rest %.1e\n", name, nx, ny, nz, filled,
           volume, L * b * h, iterations, seconds, residual);
    printf("    Durchbiegung %.4f mm (Balkentheorie %.4f, %+.1f %%)   Spannung %.2f MPa (Theorie %.2f, %+.1f %%)\n",
           deflection, exact, (deflection / exact - 1) * 100, peak, sigma, (peak / sigma - 1) * 100);
    free(alpha); free(fixed); free(force); free(u); free(vm); free(used);
}

int main(void) {
    // Gitter passt genau auf den Balken (pad = 0)
    cantilever("Balken 100×10×5, 1 Lage", 100, 10, 5, 20, 2, 1, 3300, 0.0, 10, 0);
    cantilever("Balken 100×10×5, 2 Lagen", 100, 10, 5, 20, 2, 2, 3300, 0.0, 10, 0);
    cantilever("Balken 100×10×5, 4 Lagen", 100, 10, 5, 40, 4, 4, 3300, 0.0, 10, 0);
    cantilever("wie oben, nu = 0,36", 100, 10, 5, 40, 4, 4, 3300, 0.36, 10, 0);
    cantilever("Platte 200×100×3, 2 Lagen", 200, 100, 3, 67, 33, 2, 2000, 0.38, 20, 0);
    // Gitter größer als der Körper: Randzellen nur teilweise gefüllt
    cantilever("Balken, Gitter versetzt (pad 0,7)", 100, 10, 5, 41, 5, 3, 3300, 0.0, 10, 0.7);
    cantilever("TPU 95A, nu = 0,45", 100, 10, 5, 40, 4, 4, 44, 0.45, 1, 0);
    return 0;
}
