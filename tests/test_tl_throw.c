/* An exception a program does not catch ends that program, not the app: test_tl_throw HELLO THROWER (what the terminal
   runs, and tests/tl/throw.cpp), and a bad memory access too (a third program, tests/tl/segv.c). */
#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "henge-ios-jit.h"
#include "henge-tl.h"
#include "jit_region.h"

static HvJitRegion jit;
static HengeDualMapping mapping;
_Atomic int henge_tl_ran;
void henge_ios_release_high_room(void) {}
void henge_tool_print(void) {}
void henge_tool_debug_print(void) {}
void henge_tool_swift(void) {}
int henge_vm_state(void) { return 0; }
/* Written in Swift in the app (ToolSwiftArgs.swift, ProjectTools.swift): stand-ins, so the test links. */
void *henge_tool_swift_args(int argc, const char *const *argv) { (void)argc, (void)argv; return NULL; }
void henge_tool_read_line(void) {}
HengeDualMapping *henge_ios_jit_get_mapping(void) { return &mapping; }
static char said[4096];
static size_t nsaid;
static atomic_int busy_seen; /* henge_tl_tool_busy while a run was saying something */
static void output(void *c, const char *p, size_t n) {
    (void)c;
    if (henge_tl_tool_busy()) atomic_store(&busy_seen, 1);
    if (nsaid + n < sizeof said) memcpy(said + nsaid, p, n), nsaid += n, said[nsaid] = 0;
}
static void drawn(const char *b, size_t n) { (void)b, (void)n; }
static void open_url(const char *u) { (void)u; }
static void ended(int code) { (void)code; }
static int failures;
static char **args;

static void run(const char *how, int want, const char *text) {
    const char *argv[] = {args[2], how, NULL}, *env[] = {NULL};
    nsaid = 0, said[0] = 0;
    int rc = henge_tl_tool_run(args[2], 2, argv, env, "/private/tmp", output, NULL);
    int ok = rc == want && strstr(said, "caught\n") && strstr(said, text);
    fprintf(stderr, "%s %s: %d\n", ok ? "ok  " : "FAIL", how, rc);
    if (!ok) failures++, fprintf(stderr, "%s\n", said);
}
/* A bad memory access ends that run with a shell's code for the signal; this process goes on. */
static void fault(const char *how, int want, const char *text) {
    const char *argv[] = {args[3], how, NULL}, *env[] = {NULL};
    nsaid = 0, said[0] = 0;
    int rc = henge_tl_tool_run(args[3], how ? 2 : 1, argv, env, "/private/tmp", output, NULL);
    int ok = rc == want && strstr(said, "start\n") && strstr(said, text) && strstr(said, "faulted at:");
    fprintf(stderr, "%s fault %s: %d\n", ok ? "ok  " : "FAIL", how ? how : "main", rc);
    if (!ok) failures++, fprintf(stderr, "%s\n", said);
}
/* After a tool's blocks, none of the system's threads may still send its faults to the tool's handler: a later fault
   of the app's own there would lose its stack. */
static void ports_left(void) {
    __block atomic_int left = 0;
    dispatch_apply(64, dispatch_get_global_queue(0, 0), ^(size_t i) {
        (void)i;
        exception_mask_t masks[EXC_TYPES_COUNT];
        mach_port_t ports[EXC_TYPES_COUNT];
        exception_behavior_t behaviors[EXC_TYPES_COUNT];
        thread_state_flavor_t flavors[EXC_TYPES_COUNT];
        mach_msg_type_number_t n = EXC_TYPES_COUNT;
        mach_port_t self = mach_thread_self();
        if (!thread_get_exception_ports(self, EXC_MASK_BAD_ACCESS | EXC_MASK_BREAKPOINT, masks, &n, ports, behaviors, flavors))
            for (mach_msg_type_number_t k = 0; k < n; k++)
                if (MACH_PORT_VALID(ports[k])) { atomic_fetch_add(&left, 1); mach_port_deallocate(mach_task_self(), ports[k]); }
        mach_port_deallocate(mach_task_self(), self);
        usleep(5000);
    });
    const int n = atomic_load(&left);
    fprintf(stderr, "%s ports left on system threads: %d\n", n ? "FAIL" : "ok  ", n);
    failures += n != 0;
}
/* A tool that has said nothing for longer than HENGE_TOOL_QUIET_CAP seconds no longer counts as busy. */
static void *quiet_run(void *x) {
    (void)x;
    const char *argv[] = {args[3], "quiet", NULL}, *env[] = {NULL};
    return (void *)(long)henge_tl_tool_run(args[3], 2, argv, env, "/private/tmp", output, NULL);
}
static void quiet(void) {
    setenv("HENGE_TOOL_QUIET_CAP", "2", 1);
    pthread_t t;
    nsaid = 0, said[0] = 0;
    pthread_create(&t, NULL, quiet_run, NULL);
    sleep(1);
    const int early = henge_tl_tool_busy();
    usleep(2300000);
    const int late = henge_tl_tool_busy(), running = henge_tl_tool_running();
    setenv("HENGE_TOOL_QUIET_CAP", "0", 1);
    const int uncapped = henge_tl_tool_busy();
    void *rc;
    pthread_join(t, &rc);
    unsetenv("HENGE_TOOL_QUIET_CAP");
    const int ok = early == 1 && late == 0 && running == 1 && uncapped == 1 && !rc && !henge_tl_tool_running();
    fprintf(stderr, "%s quiet cap: busy %d at 1 s, %d past the cap, %d with no cap\n", ok ? "ok  " : "FAIL", early, late, uncapped);
    failures += !ok;
}
/* The gauge's numbers: part of the region is taken, and the tools that ran are listed with their share of it. */
static void region(void) {
    char list[4096], little[8];
    const size_t used = henge_tl_region_used(), size = henge_tl_region_size();
    const int n = henge_tl_tool_list(list, sizeof list), none = henge_tl_tool_list(little, sizeof little);
    size_t sum = 0;
    for (const char *p = list; (p = strchr(p, '\t')); p++) sum += strtoull(p + 1, NULL, 10);
    const int ok = used && used <= size && n >= 2 && strstr(list, "tl-segv\t") && strstr(list, "tl-throw\t") && sum && sum <= used && !none && !little[0];
    fprintf(stderr, "%s region: %zu of %zu MB, %d tools with %zu KB\n", ok ? "ok  " : "FAIL", used >> 20, size >> 20, n, sum >> 10);
    if (!ok) failures++, fprintf(stderr, "%s\n", list);
}
/* The runs that ended badly are kept, newest first, 20 of the many above; a short buffer gets whole ones only. */
static void trap(void) {
    const char *argv[] = {args[3], "trap", NULL}, *env[] = {NULL};
    nsaid = 0, said[0] = 0;
    const int rc = henge_tl_tool_run(args[3], 2, argv, env, "/private/tmp", output, NULL);
    static char list[32768], little[200];
    const int n = henge_tl_tool_failures(list, sizeof list), few = henge_tl_tool_failures(little, sizeof little);
    const char *second = strstr(list, "  tl-segv  exit 133\nterminated: the tool hit a trap");
    const int ok = rc == 133 && n == 20 && second && second - list < 24 && strstr(list, "exit 139\nterminated: the program ran out of stack") &&
                   strstr(list, "exit 134\nterminated: an exception was not caught: from the main queue\n") &&
                   !strstr(list, "from noexcept") && few >= 1 && few < n && little[strlen(little) - 1] == '\n';
    fprintf(stderr, "%s failures kept: %d (trap %d)\n", ok ? "ok  " : "FAIL", n, rc);
    if (!ok) failures++, fprintf(stderr, "%s\n", list);
}
static atomic_int main_alive;
static void *tests(void *x) {
    (void)x;
    run("none", 0, "end");
    for (int i = 0; i < 180; i++) /* its memory is used again: 180 copies would not fit the region */
        run("main", 134, "not caught: from main");
    run("noexcept", 134, "not caught");
    run("odd", 134, "of type Odd");
    run("objc", 134, "HengeName: the reason");
    run("objc", 134, "raised at: CoreFoundation");
    run("objc", 134, " tl-throw+0x");
    run("objcthread", 134, "ended on another thread");
    run("objcall", 0, "got all\nend");
    run("objcthreadall", 0, "got all\nend");
    run("rethrow", 134, "HengeName: the reason");
    run("thread", 134, "not caught: from a thread");
    run("queue", 134, "not caught: from the main queue");
    dispatch_async(dispatch_get_main_queue(), ^{ atomic_store(&main_alive, 1); });
    for (int i = 0; i < 30 && !atomic_load(&main_alive); i++) usleep(100000);
    if (!atomic_load(&main_alive)) failures++, fprintf(stderr, "FAIL the main thread does not go on\n");
    henge_tl_tool_away(1);
    run("main", 134, "in the background");
    henge_tl_tool_away(0);
    fault(NULL, 139, "memory it does not have (address 0x0)");
    fault(NULL, 139, "memory it does not have (address 0x0)");
    fault("bus", 138, "a bus error");
    fault("thread", 139, "memory it does not have");
    fault(NULL, 139, "memory it does not have");
    fault("deep", 139, "ran out of stack");
    fault("deep", 139, "ran out of stack");
    fault("deepthread", 139, "ran out of stack");
    fault("queue", 139, "memory it does not have");
    {
        const char *argv[] = {args[3], "blocks", NULL}, *env[] = {NULL};
        const int rc = henge_tl_tool_run(args[3], 2, argv, env, "/private/tmp", output, NULL);
        if (rc) failures++, fprintf(stderr, "FAIL blocks: %d\n", rc);
    }
    ports_left();
    quiet();
    run("none", 0, "end");
    region();
    trap();
    /* Busy during a run, not after: also not for the copy the fault on another thread left stuck. */
    if (!atomic_load(&busy_seen) || henge_tl_tool_busy()) failures++, fprintf(stderr, "FAIL busy: during %d, after %d\n", atomic_load(&busy_seen), henge_tl_tool_busy());
    else fprintf(stderr, "ok   busy\n");
    /* An app's program keeps its memory: it is not loaded over. */
    const char *env[] = {NULL};
    for (int i = 0; i < 3; i++) { /* each run in the place of the one before: its categories' methods are the newest's */
        nsaid = 0, said[0] = 0;
        int rc = henge_tl_program_run(args[2], args[2], "_category_main", env, output, NULL);
        int ok = rc == 0 && strstr(said, "category 47\n");
        fprintf(stderr, "%s category: %d %s\n", ok ? "ok  " : "FAIL", rc, said);
        failures += !ok;
    }
    nsaid = 0;
    int rc = henge_tl_program_run(args[2], args[2], NULL, env, output, NULL), again = henge_tl_program_run(args[2], args[2], NULL, env, output, NULL);
    if (rc != 134 || again != -1) failures++, fprintf(stderr, "FAIL program %d, again %d: %s\n", rc, again, said);
    run("none", 0, "end");
    fprintf(stderr, "tl throw: %d failures\n", failures);
    fflush(stderr);
    _exit(failures != 0);
}
int main(int argc, char **argv) {
    if (argc < 4) return 2;
    args = argv;
    setenv("HV_JIT_SPLIT", "1", 1); /* the iOS shape */
    if (hv_jit_region_open(&jit, (size_t)1200 << 20)) { fprintf(stderr, "no JIT region\n"); return 2; }
    mapping = (HengeDualMapping){.rx_addr = (uint8_t *)jit.base, .rw_addr = (uint8_t *)jit.base + jit.rw_diff, .size = jit.capacity * 4};
    char err[512] = "";
    const char *a[] = {NULL};
    if (henge_tl_term_start(argv[1], a, a, NULL, 80, 40, drawn, open_url, ended, err, sizeof err)) { fprintf(stderr, "%s\n", err); return 1; }
    sleep(1);
    pthread_t t;
    pthread_create(&t, NULL, tests, NULL);
    CFRunLoopRun();
}
