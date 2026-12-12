#include "PCKCrash.h"

#include <execinfo.h>
#include <fcntl.h>
#include <signal.h>
#include <string.h>
#include <unistd.h>

static int pck_crash_fd = -1;

static void pck_crash_write(const char *text) {
    if (pck_crash_fd < 0) return;
    ssize_t written = write(pck_crash_fd, text, strlen(text));
    (void)written;
}

static void pck_crash_handler(int sig) {
    const char *name = "Signal unbekannt";
    switch (sig) {
        case SIGABRT: name = "SIGABRT - Abbruch (Ausnahme, z. B. im Geometriekern, oder fehlgeschlagene Pruefung)"; break;
        case SIGSEGV: name = "SIGSEGV - ungueltiger Speicherzugriff"; break;
        case SIGBUS: name = "SIGBUS - ungueltiger Speicherzugriff (Bus)"; break;
        case SIGILL: name = "SIGILL - ungueltiger Befehl"; break;
        case SIGFPE: name = "SIGFPE - Rechenfehler"; break;
        case SIGTRAP: name = "SIGTRAP - Swift-Falle (z. B. Index ausserhalb, nil entpackt, Ueberlauf)"; break;
        default: break;
    }
    pck_crash_write(name);
    pck_crash_write("\n");
    void *frames[96];
    int count = backtrace(frames, 96);
    if (pck_crash_fd >= 0 && count > 0) backtrace_symbols_fd(frames, count, pck_crash_fd);
    // Weiter an das System: Standardbehandlung wiederherstellen und das Signal erneut ausloesen
    signal(sig, SIG_DFL);
    raise(sig);
}

void pck_crash_install(const char *path) {
    if (path == NULL) return;
    if (pck_crash_fd >= 0) close(pck_crash_fd);
    pck_crash_fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    static const int signals[] = {SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP};
    for (size_t k = 0; k < sizeof(signals) / sizeof(signals[0]); ++k) {
        struct sigaction action;
        memset(&action, 0, sizeof(action));
        action.sa_handler = pck_crash_handler;
        sigemptyset(&action.sa_mask);
        sigaction(signals[k], &action, NULL);
    }
}
