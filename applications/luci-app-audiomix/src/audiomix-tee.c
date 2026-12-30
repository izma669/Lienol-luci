#define _GNU_SOURCE
#include <alsa/asoundlib.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <syslog.h>
#include <time.h>
#include <unistd.h>

#define RING_SLOTS 16

static volatile sig_atomic_t g_stop = 0;

static void on_signal(int sig) {
    (void)sig;
    g_stop = 1;
}

typedef struct {
    const char *capture_dev;
    const char *fifo_path;
    const char *usb_card_pref;
    unsigned int rate;
    unsigned int channels;
    snd_pcm_format_t format;
    snd_pcm_uframes_t period_frames;
    size_t frame_bytes;
    size_t period_bytes;
    int disable_usb;
    int disable_fifo;
    int silence_gate_sec;
} config_t;

typedef struct {
    uint8_t *buf;
    size_t slot_bytes;
    int head;
    int tail;
    int count;
    int active;
    pthread_mutex_t mu;
    pthread_cond_t cv;
} ring_t;

static ring_t g_ring;
static config_t g_cfg;

static void ring_init(ring_t *r, size_t slot_bytes) {
    memset(r, 0, sizeof(*r));
    r->slot_bytes = slot_bytes;
    r->buf = (uint8_t *)calloc(RING_SLOTS, slot_bytes);
    pthread_mutex_init(&r->mu, NULL);
    pthread_cond_init(&r->cv, NULL);
}

static void ring_push(ring_t *r, const uint8_t *data, int active) {
    pthread_mutex_lock(&r->mu);
    r->active = active;
    if (r->count == RING_SLOTS) {
        /* Drop oldest slot so capture/FIFO never blocks */
        r->tail = (r->tail + 1) % RING_SLOTS;
        r->count--;
    }
    memcpy(r->buf + (size_t)r->head * r->slot_bytes, data, r->slot_bytes);
    r->head = (r->head + 1) % RING_SLOTS;
    r->count++;
    pthread_cond_signal(&r->cv);
    pthread_mutex_unlock(&r->mu);
}

static void ring_clear(ring_t *r) {
    pthread_mutex_lock(&r->mu);
    r->head = 0;
    r->tail = 0;
    r->count = 0;
    pthread_mutex_unlock(&r->mu);
}

static int ring_pop(ring_t *r, uint8_t *out, int max_keep_slots) {
    struct timespec ts;
    pthread_mutex_lock(&r->mu);
    while (r->count == 0 && !g_stop) {
        clock_gettime(CLOCK_REALTIME, &ts);
        ts.tv_nsec += 100 * 1000000L; /* 100ms */
        if (ts.tv_nsec >= 1000000000L) {
            ts.tv_sec += 1;
            ts.tv_nsec -= 1000000000L;
        }
        int rc = pthread_cond_timedwait(&r->cv, &r->mu, &ts);
        if (rc == ETIMEDOUT) {
            pthread_mutex_unlock(&r->mu);
            return 0;
        }
    }
    if (g_stop || r->count == 0) {
        pthread_mutex_unlock(&r->mu);
        return -1;
    }
    /* Drift control: if USB fell behind, trim excess queued periods */
    while (r->count > max_keep_slots) {
        r->tail = (r->tail + 1) % RING_SLOTS;
        r->count--;
    }
    memcpy(out, r->buf + (size_t)r->tail * r->slot_bytes, r->slot_bytes);
    r->tail = (r->tail + 1) % RING_SLOTS;
    r->count--;
    pthread_mutex_unlock(&r->mu);
    return 1;
}

static int is_all_zero(const uint8_t *p, size_t len) {
    const uint64_t *p64 = (const uint64_t *)p;
    size_t n64 = len / 8;
    for (size_t i = 0; i < n64; i++) {
        if (p64[i] != 0) return 0;
    }
    for (size_t i = n64 * 8; i < len; i++) {
        if (p[i] != 0) return 0;
    }
    return 1;
}

static int parse_format(const char *s, snd_pcm_format_t *out, size_t *sample_bytes) {
    if (strcasecmp(s, "S16_LE") == 0) {
        *out = SND_PCM_FORMAT_S16_LE;
        *sample_bytes = 2;
        return 0;
    }
    if (strcasecmp(s, "S24_LE") == 0) {
        *out = SND_PCM_FORMAT_S24_LE;
        *sample_bytes = 4;
        return 0;
    }
    if (strcasecmp(s, "S24_3LE") == 0) {
        *out = SND_PCM_FORMAT_S24_3LE;
        *sample_bytes = 3;
        return 0;
    }
    if (strcasecmp(s, "S32_LE") == 0) {
        *out = SND_PCM_FORMAT_S32_LE;
        *sample_bytes = 4;
        return 0;
    }
    return -1;
}

static int open_alsa_pcm(snd_pcm_t **handle_out, const char *dev, snd_pcm_stream_t stream,
                         unsigned int rate, snd_pcm_format_t fmt, unsigned int ch,
                         snd_pcm_uframes_t period_frames, unsigned int periods) {
    snd_pcm_t *pcm = NULL;
    snd_pcm_hw_params_t *hw = NULL;
    int err;

    err = snd_pcm_open(&pcm, dev, stream, 0);
    if (err < 0) return err;

    snd_pcm_hw_params_alloca(&hw);
    err = snd_pcm_hw_params_any(pcm, hw);
    if (err < 0) goto fail;
    err = snd_pcm_hw_params_set_access(pcm, hw, SND_PCM_ACCESS_RW_INTERLEAVED);
    if (err < 0) goto fail;
    err = snd_pcm_hw_params_set_format(pcm, hw, fmt);
    if (err < 0) goto fail;
    err = snd_pcm_hw_params_set_channels(pcm, hw, ch);
    if (err < 0) goto fail;

    unsigned int req_rate = rate;
    err = snd_pcm_hw_params_set_rate_near(pcm, hw, &req_rate, 0);
    if (err < 0) goto fail;
    if (req_rate != rate) {
        syslog(LOG_WARNING, "%s: rate mismatch got %u want %u", dev, req_rate, rate);
        err = -EINVAL;
        goto fail;
    }

    snd_pcm_uframes_t psize = period_frames;
    err = snd_pcm_hw_params_set_period_size_near(pcm, hw, &psize, 0);
    if (err < 0) goto fail;

    snd_pcm_uframes_t bsize = psize * periods;
    err = snd_pcm_hw_params_set_buffer_size_near(pcm, hw, &bsize);
    if (err < 0) goto fail;

    err = snd_pcm_hw_params(pcm, hw);
    if (err < 0) goto fail;

    err = snd_pcm_prepare(pcm);
    if (err < 0) goto fail;

    *handle_out = pcm;
    return 0;

fail:
    if (pcm) snd_pcm_close(pcm);
    return err;
}

/* Scan /proc/asound/cards and pick a physical non-Loopback card number & name */
static int find_usb_card(const char *pref, int *card_num_out, char *card_name_out, size_t name_sz) {
    FILE *fp = fopen("/proc/asound/cards", "r");
    if (!fp) return -1;

    int first_num = -1;
    char first_name[64] = {0};
    int pref_num = -1;
    char pref_name[64] = {0};

    char line[256];
    while (fgets(line, sizeof(line), fp)) {
        int num = -1;
        char *lb = strchr(line, '[');
        char *rb = lb ? strchr(lb, ']') : NULL;
        if (!lb || !rb) continue;
        if (sscanf(line, " %d", &num) != 1 || num < 0) continue;

        char name[64];
        size_t nlen = (size_t)(rb - (lb + 1));
        if (nlen >= sizeof(name)) nlen = sizeof(name) - 1;
        memcpy(name, lb + 1, nlen);
        name[nlen] = '\0';
        while (nlen > 0 && isspace((unsigned char)name[nlen - 1])) name[--nlen] = '\0';

        if (strcasecmp(name, "Loopback") == 0) continue;

        /* Verify playback PCM exists for this card */
        char pcm_path[128];
        snprintf(pcm_path, sizeof(pcm_path), "/proc/asound/card%d/pcm0p", num);
        struct stat st;
        if (stat(pcm_path, &st) != 0) continue;

        if (first_num < 0) {
            first_num = num;
            snprintf(first_name, sizeof(first_name), "%s", name);
        }
        if (pref && pref[0] && strcasecmp(pref, "auto") != 0 && strcasecmp(name, pref) == 0) {
            pref_num = num;
            snprintf(pref_name, sizeof(pref_name), "%s", name);
        }
    }
    fclose(fp);

    if (pref_num >= 0) {
        *card_num_out = pref_num;
        snprintf(card_name_out, name_sz, "%s", pref_name);
        return 0;
    }
    if (first_num >= 0) {
        *card_num_out = first_num;
        snprintf(card_name_out, name_sz, "%s", first_name);
        return 0;
    }
    return -1;
}

static void *usb_playback_thread(void *arg) {
    (void)arg;
    uint8_t *buf = (uint8_t *)calloc(1, g_cfg.period_bytes);
    snd_pcm_t *usb = NULL;
    int cur_card = -1;
    char cur_name[64] = {0};
    int logged_waiting = 0;

    while (!g_stop) {
        if (!usb) {
            int card_num = -1;
            char card_name[64] = {0};
            if (find_usb_card(g_cfg.usb_card_pref, &card_num, card_name, sizeof(card_name)) == 0) {
                char dev[64];
                /* Direct hw: first -> 0 resampling! */
                snprintf(dev, sizeof(dev), "hw:%d,0", card_num);
                int err = open_alsa_pcm(&usb, dev, SND_PCM_STREAM_PLAYBACK,
                                        g_cfg.rate, g_cfg.format, g_cfg.channels,
                                        g_cfg.period_frames, 6);
                if (err < 0) {
                    /* Fallback to plughw ONLY if the plugged USB DAC doesn't natively support the configured format/rate */
                    snprintf(dev, sizeof(dev), "plughw:%d,0", card_num);
                    err = open_alsa_pcm(&usb, dev, SND_PCM_STREAM_PLAYBACK,
                                        g_cfg.rate, g_cfg.format, g_cfg.channels,
                                        g_cfg.period_frames, 6);
                }
                if (err == 0) {
                    cur_card = card_num;
                    snprintf(cur_name, sizeof(cur_name), "%s", card_name);
                    logged_waiting = 0;
                    ring_clear(&g_ring);
                    syslog(LOG_INFO, "USB output connected: %s [%s] (%u Hz)", dev, cur_name, g_cfg.rate);
                } else {
                    if (!logged_waiting) {
                        syslog(LOG_WARNING, "USB card%d [%s] open failed (%s), retrying...",
                               card_num, card_name, snd_strerror(err));
                        logged_waiting = 1;
                    }
                    sleep(1);
                    continue;
                }
            } else {
                if (!logged_waiting) {
                    syslog(LOG_INFO, "No physical USB soundcard present, FIFO continues; waiting for USB card...");
                    logged_waiting = 1;
                }
                ring_clear(&g_ring);
                sleep(1);
                continue;
            }
        }

        int rc = ring_pop(&g_ring, buf, 4);
        if (rc < 0) break;
        if (rc == 0) {
            /* Timeout waiting for capture: check if USB card still exists */
            char pcm_path[128];
            snprintf(pcm_path, sizeof(pcm_path), "/proc/asound/card%d/pcm0p", cur_card);
            struct stat st;
            if (stat(pcm_path, &st) != 0) {
                syslog(LOG_INFO, "USB card%d [%s] unplugged (idle), closing handle", cur_card, cur_name);
                snd_pcm_close(usb);
                usb = NULL;
                cur_card = -1;
            }
            continue;
        }

        snd_pcm_uframes_t left = g_cfg.period_frames;
        const uint8_t *p = buf;
        int fatal = 0;
        while (left > 0 && !g_stop) {
            snd_pcm_sframes_t w = snd_pcm_writei(usb, p, left);
            if (w > 0) {
                left -= (snd_pcm_uframes_t)w;
                p += (size_t)w * g_cfg.frame_bytes;
            } else if (w == -EPIPE) {
                if (snd_pcm_prepare(usb) < 0) {
                    fatal = 1;
                    break;
                }
            } else if (w == -ESTRPIPE) {
                while ((w = snd_pcm_resume(usb)) == -EAGAIN && !g_stop) usleep(20000);
                if (w < 0 && snd_pcm_prepare(usb) < 0) {
                    fatal = 1;
                    break;
                }
            } else if (w == -EINTR) {
                continue;
            } else {
                syslog(LOG_WARNING, "USB card%d [%s] write error: %s (disconnecting cleanly)",
                       cur_card, cur_name, snd_strerror((int)w));
                fatal = 1;
                break;
            }
        }

        if (fatal) {
            snd_pcm_close(usb);
            usb = NULL;
            cur_card = -1;
            logged_waiting = 0;
            ring_clear(&g_ring);
            usleep(300000);
        }
    }

    if (usb) {
        snd_pcm_drop(usb);
        snd_pcm_close(usb);
    }
    free(buf);
    return NULL;
}

static int ensure_fifo_open(int *fd, const char *path, time_t *last_try) {
    if (*fd >= 0) return 0;
    time_t now = time(NULL);
    if (now - *last_try < 1) return -1;
    *last_try = now;

    struct stat st;
    if (stat(path, &st) != 0) {
        mkfifo(path, 0666);
        chmod(path, 0666);
    }
    int f = open(path, O_WRONLY | O_NONBLOCK);
    if (f >= 0) {
        *fd = f;
        syslog(LOG_INFO, "FIFO opened: %s", path);
        return 0;
    }
    return -1;
}

static void write_fifo_nonblock(int *fd, const uint8_t *data, size_t len) {
    if (*fd < 0) return;
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(*fd, data + off, len - off);
        if (w > 0) {
            off += (size_t)w;
        } else if (w < 0 && errno == EINTR) {
            continue;
        } else if (w < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            /* Reader stalled/full -> drop frame so Loopback capture never blocks */
            break;
        } else {
            syslog(LOG_WARNING, "FIFO write closed/error (%s), will reopen", strerror(errno));
            close(*fd);
            *fd = -1;
            break;
        }
    }
}

int main(int argc, char **argv) {
    memset(&g_cfg, 0, sizeof(g_cfg));
    g_cfg.capture_dev = "hw:Loopback,1,0";
    g_cfg.fifo_path = "/tmp/snapfifo";
    g_cfg.usb_card_pref = "auto";
    g_cfg.rate = 44100;
    g_cfg.channels = 2;
    g_cfg.format = SND_PCM_FORMAT_S16_LE;
    g_cfg.period_frames = 1024;
    g_cfg.silence_gate_sec = 3;
    size_t sample_bytes = 2;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--capture") == 0 && i + 1 < argc) g_cfg.capture_dev = argv[++i];
        else if (strcmp(argv[i], "--fifo") == 0 && i + 1 < argc) g_cfg.fifo_path = argv[++i];
        else if (strcmp(argv[i], "--usb-card") == 0 && i + 1 < argc) g_cfg.usb_card_pref = argv[++i];
        else if (strcmp(argv[i], "--rate") == 0 && i + 1 < argc) g_cfg.rate = (unsigned int)atoi(argv[++i]);
        else if (strcmp(argv[i], "--channels") == 0 && i + 1 < argc) g_cfg.channels = (unsigned int)atoi(argv[++i]);
        else if (strcmp(argv[i], "--period") == 0 && i + 1 < argc) g_cfg.period_frames = (snd_pcm_uframes_t)atoi(argv[++i]);
        else if (strcmp(argv[i], "--silence-gate") == 0 && i + 1 < argc) g_cfg.silence_gate_sec = atoi(argv[++i]);
        else if (strcmp(argv[i], "--no-usb") == 0) g_cfg.disable_usb = 1;
        else if (strcmp(argv[i], "--no-fifo") == 0) g_cfg.disable_fifo = 1;
        else if (strcmp(argv[i], "--format") == 0 && i + 1 < argc) {
            if (parse_format(argv[++i], &g_cfg.format, &sample_bytes) != 0) {
                fprintf(stderr, "Unsupported format: %s\n", argv[i]);
                return 2;
            }
        }
    }

    g_cfg.frame_bytes = sample_bytes * g_cfg.channels;
    g_cfg.period_bytes = g_cfg.frame_bytes * g_cfg.period_frames;

    openlog("audiomix-tee", LOG_PID, LOG_DAEMON);
    signal(SIGPIPE, SIG_IGN);
    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);

    ring_init(&g_ring, g_cfg.period_bytes);

    pthread_t usb_tid;
    int usb_thread_started = 0;
    if (!g_cfg.disable_usb) {
        if (pthread_create(&usb_tid, NULL, usb_playback_thread, NULL) == 0) {
            usb_thread_started = 1;
        }
    }

    uint8_t *buf = (uint8_t *)calloc(1, g_cfg.period_bytes);
    snd_pcm_t *cap = NULL;
    int fifo_fd = -1;
    time_t last_fifo_try = 0;
    int silent_periods = 0;
    int gate_periods = (g_cfg.silence_gate_sec > 0)
                           ? (int)((g_cfg.rate * (unsigned int)g_cfg.silence_gate_sec) / g_cfg.period_frames)
                           : 0;

    syslog(LOG_INFO, "started: capture=%s rate=%u ch=%u period=%lu fifo=%s usb=%s",
           g_cfg.capture_dev, g_cfg.rate, g_cfg.channels,
           (unsigned long)g_cfg.period_frames,
           g_cfg.disable_fifo ? "off" : g_cfg.fifo_path,
           g_cfg.disable_usb ? "off" : g_cfg.usb_card_pref);

    while (!g_stop) {
        if (!cap) {
            int err = open_alsa_pcm(&cap, g_cfg.capture_dev, SND_PCM_STREAM_CAPTURE,
                                    g_cfg.rate, g_cfg.format, g_cfg.channels,
                                    g_cfg.period_frames, 8);
            if (err < 0) {
                syslog(LOG_WARNING, "capture open %s failed: %s", g_cfg.capture_dev, snd_strerror(err));
                sleep(1);
                continue;
            }
            syslog(LOG_INFO, "capture opened: %s", g_cfg.capture_dev);
        }

        snd_pcm_uframes_t got = 0;
        int cap_err = 0;
        while (got < g_cfg.period_frames && !g_stop) {
            snd_pcm_sframes_t r = snd_pcm_readi(cap, buf + got * g_cfg.frame_bytes, g_cfg.period_frames - got);
            if (r > 0) {
                got += (snd_pcm_uframes_t)r;
            } else if (r == -EPIPE) {
                if (snd_pcm_prepare(cap) < 0) {
                    cap_err = 1;
                    break;
                }
            } else if (r == -ESTRPIPE) {
                while ((r = snd_pcm_resume(cap)) == -EAGAIN && !g_stop) usleep(20000);
                if (r < 0 && snd_pcm_prepare(cap) < 0) {
                    cap_err = 1;
                    break;
                }
            } else if (r == -EINTR) {
                continue;
            } else {
                syslog(LOG_WARNING, "capture read error: %s, reopening", snd_strerror((int)r));
                cap_err = 1;
                break;
            }
        }
        if (g_stop) break;
        if (cap_err) {
            snd_pcm_close(cap);
            cap = NULL;
            usleep(200000);
            continue;
        }

        int zero = is_all_zero(buf, g_cfg.period_bytes);
        if (zero) {
            if (silent_periods < 1000000) silent_periods++;
        } else {
            silent_periods = 0;
        }
        int active = (gate_periods <= 0) || (silent_periods < gate_periods);

        /* Branch 1: Snapcast FIFO (non-blocking, silence-gated after 3s pure digital zero) */
        if (!g_cfg.disable_fifo && active) {
            if (ensure_fifo_open(&fifo_fd, g_cfg.fifo_path, &last_fifo_try) == 0) {
                write_fifo_nonblock(&fifo_fd, buf, g_cfg.period_bytes);
            }
        }

        /* Branch 2: Physical USB soundcard via non-blocking ring buffer */
        if (!g_cfg.disable_usb) {
            ring_push(&g_ring, buf, active);
        }
    }

    pthread_cond_broadcast(&g_ring.cv);
    if (usb_thread_started) pthread_join(usb_tid, NULL);
    if (cap) snd_pcm_close(cap);
    if (fifo_fd >= 0) close(fifo_fd);
    free(buf);
    free(g_ring.buf);
    closelog();
    return 0;
}
