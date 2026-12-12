#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <poll.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <signal.h>
#include <time.h>

#define SRC "/tmp/snapfifo"
#define OUT44 "/tmp/snapfifo44"
#define OUT48 "/tmp/snapfifo48"
#define OUT96 "/tmp/snapfifo96"

static volatile sig_atomic_t running = 1;
static void on_term(int sig) { (void)sig; running = 0; }

static long get_item_id(void)
{
    FILE *p = popen("wget -qO- 'http://127.0.0.1:3689/api/player'", "r");
    if (!p) return -1;
    char buf[8192];
    size_t n = fread(buf, 1, sizeof(buf) - 1, p);
    pclose(p);
    buf[n] = 0;
    char *s = strstr(buf, "\"item_id\":");
    if (!s) s = strstr(buf, "\"item_id\": ");
    if (!s) return -1;
    s = strchr(s, ':');
    if (!s) return -1;
    return strtol(s + 1, NULL, 10);
}

static int get_samplerate(long item)
{
    FILE *p = popen("wget -qO- 'http://127.0.0.1:3689/api/queue'", "r");
    if (!p) return 44100;
    char *buf = NULL;
    size_t cap = 0, len = 0;
    for (;;) {
        if (len + 65536 + 1 > cap) {
            cap = cap ? cap * 2 : 1048576;
            char *nb = realloc(buf, cap);
            if (!nb) { free(buf); pclose(p); return 44100; }
            buf = nb;
        }
        size_t r = fread(buf + len, 1, 65536, p);
        if (!r) break;
        len += r;
        if (len > 8 * 1024 * 1024) break;
    }
    pclose(p);
    if (!buf) return 44100;
    buf[len] = 0;
    char key1[64], key2[64];
    snprintf(key1, sizeof(key1), "\"id\":%ld", item);
    snprintf(key2, sizeof(key2), "\"id\": %ld", item);
    char *s = strstr(buf, key1);
    if (!s) s = strstr(buf, key2);
    long track = 0;
    if (s) {
        char *t = strstr(s, "\"track_id\":");
        if (!t) t = strstr(s, "\"track_id\": ");
        if (t) track = strtol(strchr(t, ':') + 1, NULL, 10);
    }
    free(buf);
    if (track <= 0) return 44100;

    char cmd[256];
    snprintf(cmd, sizeof(cmd), "wget -qO- 'http://127.0.0.1:3689/api/library/tracks/%ld'", track);
    p = popen(cmd, "r");
    if (!p) return 44100;
    char tbuf[16384];
    size_t n = fread(tbuf, 1, sizeof(tbuf) - 1, p);
    pclose(p);
    tbuf[n] = 0;
    char *r = strstr(tbuf, "\"samplerate\":");
    if (!r) r = strstr(tbuf, "\"samplerate\": ");
    int rate = r ? (int)strtol(strchr(r, ':') + 1, NULL, 10) : 0;
    if (rate != 44100 && rate != 48000 && rate != 96000) rate = 44100;
    return rate;
}

static int open_target(const char *path)
{
    if (access(path, F_OK) != 0) mkfifo(path, 0666);
    int fd = open(path, O_WRONLY | O_NONBLOCK);
    return fd;
}

static void switch_stream(int rate)
{
    char cmd[256];
    if (rate == 44100) snprintf(cmd, sizeof(cmd), "/usr/bin/snap-stream-switch.sh 44100 >/dev/null 2>&1 &");
    else if (rate == 48000) snprintf(cmd, sizeof(cmd), "/usr/bin/snap-stream-switch.sh 48000 >/dev/null 2>&1 &");
    else if (rate == 96000) snprintf(cmd, sizeof(cmd), "/usr/bin/snap-stream-switch.sh 96000 >/dev/null 2>&1 &");
    else return;
    system(cmd);
}

int main(void)
{
    signal(SIGTERM, on_term);
    signal(SIGINT, on_term);

    int src = open(SRC, O_RDONLY);
    if (src < 0) { perror("open " SRC); return 1; }

    int target = -1;
    int rate = 0;
    long item = -1;
    char target_path[64] = "";
    unsigned char buf[8192];
    time_t next_query = 0;

    while (running) {
        struct pollfd pfd = { .fd = src, .events = POLLIN };
        int pr = poll(&pfd, 1, 400);
        if (pr < 0 && errno != EINTR) break;
        if (pr > 0) {
            ssize_t n = read(src, buf, sizeof(buf));
            if (n <= 0) {
                close(src);
                usleep(100000);
                src = open(SRC, O_RDONLY);
                continue;
            }

            if (time(NULL) >= next_query) {
                next_query = time(NULL) + 1;
                long id = get_item_id();
                if (id > 0 && id != item) {
                    int r = get_samplerate(id);
                    if (r > 0) {
                        item = id;
                        if (r != rate) {
                            rate = r;
                            const char *path = (rate == 44100) ? OUT44 : (rate == 96000) ? OUT96 : OUT48;
                            if (target >= 0) close(target);
                            target = -1;
                            snprintf(target_path, sizeof(target_path), "%s", path);
                            target = open_target(path);
                            switch_stream(rate);
                        }
                    }
                }
            }

            if (!target_path[0]) continue;
            if (target < 0) {
                target = open_target(target_path);
                if (target < 0) continue;
            }
            ssize_t off = 0;
            while (off < n) {
                ssize_t w = write(target, buf + off, n - off);
                if (w > 0) { off += w; continue; }
                if (w < 0 && (errno == EAGAIN || errno == EINTR)) continue;
                close(target); target = -1;
                break;
            }
        }
    }
    if (target >= 0) close(target);
    close(src);
    return 0;
}
