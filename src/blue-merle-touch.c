/*
 * blue-merle-touch — intercepts long-press on the clock area of the GL-E5800
 * touchscreen and triggers blue-merle sim-swap.
 *
 * The action fires while the finger is still down, after HOLD_MS. It runs
 * `blue-merle sim-swap --confirm`, which shows a cancel screen and calls
 * `blue-merle-touch --wait-tap N` to watch for the cancelling tap.
 *
 * Reads /dev/input/event0 non-exclusively alongside gl_screen.
 * Does NOT grab the device — gl_screen continues to function normally.
 *
 * Clock region (evdev coordinates, confirmed on device):
 *   X: 0–80, Y: 0–30  (screen is 240×320, Y=0=top)
 * Confirmed tap point: X=28, Y=15
 */

#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <syslog.h>
#include <time.h>
#include <unistd.h>
#include <linux/input.h>

#define EVENT_DEVICE   "/dev/input/event0"
#define STAGE_FILE     "/tmp/blue-merle-sim-swap.stage"
#define SIM_SWAP_CMD   "/usr/bin/blue-merle"
#define HOLD_MS        2000   /* hold duration required to trigger (milliseconds) */
#define COOLDOWN_SECS  10

/* Clock region (top-left status bar) — confirmed via live evdev capture, tap at X=28 Y=15 */
#define X_MIN    0
#define X_MAX   80
#define Y_MIN    0
#define Y_MAX   30

static int in_region(int x, int y)
{
    return x >= X_MIN && x <= X_MAX && y >= Y_MIN && y <= Y_MAX;
}

struct touch {
    int x, y;              /* last reported position */
    int armed;             /* a press began in the region and has not fired */
    long long pressed_at;  /* monotonic milliseconds */
};

static long long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

/* Returns 1 for a new press, 0 for any other event. */
static int track(struct touch *t, const struct input_event *ev)
{
    if (ev->type == EV_ABS && ev->code == ABS_MT_POSITION_X) {
        t->x = ev->value;
    } else if (ev->type == EV_ABS && ev->code == ABS_MT_POSITION_Y) {
        t->y = ev->value;
    } else if (ev->type == EV_KEY && ev->code == BTN_TOUCH) {
        t->armed = ev->value == 1 && in_region(t->x, t->y);
        t->pressed_at = now_ms();
        return ev->value == 1;
    }
    return 0;
}

static void trigger_sim_swap(void)
{
    static long long last_trigger = -(long long)COOLDOWN_SECS * 1000;

    if (now_ms() - last_trigger < COOLDOWN_SECS * 1000 ||
        access(STAGE_FILE, F_OK) == 0) {
        syslog(LOG_NOTICE, "long-press ignored: sim-swap busy or cooling down");
        return;
    }
    last_trigger = now_ms();
    syslog(LOG_NOTICE, "clock long-press — asking to confirm sim-swap");

    pid_t pid = fork();
    if (pid == 0) {
        setsid();
        signal(SIGCHLD, SIG_DFL);
        execl(SIM_SWAP_CMD, "blue-merle", "sim-swap", "--confirm", NULL);
        syslog(LOG_ERR, "execl failed");
        _exit(1);
    } else if (pid < 0) {
        syslog(LOG_ERR, "fork failed");
    }
}

static int watch_clock(int fd)
{
    struct touch t = {-1, -1, 0, 0};
    struct pollfd pfd = {fd, POLLIN, 0};
    struct input_event ev;

    for (;;) {
        long long left = t.pressed_at + HOLD_MS - now_ms();
        int ready = poll(&pfd, 1, t.armed ? (left > 0 ? (int)left : 0) : -1);

        if (ready > 0) {
            if (read(fd, &ev, sizeof(ev)) != sizeof(ev))
                return 1;
            track(&t, &ev);
            if (t.armed && !in_region(t.x, t.y))
                t.armed = 0;   /* finger slid off the clock */
        } else if (ready == 0 && t.armed) {
            t.armed = 0;
            trigger_sim_swap();
        } else if (ready < 0) {
            return 1;
        }
    }
}

/* Exit status: 0 = tapped, 1 = no tap in time, 2 = cannot read the screen. */
static int wait_tap(int fd, int seconds)
{
    struct touch t = {-1, -1, 0, 0};
    struct pollfd pfd = {fd, POLLIN, 0};
    struct input_event ev;
    long long end = now_ms() + (long long)seconds * 1000;

    for (long long left = end - now_ms(); left > 0; left = end - now_ms()) {
        int ready = poll(&pfd, 1, (int)left);
        if (ready < 0)
            return 2;
        if (ready == 0)
            continue;
        if (read(fd, &ev, sizeof(ev)) != sizeof(ev))
            return 2;
        if (track(&t, &ev))
            return 0;
    }
    return 1;
}

int main(int argc, char **argv)
{
    openlog("blue-merle-touch", LOG_PID, LOG_DAEMON);
    /* "No Logs" setting: emergencies only, which this daemon never sends. */
    if (getenv("BLUE_MERLE_QUIET"))
        setlogmask(LOG_UPTO(LOG_EMERG));

    int fd = open(EVENT_DEVICE, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        syslog(LOG_ERR, "cannot open %s: check /proc/gl-hw-info/screen", EVENT_DEVICE);
        return 2;
    }

    if (argc == 3 && strcmp(argv[1], "--wait-tap") == 0)
        return wait_tap(fd, atoi(argv[2]));

    /* Ignore SIGCHLD so forked children are reaped automatically */
    signal(SIGCHLD, SIG_IGN);
    syslog(LOG_INFO, "watching %s — clock region X:%d-%d Y:%d-%d",
           EVENT_DEVICE, X_MIN, X_MAX, Y_MIN, Y_MAX);

    int status = watch_clock(fd);
    syslog(LOG_WARNING, "read loop ended — %s closed or error", EVENT_DEVICE);
    close(fd);
    return status;
}
