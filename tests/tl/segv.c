/* A tool that reads or writes memory it does not have: it ends, the app does not (test_tl_throw). Also a phone test:
   build it in the terminal and run it a few times. segv [thread | bus | deep | deepthread | queue | blocks | quiet | trap] */
#include <dispatch/dispatch.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static void *bad(void *x) {
    volatile int *p = x;
    return (void *)(long)*p;
}
/* Recursion without end: each call keeps a page of the stack. */
__attribute__((noinline, optnone)) static int deeper(int n) {
    volatile char page[4096];
    page[0] = (char)n;
    return deeper(n + 1) + page[0];
}
static void *deep(void *x) { return (void *)(long)deeper((int)(long)x); }
int main(int argc, char **argv) {
    puts("start");
    fflush(stdout);
    if (argc > 1 && !strcmp(argv[1], "bus")) {
        char *volatile fixed = "read only";
        *(volatile char *)fixed = 0;
    } else if (argc > 1 && !strcmp(argv[1], "thread")) {
        pthread_t t;
        pthread_create(&t, NULL, bad, NULL);
        for (;;) pause();
    } else if (argc > 1 && !strcmp(argv[1], "deep")) {
        deep(NULL);
    } else if (argc > 1 && !strcmp(argv[1], "deepthread")) {
        pthread_t t;
        pthread_create(&t, NULL, deep, NULL);
        for (;;) pause();
    } else if (argc > 1 && (!strcmp(argv[1], "queue") || !strcmp(argv[1], "blocks"))) {
        /* On the system's threads: "queue" faults there, "blocks" only passes through. */
        const int fault = !strcmp(argv[1], "queue");
        dispatch_group_t g = dispatch_group_create();
        for (int i = 0; i < 32; i++)
            dispatch_group_async(g, dispatch_get_global_queue(0, 0), ^{
                usleep(5000);
                if (fault && !i) bad(NULL);
            });
        if (fault)
            for (;;) pause();
        dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
    } else if (argc > 1 && !strcmp(argv[1], "quiet")) {
        sleep(4); /* at work, saying nothing */
        puts("end");
    } else if (argc > 1 && !strcmp(argv[1], "trap")) {
        __builtin_trap();
    } else bad(NULL);
    return 0;
}
