// Rechenkern der Belastungsprüfung (siehe PCKStress.h).

#include "PCKStress.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#ifdef __APPLE__
#include <dispatch/dispatch.h>
#endif

// MARK: Voxel

static int pck_compare_float(const void *a, const void *b) {
    float x = *(const float *)a, y = *(const float *)b;
    return x < y ? -1 : (x > y ? 1 : 0);
}

int pck_stress_voxelize(const float *tris, int triCount, const PCKStressGrid *grid, float *alpha) {
    const int nx = grid->nx, ny = grid->ny, nz = grid->nz;
    const int S = 4;                      // Strahlen je Zelle und Richtung (16 je Zelle)
    const int cx = nx * S, cy = ny * S;   // Strahlen entlang Z
    const long columns = (long)cx * cy;
    memset(alpha, 0, sizeof(float) * (size_t)nx * ny * nz);
    if (triCount <= 0 || columns <= 0) return 0;
    int *count = (int *)calloc((size_t)columns + 1, sizeof(int));
    if (!count) return 0;
    const double sx = grid->hx / S, sy = grid->hy / S;
    // Leicht versetzte Strahlen: kein Strahl trifft genau eine Netzkante
    const double jx = 0.5 + 1.3e-4, jy = 0.5 - 2.1e-4;
    float *hits = NULL;
    for (int pass = 0; pass < 2; pass++) {
        if (pass == 1) {
            long total = 0;
            for (long c = 0; c < columns; c++) {
                int n = count[c];
                count[c] = (int)total;
                total += n;
            }
            count[columns] = (int)total;
            hits = (float *)malloc(sizeof(float) * (size_t)(total > 0 ? total : 1));
            if (!hits) {
                free(count);
                return 0;
            }
        }
        for (int t = 0; t < triCount; t++) {
            const float *p = tris + (size_t)t * 9;
            const double ax = p[0], ay = p[1], az = p[2], bx = p[3], by = p[4], bz = p[5], qx = p[6], qy = p[7], qz = p[8];
            const double det = (bx - ax) * (qy - ay) - (qx - ax) * (by - ay);
            if (fabs(det) < 1e-14) continue;   // senkrecht bzw. entartet: kein Schnitt mit senkrechten Strahlen
            double minx = fmin(ax, fmin(bx, qx)), maxx = fmax(ax, fmax(bx, qx));
            double miny = fmin(ay, fmin(by, qy)), maxy = fmax(ay, fmax(by, qy));
            int i0 = (int)floor((minx - grid->ox) / sx - jx), i1 = (int)ceil((maxx - grid->ox) / sx - jx);
            int j0 = (int)floor((miny - grid->oy) / sy - jy), j1 = (int)ceil((maxy - grid->oy) / sy - jy);
            if (i0 < 0) i0 = 0;
            if (j0 < 0) j0 = 0;
            if (i1 > cx - 1) i1 = cx - 1;
            if (j1 > cy - 1) j1 = cy - 1;
            for (int j = j0; j <= j1; j++) {
                const double y = grid->oy + (j + jy) * sy;
                for (int i = i0; i <= i1; i++) {
                    const double x = grid->ox + (i + jx) * sx;
                    const double u = ((x - ax) * (qy - ay) - (qx - ax) * (y - ay)) / det;
                    const double v = ((bx - ax) * (y - ay) - (x - ax) * (by - ay)) / det;
                    if (u < 0 || v < 0 || u + v > 1) continue;
                    const long c = (long)i + (long)cx * j;
                    if (pass == 0) {
                        count[c]++;
                    } else {
                        hits[count[c]++] = (float)(az + u * (bz - az) + v * (qz - az));
                    }
                }
            }
        }
    }
    // Nach dem zweiten Durchlauf zeigt count[c] auf das Ende der Spalte c; Anfang = Ende der Spalte davor
    const double share = 1.0 / (S * S);
    for (long c = 0; c < columns; c++) {
        const int begin = c == 0 ? 0 : count[c - 1];
        int n = count[c] - begin;
        if (n < 2) continue;
        float *h = hits + begin;
        qsort(h, (size_t)n, sizeof(float), pck_compare_float);
        if (n % 2 == 1) n--;
        const int ci = (int)(c % cx) / S, cj = (int)(c / cx) / S;
        for (int m = 0; m + 1 < n; m += 2) {
            const double z0 = (h[m] - grid->oz) / grid->hz, z1 = (h[m + 1] - grid->oz) / grid->hz;
            int k0 = (int)floor(z0), k1 = (int)floor(z1);
            if (k0 < 0) k0 = 0;
            if (k1 > nz - 1) k1 = nz - 1;
            for (int k = k0; k <= k1; k++) {
                const double lo = z0 > k ? z0 : k, hi = z1 < k + 1 ? z1 : k + 1;
                if (hi > lo) alpha[ci + (long)nx * (cj + (long)ny * k)] += (float)((hi - lo) * share);
            }
        }
    }
    free(hits);
    free(count);
    int filled = 0;
    for (long e = 0; e < (long)nx * ny * nz; e++) {
        if (alpha[e] > 1) alpha[e] = 1;
        if (alpha[e] > 0) filled++;
    }
    return filled;
}

// MARK: Element

/// Stoffmatrix (isotrop), Reihenfolge xx, yy, zz, xy, yz, zx
static void pck_material(double E, double nu, double D[6][6]) {
    memset(D, 0, sizeof(double) * 36);
    const double lambda = E * nu / ((1 + nu) * (1 - 2 * nu)), mu = E / (2 * (1 + nu));
    for (int a = 0; a < 3; a++) {
        for (int b = 0; b < 3; b++) D[a][b] = lambda;
        D[a][a] = lambda + 2 * mu;
        D[a + 3][a + 3] = mu;
    }
}

/// Verzerrungsmatrizen an der Stelle (xi, eta, zeta): B (6×24, Knotenverschiebungen), G (6×9, inkompatible Moden)
static void pck_strain_matrices(double xi, double eta, double zeta, double hx, double hy, double hz,
                                double B[6][24], double G[6][9]) {
    memset(B, 0, sizeof(double) * 6 * 24);
    memset(G, 0, sizeof(double) * 6 * 9);
    for (int n = 0; n < 8; n++) {
        const double sx = (n & 1) ? 1 : -1, sy = (n & 2) ? 1 : -1, sz = (n & 4) ? 1 : -1;
        const double dx = sx * (1 + sy * eta) * (1 + sz * zeta) / 8 * (2 / hx);
        const double dy = sy * (1 + sx * xi) * (1 + sz * zeta) / 8 * (2 / hy);
        const double dz = sz * (1 + sx * xi) * (1 + sy * eta) / 8 * (2 / hz);
        B[0][3 * n] = dx;
        B[1][3 * n + 1] = dy;
        B[2][3 * n + 2] = dz;
        B[3][3 * n] = dy;
        B[3][3 * n + 1] = dx;
        B[4][3 * n + 1] = dz;
        B[4][3 * n + 2] = dy;
        B[5][3 * n] = dz;
        B[5][3 * n + 2] = dx;
    }
    // Moden 1 − xi², 1 − eta², 1 − zeta²: je Mode nur eine Ableitung ungleich null
    const double g[3][3] = {{-2 * xi * (2 / hx), 0, 0}, {0, -2 * eta * (2 / hy), 0}, {0, 0, -2 * zeta * (2 / hz)}};
    for (int m = 0; m < 3; m++) {
        const double gx = g[m][0], gy = g[m][1], gz = g[m][2];
        G[0][3 * m] = gx;
        G[1][3 * m + 1] = gy;
        G[2][3 * m + 2] = gz;
        G[3][3 * m] = gy;
        G[3][3 * m + 1] = gx;
        G[4][3 * m + 1] = gz;
        G[4][3 * m + 2] = gy;
        G[5][3 * m] = gz;
        G[5][3 * m + 2] = gx;
    }
}

/// 9×9 invertieren (Gauß-Jordan mit Zeilentausch); 0 = singulär
static int pck_invert9(double A[9][9], double inverse[9][9]) {
    double M[9][18];
    for (int r = 0; r < 9; r++) {
        for (int c = 0; c < 9; c++) {
            M[r][c] = A[r][c];
            M[r][c + 9] = r == c ? 1 : 0;
        }
    }
    for (int col = 0; col < 9; col++) {
        int pivot = col;
        for (int r = col + 1; r < 9; r++) {
            if (fabs(M[r][col]) > fabs(M[pivot][col])) pivot = r;
        }
        if (fabs(M[pivot][col]) < 1e-300) return 0;
        if (pivot != col) {
            for (int c = 0; c < 18; c++) {
                const double swap = M[col][c];
                M[col][c] = M[pivot][c];
                M[pivot][c] = swap;
            }
        }
        const double d = M[col][col];
        for (int c = 0; c < 18; c++) M[col][c] /= d;
        for (int r = 0; r < 9; r++) {
            if (r == col) continue;
            const double f = M[r][col];
            if (f == 0) continue;
            for (int c = 0; c < 18; c++) M[r][c] -= f * M[col][c];
        }
    }
    for (int r = 0; r < 9; r++) {
        for (int c = 0; c < 9; c++) inverse[r][c] = M[r][c + 9];
    }
    return 1;
}

typedef struct {
    /// Elementmatrix nach Kondensation der inkompatiblen Moden
    double K[24][24];
    /// a = R·u: Amplituden der inkompatiblen Moden aus den Knotenverschiebungen
    double R[9][24];
    /// Spannung an den acht Ecken: sigma = S[ecke]·u (6×24, Moden schon eingerechnet)
    double S[8][6][24];
} PCKElement;

static int pck_element(double hx, double hy, double hz, double E, double nu, PCKElement *element) {
    double D[6][6];
    pck_material(E, nu, D);
    double Kuu[24][24], Kua[24][9], Kaa[9][9];
    memset(Kuu, 0, sizeof(Kuu));
    memset(Kua, 0, sizeof(Kua));
    memset(Kaa, 0, sizeof(Kaa));
    const double gp = 0.5773502691896258, weight = hx * hy * hz / 8;
    double B[6][24], G[6][9], DB[6][24], DG[6][9];
    for (int q = 0; q < 8; q++) {
        pck_strain_matrices((q & 1) ? gp : -gp, (q & 2) ? gp : -gp, (q & 4) ? gp : -gp, hx, hy, hz, B, G);
        for (int r = 0; r < 6; r++) {
            for (int c = 0; c < 24; c++) {
                double s = 0;
                for (int k = 0; k < 6; k++) s += D[r][k] * B[k][c];
                DB[r][c] = s;
            }
            for (int c = 0; c < 9; c++) {
                double s = 0;
                for (int k = 0; k < 6; k++) s += D[r][k] * G[k][c];
                DG[r][c] = s;
            }
        }
        for (int r = 0; r < 24; r++) {
            for (int c = 0; c < 24; c++) {
                double s = 0;
                for (int k = 0; k < 6; k++) s += B[k][r] * DB[k][c];
                Kuu[r][c] += s * weight;
            }
            for (int c = 0; c < 9; c++) {
                double s = 0;
                for (int k = 0; k < 6; k++) s += B[k][r] * DG[k][c];
                Kua[r][c] += s * weight;
            }
        }
        for (int r = 0; r < 9; r++) {
            for (int c = 0; c < 9; c++) {
                double s = 0;
                for (int k = 0; k < 6; k++) s += G[k][r] * DG[k][c];
                Kaa[r][c] += s * weight;
            }
        }
    }
    double inverse[9][9];
    if (!pck_invert9(Kaa, inverse)) return 0;
    // R = −Kaa⁻¹·Kau
    for (int r = 0; r < 9; r++) {
        for (int c = 0; c < 24; c++) {
            double s = 0;
            for (int k = 0; k < 9; k++) s += inverse[r][k] * Kua[c][k];
            element->R[r][c] = -s;
        }
    }
    // K = Kuu + Kua·R
    for (int r = 0; r < 24; r++) {
        for (int c = 0; c < 24; c++) {
            double s = Kuu[r][c];
            for (int k = 0; k < 9; k++) s += Kua[r][k] * element->R[k][c];
            element->K[r][c] = s;
        }
    }
    // Symmetrisch machen (Rundung)
    for (int r = 0; r < 24; r++) {
        for (int c = r + 1; c < 24; c++) {
            const double mean = (element->K[r][c] + element->K[c][r]) / 2;
            element->K[r][c] = mean;
            element->K[c][r] = mean;
        }
    }
    // Spannung an den Ecken
    for (int n = 0; n < 8; n++) {
        pck_strain_matrices((n & 1) ? 1 : -1, (n & 2) ? 1 : -1, (n & 4) ? 1 : -1, hx, hy, hz, B, G);
        double strain[6][24];
        for (int r = 0; r < 6; r++) {
            for (int c = 0; c < 24; c++) {
                double s = B[r][c];
                for (int k = 0; k < 9; k++) s += G[r][k] * element->R[k][c];
                strain[r][c] = s;
            }
        }
        for (int r = 0; r < 6; r++) {
            for (int c = 0; c < 24; c++) {
                double s = 0;
                for (int k = 0; k < 6; k++) s += D[r][k] * strain[k][c];
                element->S[n][r][c] = s;
            }
        }
    }
    return 1;
}

// MARK: Löser

typedef struct {
    int nx, ny, nz;
    long nodes;
    /// Aktive Zellen: ihre acht Knoten und der Füllgrad. Nach Farbe sortiert (Parität von i, j, k): Zellen einer
    /// Farbe teilen sich keinen Knoten und dürfen gleichzeitig gerechnet werden.
    long cellCount;
    long colorStart[9];
    int *cellNodes;      // 8 je Zelle
    double *cellScale;
    const PCKElement *element;
    /// 1 = freier Freiheitsgrad
    unsigned char *freeDof;
} PCKSystem;

typedef struct {
    const PCKSystem *system;
    const double *x;
    double *y;
    long begin, end;
    long chunks;
} PCKApplyJob;

/// Ein Abschnitt der Zellen einer Farbe: y += K_e·x_e
static void pck_apply_chunk(void *context, size_t chunk) {
    const PCKApplyJob *job = (const PCKApplyJob *)context;
    const PCKSystem *system = job->system;
    const long span = job->end - job->begin;
    const long from = job->begin + span * (long)chunk / job->chunks;
    const long to = job->begin + span * ((long)chunk + 1) / job->chunks;
    const double *x = job->x;
    double *y = job->y;
    for (long e = from; e < to; e++) {
        const int *nodes = system->cellNodes + e * 8;
        double local[24], out[24];
        for (int n = 0; n < 8; n++) {
            const long base = (long)nodes[n] * 3;
            local[3 * n] = x[base];
            local[3 * n + 1] = x[base + 1];
            local[3 * n + 2] = x[base + 2];
        }
        const double scale = system->cellScale[e];
        for (int r = 0; r < 24; r++) {
            const double *row = system->element->K[r];
            double s = 0;
            for (int c = 0; c < 24; c++) s += row[c] * local[c];
            out[r] = s * scale;
        }
        for (int n = 0; n < 8; n++) {
            const long base = (long)nodes[n] * 3;
            y[base] += out[3 * n];
            y[base + 1] += out[3 * n + 1];
            y[base + 2] += out[3 * n + 2];
        }
    }
}

/// y = K·x (nur freie Freiheitsgrade; festgehaltene liefern 0). Je Farbe auf mehreren Kernen.
static void pck_apply(const PCKSystem *system, const double *x, double *y) {
    memset(y, 0, sizeof(double) * (size_t)system->nodes * 3);
    for (int color = 0; color < 8; color++) {
        PCKApplyJob job;
        job.system = system;
        job.x = x;
        job.y = y;
        job.begin = system->colorStart[color];
        job.end = system->colorStart[color + 1];
        const long count = job.end - job.begin;
        if (count <= 0) continue;
        job.chunks = count / 200;
        if (job.chunks > 8) job.chunks = 8;
        if (job.chunks < 1) job.chunks = 1;
#ifdef __APPLE__
        if (job.chunks > 1) {
            dispatch_apply_f((size_t)job.chunks, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), &job,
                             pck_apply_chunk);
            continue;
        }
#endif
#ifdef _OPENMP
#pragma omp parallel for
#endif
        for (long chunk = 0; chunk < job.chunks; chunk++) pck_apply_chunk(&job, (size_t)chunk);
    }
    const long dofs = system->nodes * 3;
    for (long d = 0; d < dofs; d++) {
        if (!system->freeDof[d]) y[d] = 0;
    }
}

int pck_stress_solve(const PCKStressGrid *grid, const float *alpha, float minAlpha, const unsigned char *fixed,
                     const double *force, double E, double nu, int maxIterations, double tolerance,
                     double *u, double *vonMises, const int *cancel, double *residualOut) {
    const int nx = grid->nx, ny = grid->ny, nz = grid->nz;
    const long nodes = (long)(nx + 1) * (ny + 1) * (nz + 1), dofs = nodes * 3, cells = (long)nx * ny * nz;
    if (residualOut) *residualOut = 0;
    PCKElement *element = (PCKElement *)malloc(sizeof(PCKElement));
    if (!element) return -3;
    if (nu > 0.49) nu = 0.49;
    if (!pck_element(grid->hx, grid->hy, grid->hz, E, nu, element)) {
        free(element);
        return -3;
    }
    long active = 0;
    for (long e = 0; e < cells; e++) {
        if (alpha[e] >= minAlpha) active++;
    }
    PCKSystem system;
    system.nx = nx;
    system.ny = ny;
    system.nz = nz;
    system.nodes = nodes;
    system.cellCount = active;
    system.element = element;
    system.cellNodes = (int *)malloc(sizeof(int) * (size_t)(active > 0 ? active : 1) * 8);
    system.cellScale = (double *)malloc(sizeof(double) * (size_t)(active > 0 ? active : 1));
    system.freeDof = (unsigned char *)calloc((size_t)dofs, 1);
    double *r = (double *)calloc((size_t)dofs, sizeof(double));
    double *z = (double *)calloc((size_t)dofs, sizeof(double));
    double *p = (double *)calloc((size_t)dofs, sizeof(double));
    double *q = (double *)calloc((size_t)dofs, sizeof(double));
    double *diagonal = (double *)calloc((size_t)dofs, sizeof(double));
    double *weight = (double *)calloc((size_t)nodes, sizeof(double));
    double *stress = (double *)calloc((size_t)nodes * 6, sizeof(double));
    int result = -3;
    if (!system.cellNodes || !system.cellScale || !system.freeDof || !r || !z || !p || !q || !diagonal || !weight || !stress) {
        goto done;
    }
    {
        // Zellen nach Farbe einsortieren: erst zählen, dann füllen
        const long rowNodes = nx + 1, layerNodes = (long)(nx + 1) * (ny + 1);
        long fill[8];
        for (int c = 0; c <= 8; c++) system.colorStart[c] = 0;
        for (int k = 0; k < nz; k++) {
            for (int j = 0; j < ny; j++) {
                for (int i = 0; i < nx; i++) {
                    if (alpha[i + (long)nx * (j + (long)ny * k)] < minAlpha) continue;
                    system.colorStart[((i & 1) | ((j & 1) << 1) | ((k & 1) << 2)) + 1]++;
                }
            }
        }
        for (int c = 0; c < 8; c++) {
            system.colorStart[c + 1] += system.colorStart[c];
            fill[c] = system.colorStart[c];
        }
        for (int k = 0; k < nz; k++) {
            for (int j = 0; j < ny; j++) {
                for (int i = 0; i < nx; i++) {
                    const long cell = i + (long)nx * (j + (long)ny * k);
                    if (alpha[cell] < minAlpha) continue;
                    const long index = fill[(i & 1) | ((j & 1) << 1) | ((k & 1) << 2)]++;
                    int *nodesOut = system.cellNodes + index * 8;
                    for (int n = 0; n < 8; n++) {
                        nodesOut[n] = (int)((i + (n & 1)) + rowNodes * (j + ((n >> 1) & 1)) + layerNodes * (k + ((n >> 2) & 1)));
                    }
                    system.cellScale[index] = alpha[cell] > 1 ? 1 : alpha[cell];
                }
            }
        }
    }
    // Freie Freiheitsgrade: Knoten an Material und nicht festgehalten
    long fixedNodes = 0;
    for (long e = 0; e < active; e++) {
        const int *cellNodes = system.cellNodes + e * 8;
        for (int n = 0; n < 8; n++) {
            const long base = (long)cellNodes[n] * 3;
            system.freeDof[base] = 1;
            system.freeDof[base + 1] = 1;
            system.freeDof[base + 2] = 1;
            for (int c = 0; c < 3; c++) diagonal[base + c] += element->K[3 * n + c][3 * n + c] * system.cellScale[e];
        }
    }
    for (long n = 0; n < nodes; n++) {
        if (fixed[n] && system.freeDof[n * 3]) {
            fixedNodes++;
            system.freeDof[n * 3] = 0;
            system.freeDof[n * 3 + 1] = 0;
            system.freeDof[n * 3 + 2] = 0;
        }
    }
    double load = 0;
    for (long d = 0; d < dofs; d++) {
        u[d] = 0;
        r[d] = system.freeDof[d] ? force[d] : 0;
        load += r[d] * r[d];
    }
    if (fixedNodes == 0 || load <= 0 || active == 0) {
        result = -2;
        goto done;
    }
    {
        // Vorkonditionierte konjugierte Gradienten (Jacobi)
        double rz = 0;
        for (long d = 0; d < dofs; d++) {
            z[d] = system.freeDof[d] ? r[d] / diagonal[d] : 0;
            p[d] = z[d];
            rz += r[d] * z[d];
        }
        const double stop = tolerance * tolerance * load;
        int iteration = 0;
        double residual = load;
        while (iteration < maxIterations && residual > stop) {
            // Von außen gesetzt, während hier gerechnet wird: flüchtig lesen
            if (cancel && *(const volatile int *)cancel) {
                result = -1;
                goto done;
            }
            pck_apply(&system, p, q);
            double pq = 0;
            for (long d = 0; d < dofs; d++) pq += p[d] * q[d];
            if (pq <= 0) break;
            const double step = rz / pq;
            double next = 0;
            residual = 0;
            for (long d = 0; d < dofs; d++) {
                u[d] += step * p[d];
                r[d] -= step * q[d];
                residual += r[d] * r[d];
                z[d] = system.freeDof[d] ? r[d] / diagonal[d] : 0;
                next += r[d] * z[d];
            }
            const double beta = next / rz;
            rz = next;
            for (long d = 0; d < dofs; d++) p[d] = z[d] + beta * p[d];
            iteration++;
        }
        if (residualOut) *residualOut = sqrt(residual / load);
        result = iteration;
    }
    // Spannungen an den Ecken jeder Zelle, an den Knoten nach Füllgrad gemittelt
    for (long e = 0; e < active; e++) {
        const int *cellNodes = system.cellNodes + e * 8;
        double local[24];
        for (int n = 0; n < 8; n++) {
            const long base = (long)cellNodes[n] * 3;
            local[3 * n] = u[base];
            local[3 * n + 1] = u[base + 1];
            local[3 * n + 2] = u[base + 2];
        }
        const double w = system.cellScale[e];
        for (int n = 0; n < 8; n++) {
            double *target = stress + (long)cellNodes[n] * 6;
            for (int c = 0; c < 6; c++) {
                const double *row = element->S[n][c];
                double s = 0;
                for (int k = 0; k < 24; k++) s += row[k] * local[k];
                target[c] += s * w;
            }
            weight[cellNodes[n]] += w;
        }
    }
    for (long n = 0; n < nodes; n++) {
        if (weight[n] <= 0) {
            vonMises[n] = -1;
            continue;
        }
        const double *s = stress + n * 6;
        const double xx = s[0] / weight[n], yy = s[1] / weight[n], zz = s[2] / weight[n];
        const double xy = s[3] / weight[n], yz = s[4] / weight[n], zx = s[5] / weight[n];
        vonMises[n] = sqrt(0.5 * ((xx - yy) * (xx - yy) + (yy - zz) * (yy - zz) + (zz - xx) * (zz - xx))
                           + 3 * (xy * xy + yz * yz + zx * zx));
    }
done:
    free(system.cellNodes);
    free(system.cellScale);
    free(system.freeDof);
    free(r);
    free(z);
    free(p);
    free(q);
    free(diagonal);
    free(weight);
    free(stress);
    free(element);
    return result;
}
