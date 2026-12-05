// Punctuation benchmark harness: every sample of a manifest through tinyasr as the app runs it (a live session,
// audio pushed in 100 ms chunks, beam 4, commits joined) and through the full-file pass (beam 4), each in the given
// languages. One TSV line per run:
//   id  langs  path(live|file)  ms  hypothesis
// Usage: punct MODEL VAD manifest LANGS...   (LANGS: "uk", "" for every language of the model)
// Settings to compare (environment): PUNCT_BEAM (live session's beam; 0: tinyasr's default, 4), PUNCT_LOW_CPU=1,
// PUNCT_LIVE_ONLY=1 (skip the whole-file pass).
#include "tinyasr.h"
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }

static unsigned char *slurp(const char *path, size_t *n) {
    FILE *f = fopen(path, "rb"); if (!f) { perror(path); exit(1); }
    fseek(f, 0, SEEK_END); *n = (size_t)ftell(f); fseek(f, 0, SEEK_SET);
    unsigned char *b = malloc(*n); if (fread(b, 1, *n, f) != *n) { perror(path); exit(1); }
    fclose(f); return b;
}

/* 16 kHz mono float32 WAV (afconvert -d LEF32@16000 -c 1): the data chunk's samples */
static float *wav(const char *path, size_t *n) {
    size_t len; unsigned char *b = slurp(path, &len);
    for (size_t p = 12; p + 8 <= len;) {
        uint32_t size; memcpy(&size, b + p + 4, 4);
        if (!memcmp(b + p, "data", 4)) {
            *n = size / 4; float *x = malloc(size); memcpy(x, b + p + 8, size); free(b); return x;
        }
        p += 8 + size + (size & 1);
    }
    fprintf(stderr, "%s: no data chunk\n", path); exit(1);
}

/* appends the "text" of every word in a JSON array of events of the given type ("commit"), or of every word */
static void texts(const char *json, int commits_only, char *out, size_t cap, size_t *len) {
    if (!json) return;
    for (const char *ev = json; (ev = strchr(ev, '{'));) {
        const char *type = strstr(ev, "\"type\":\"");
        const char *next_ev = strstr(ev + 1, "{\"type\"");
        const char *stop = next_ev ? next_ev : ev + strlen(ev);
        int is_commit = type && type < stop && !strncmp(type + 8, "commit", 6);
        if (type && type >= stop) type = NULL;
        if (commits_only && type && !strncmp(type + 8, "eou", 3)) {
            /* the end-of-turn head's verdict at a pause, inline: [eou 0.93] (the scorer reads it, then drops it) */
            const char *pp = strstr(ev, "\"p\":");
            if (pp && pp < stop) {
                int k = snprintf(out + *len, cap - *len, "%s[eou %.2f]", *len ? " " : "", atof(pp + 4));
                if (k > 0 && (size_t)k < cap - *len) *len += (size_t)k;
            }
        }
        if (!commits_only || is_commit) {
            for (const char *p = ev; (p = strstr(p, "\"text\":\"")) && p < stop;) {
                p += 8;
                const char *e = p; while (*e && !(*e == '"' && e[-1] != '\\')) e++;
                int k = snprintf(out + *len, cap - *len, "%s%.*s", *len ? " " : "", (int)(e - p), p);
                if (k > 0 && (size_t)k < cap - *len) *len += (size_t)k;
                p = e;
            }
        }
        if (!next_ev) break;
        ev = next_ev;
    }
}

int main(int argc, char **argv) {
    if (argc < 5) { fprintf(stderr, "usage: punct MODEL VAD manifest LANGS...\n"); return 2; }
    size_t an, vn; unsigned char *a = slurp(argv[1], &an), *v = slurp(argv[2], &vn);
    char err[256];
    tinyasr_models *m = tinyasr_load(a, an, v, vn, err, sizeof err);
    if (!m) { fprintf(stderr, "load: %s\n", err); return 1; }
    tinyasr_set_threads(m, 4);
    FILE *mf = fopen(argv[3], "r"); if (!mf) { perror(argv[3]); return 1; }
    static char line[8192], hyp[16384];
    unsigned beam = getenv("PUNCT_BEAM") ? (unsigned)atoi(getenv("PUNCT_BEAM")) : 0;
    int low_cpu = getenv("PUNCT_LOW_CPU") && atoi(getenv("PUNCT_LOW_CPU"));
    int live_only = getenv("PUNCT_LIVE_ONLY") && atoi(getenv("PUNCT_LIVE_ONLY"));
    while (fgets(line, sizeof line, mf)) {
        char *id = strtok(line, "\t"); strtok(NULL, "\t"); char *path = strtok(NULL, "\t");
        if (!id || !path) continue;
        size_t n; float *x = wav(path, &n);
        for (int l = 4; l < argc; l++) {
            const char *langs = argv[l];
            /* live, as Recognizer: push 100 ms at a time, commits appended, then finish */
            double t0 = now(); size_t len = 0; hyp[0] = 0;
            tinyasr_session *s = tinyasr_session_new(m, langs, NULL, NULL, beam, low_cpu);
            for (size_t i = 0; i < n; i += 1600) {
                size_t k = n - i < 1600 ? n - i : 1600;
                texts(tinyasr_session_push(s, x + i, k), 1, hyp, sizeof hyp, &len);
            }
            texts(tinyasr_session_finish(s), 1, hyp, sizeof hyp, &len);
            tinyasr_session_free(s);
            printf("%s\t%s\tlive\t%.0f\t%s\n", id, *langs ? langs : "auto", (now() - t0) * 1000, hyp);
            if (live_only) continue;
            /* the whole file at once */
            t0 = now(); len = 0; hyp[0] = 0;
            tinyasr_file *f = tinyasr_file_new(m, x, n, langs, 4);
            const char *j;
            while ((j = tinyasr_file_next(f))) texts(j, 0, hyp, sizeof hyp, &len);
            tinyasr_file_free(f);
            printf("%s\t%s\tfile\t%.0f\t%s\n", id, *langs ? langs : "auto", (now() - t0) * 1000, hyp);
            fflush(stdout);
        }
        free(x);
    }
    tinyasr_free(m);
    return 0;
}
