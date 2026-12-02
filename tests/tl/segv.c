/* A tool that reads or writes memory it does not have: it ends, the app does not (test_tl_throw). Also a phone test:
   build it in the terminal and run it a few times. segv [thread | bus] */
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static void *bad(void *x) {
    volatile int *p = x;
    return (void *)(long)*p;
}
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
    } else bad(NULL);
    return 0;
}
