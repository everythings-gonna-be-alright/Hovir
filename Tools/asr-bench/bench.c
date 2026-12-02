// tinyasr decoder benchmark: every sample of a manifest, clean and with noise mixed in, through the full-context
// pass (tinyasr_file) with several beam widths, in its own language and in Auto ("uk,en"). One TSV line per run:
//   id  lang  noise  snr  beam  mode  ms  hypothesis
// Build: see run.sh. Usage: bench MODEL.tzf VAD.onnx manifest.tsv babble1.wav [babble2.wav ...]
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "tinyasr.h"

static unsigned char *slurp(const char *p, size_t *n) {
    FILE *f = fopen(p, "rb");
    if (!f) { perror(p); exit(1); }
    fseek(f, 0, SEEK_END); *n = (size_t)ftell(f); fseek(f, 0, SEEK_SET);
    unsigned char *b = malloc(*n);
    if (fread(b, 1, *n, f) != *n) { perror(p); exit(1); }
    fclose(f);
    return b;
}

/* 16 kHz mono float WAV samples (a copy) */
static float *wav(const char *p, size_t *count) {
    size_t n; unsigned char *b = slurp(p, &n);
    for (size_t off = 12; off + 8 <= n;) {
        uint32_t sz; memcpy(&sz, b + off + 4, 4);
        if (!memcmp(b + off, "data", 4)) {
            *count = sz / 4;
            float *x = malloc(sz); memcpy(x, b + off + 8, sz); free(b);
            return x;
        }
        off += 8 + sz + (sz & 1);
    }
    fprintf(stderr, "%s: no data\n", p); exit(1);
}

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static double power(const float *x, size_t n) { double s = 0; for (size_t i = 0; i < n; i++) s += (double)x[i] * x[i]; return s / (n ? n : 1); }

/* deterministic gaussian (seeded per sample) */
static uint64_t rng;
static double uniform(void) { rng = rng * 6364136223846793005ULL + 1442695040888963407ULL; return ((rng >> 11) + 0.5) / 9007199254740992.0; }
static double gauss(void) { return sqrt(-2 * log(uniform())) * cos(6.283185307179586 * uniform()); }

static float *babble; static size_t babble_n;

/* speech + noise at an SNR (dB). kind: 0 hiss (smoothed gaussian), 1 babble (other voices) */
static float *noisy(const float *x, size_t n, int kind, double snr, uint64_t seed) {
    float *y = malloc(n * sizeof *y), *z = malloc(n * sizeof *z);
    rng = seed;
    if (kind == 0) { double prev = 0; for (size_t i = 0; i < n; i++) { prev = 0.6 * prev + 0.4 * gauss(); z[i] = (float)prev; } }
    else { size_t start = (size_t)(uniform() * babble_n); for (size_t i = 0; i < n; i++) z[i] = babble[(start + i) % babble_n]; }
    double gain = sqrt(power(x, n) / (pow(10, snr / 10) * power(z, n)));
    for (size_t i = 0; i < n; i++) { double v = x[i] + gain * z[i]; y[i] = (float)(v > 1 ? 1 : v < -1 ? -1 : v); }
    free(z);
    return y;
}

static void decode(const tinyasr_models *m, const float *x, size_t n, const char *langs, unsigned beam, char *out, size_t cap, double *ms) {
    double t0 = now();
    tinyasr_file *f = tinyasr_file_new(m, x, n, langs, beam);
    size_t len = 0; out[0] = 0;
    const char *j;
    while ((j = tinyasr_file_next(f))) {
        for (const char *p = j; (p = strstr(p, "\"text\":\""));) {
            p += 8;
            const char *e = p; while (*e && !(*e == '"' && e[-1] != '\\')) e++;
            int k = snprintf(out + len, cap - len, "%s%.*s", len ? " " : "", (int)(e - p), p);
            if (k > 0 && (size_t)k < cap - len) len += (size_t)k;
            p = e;
        }
    }
    tinyasr_file_free(f);
    *ms = (now() - t0) * 1000;
}

int main(int argc, char **argv) {
    if (argc < 5) { fprintf(stderr, "usage: bench MODEL VAD manifest babble.wav...\n"); return 2; }
    size_t an, vn; unsigned char *a = slurp(argv[1], &an), *v = slurp(argv[2], &vn);
    char err[256];
    tinyasr_models *m = tinyasr_load(a, an, v, vn, err, sizeof err);
    if (!m) { fprintf(stderr, "load: %s\n", err); return 1; }
    tinyasr_set_threads(m, 4);
    /* babble: the tracks summed, each at the same level */
    for (int k = 4; k < argc; k++) {
        size_t n; float *t = wav(argv[k], &n);
        double g = 1 / sqrt(power(t, n));
        if (n > babble_n) { babble = realloc(babble, n * sizeof *babble); memset(babble + babble_n, 0, (n - babble_n) * sizeof *babble); babble_n = n; }
        for (size_t i = 0; i < n; i++) babble[i] += (float)(t[i] * g);
        free(t);
    }
    FILE *mf = fopen(argv[3], "r");
    if (!mf) { perror(argv[3]); return 1; }
    static const double snrs[] = {10, 5, 2, 0};
    static const unsigned beams[] = {1, 2, 4};
    static char line[4096], hyp[8192];
    uint64_t seed = 1;
    while (fgets(line, sizeof line, mf)) {
        char *id = strtok(line, "\t"), *lang = strtok(NULL, "\t"), *path = strtok(NULL, "\t");
        if (!id || !lang || !path) continue;
        size_t n; float *x = wav(path, &n);
        for (int c = 0; c < 9; c++) {   /* clean, hiss x4, babble x4 */
            int kind = c == 0 ? -1 : (c - 1) / 4;
            double snr = c == 0 ? INFINITY : snrs[(c - 1) % 4];
            float *y = kind < 0 ? x : noisy(x, n, kind, snr, seed++ * 7919);
            for (int mode = 0; mode < 2; mode++)
                for (int b = 0; b < 3; b++) {
                    double ms;
                    decode(m, y, n, mode ? "uk,en" : lang, beams[b], hyp, sizeof hyp, &ms);
                    printf("%s\t%s\t%s\t%g\t%u\t%s\t%.0f\t%s\n", id, lang, kind < 0 ? "clean" : kind ? "babble" : "hiss",
                           snr, beams[b], mode ? "auto" : "fixed", ms, hyp);
                    fflush(stdout);
                }
            if (y != x) free(y);
        }
        free(x);
    }
    tinyasr_free(m);
    return 0;
}
