#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define SRC "/tmp/snapfifo"
static const char *PATHS[3] = { "/tmp/snapfifo44", "/tmp/snapfifo48", "/tmp/snapfifo96" };
static const int RATES[3] = { 44100, 48000, 96000 };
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
    return s ? strtol(s + 1, NULL, 10) : -1;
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
    return open(path, O_WRONLY | O_NONBLOCK);
}

static void switch_stream(int rate)
{
    char cmd[256];
    snprintf(cmd, sizeof(cmd), "/usr/bin/snap-stream-switch.sh %d >/dev/null 2>&1 &", rate);
    system(cmd);
}

static void write_pcm(int fd, const unsigned char *buf, size_t len)
{
    size_t off = 0;
    while (off < len && running) {
        ssize_t w = write(fd, buf + off, len - off);
        if (w > 0) { off += w; continue; }
        if (w < 0 && (errno == EAGAIN || errno == EINTR)) { usleep(1000); continue; }
        break;
    }
}

int main(void)
{
    signal(SIGTERM, on_term);
    signal(SIGINT, on_term);

    int src = open(SRC, O_RDONLY);
    if (src < 0) { perror("open " SRC); return 1; }

    int tfd[3] = { -1, -1, -1 };
    int active = -1;
    int rate = 0;
    long item = -1;
    time_t next_query = 0;
    struct timespec next_sil[3];
    unsigned char *sil[3] = { NULL, NULL, NULL };
    struct timespec now;
    int i;

    clock_gettime(CLOCK_MONOTONIC, &now);
    for (i = 0; i < 3; i++) {
        tfd[i] = open_target(PATHS[i]);
        sil[i] = calloc(1, RATES[i] / 50 * 4); /* 20 ms, 16-bit stereo */
        next_sil[i] = now;
    }
    unsigned char buf[8192];

    while (running) {
        struct pollfd pfd = { .fd = src, .events = POLLIN };
        int pr = poll(&pfd, 1, 20);
        if (pr < 0 && errno != EINTR) break;

        if (pr > 0) {
            ssize_t n = read(src, buf, sizeof(buf));
            if (n <= 0) {
                close(src);
                usleep(100000);
                src = open(SRC, O_RDONLY);
            } else {
                if (time(NULL) >= next_query) {
                    next_query = time(NULL) + 1;
                    long id = get_item_id();
                    if (id > 0 && id != item) {
                        int r = get_samplerate(id);
                        if (r > 0 && r != rate) {
                            rate = r;
                            active = (rate == 44100) ? 0 : (rate == 96000) ? 2 : 1;
                            switch_stream(rate);
                        }
                        item = id;
                    }
                }
                if (active >= 0) {
                    if (tfd[active] < 0) tfd[active] = open_target(PATHS[active]);
                    if (tfd[active] >= 0) write_pcm(tfd[active], buf, n);
                }
            }
        }

        clock_gettime(CLOCK_MONOTONIC, &now);
        for (i = 0; i < 3; i++) {
            if (i == active) continue;
            if (tfd[i] < 0) tfd[i] = open_target(PATHS[i]);
            if (tfd[i] < 0) continue;
            if (now.tv_sec > next_sil[i].tv_sec ||
                (now.tv_sec == next_sil[i].tv_sec && now.tv_nsec >= next_sil[i].tv_nsec)) {
                write_pcm(tfd[i], sil[i], RATES[i] / 50 * 4);
                next_sil[i] = now;
                next_sil[i].tv_nsec += 20000000;
                if (next_sil[i].tv_nsec >= 1000000000) {
                    next_sil[i].tv_nsec -= 1000000000;
                    next_sil[i].tv_sec++;
                }
            }
        }
    }

    for (i = 0; i < 3; i++) {
        if (tfd[i] >= 0) close(tfd[i]);
        free(sil[i]);
    }
    close(src);
    return 0;
}
