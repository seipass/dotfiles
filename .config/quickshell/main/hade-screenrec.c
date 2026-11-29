#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/timerfd.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>

#include "ext-image-capture-source-v1-client-protocol.h"
#include "ext-image-copy-capture-v1-client-protocol.h"
#include "xdg-output-unstable-v1-client-protocol.h"

#define MAX_OUTPUTS 16

typedef struct {
    uint32_t name;
    struct wl_output *wl_out;
    struct zxdg_output_v1 *xdg_out;
    char out_name[64];
    int32_t logical_x, logical_y;
    int32_t logical_w, logical_h;
    int32_t mode_w, mode_h;
    bool has_logical_pos;
    bool has_logical_size;
} OutputInfo;

typedef struct {
    int fd;
    size_t size;
    uint8_t *data;
    struct wl_shm_pool *pool;
    struct wl_buffer *buffer;
} ShmSlot;

static volatile sig_atomic_t g_stop = 0;

static void handle_sig(int sig) {
    (void)sig;
    g_stop = 1;
}

typedef struct {
    struct wl_display *display;
    struct wl_registry *registry;
    struct wl_shm *shm;
    struct zxdg_output_manager_v1 *xdg_out_mgr;
    struct ext_output_image_capture_source_manager_v1 *out_src_mgr;
    struct ext_image_copy_capture_manager_v1 *cap_mgr;

    OutputInfo outputs[MAX_OUTPUTS];
    int num_outputs;

    uint32_t cap_w, cap_h;
    uint32_t selected_fmt;
    bool has_size;
    bool constraints_done;
    bool session_stopped;

    bool frame_done;
    bool frame_ok;
    bool frame_need_realloc;
    bool frame_pending;

    int active_slot;
    int ready_slot;
    bool have_frame;
    ShmSlot slots[2];
    uint8_t *row_buf;
    size_t row_buf_cap;
} AppState;

static void xdg_out_pos(void *data, struct zxdg_output_v1 *xo, int32_t x, int32_t y) {
    (void)xo;
    OutputInfo *o = data;
    o->logical_x = x;
    o->logical_y = y;
    o->has_logical_pos = true;
}
static void xdg_out_size(void *data, struct zxdg_output_v1 *xo, int32_t w, int32_t h) {
    (void)xo;
    OutputInfo *o = data;
    o->logical_w = w;
    o->logical_h = h;
    o->has_logical_size = true;
}
static void xdg_out_done(void *data, struct zxdg_output_v1 *xo) { (void)data; (void)xo; }
static void xdg_out_name(void *data, struct zxdg_output_v1 *xo, const char *name) {
    (void)xo;
    OutputInfo *o = data;
    snprintf(o->out_name, sizeof(o->out_name), "%s", name ? name : "");
}
static void xdg_out_desc(void *data, struct zxdg_output_v1 *xo, const char *desc) { (void)data; (void)xo; (void)desc; }

static const struct zxdg_output_v1_listener xdg_out_listener = {
    .logical_position = xdg_out_pos,
    .logical_size = xdg_out_size,
    .done = xdg_out_done,
    .name = xdg_out_name,
    .description = xdg_out_desc,
};

static void wl_out_geometry(void *data, struct wl_output *wo, int32_t x, int32_t y, int32_t pw, int32_t ph,
                            int32_t sub, const char *make, const char *model, int32_t tf) {
    (void)wo; (void)pw; (void)ph; (void)sub; (void)make; (void)model; (void)tf;
    OutputInfo *o = data;
    if (!o->has_logical_pos) { o->logical_x = x; o->logical_y = y; }
}
static void wl_out_mode(void *data, struct wl_output *wo, uint32_t flags, int32_t w, int32_t h, int32_t refresh) {
    (void)wo; (void)refresh;
    OutputInfo *o = data;
    if (flags & WL_OUTPUT_MODE_CURRENT) {
        o->mode_w = w;
        o->mode_h = h;
        if (!o->has_logical_size) { o->logical_w = w; o->logical_h = h; }
    }
}
static void wl_out_done(void *data, struct wl_output *wo) { (void)data; (void)wo; }
static void wl_out_scale(void *data, struct wl_output *wo, int32_t f) { (void)data; (void)wo; (void)f; }
static void wl_out_name(void *data, struct wl_output *wo, const char *name) {
    (void)wo;
    OutputInfo *o = data;
    if (!o->out_name[0] && name) snprintf(o->out_name, sizeof(o->out_name), "%s", name);
}
static void wl_out_desc(void *data, struct wl_output *wo, const char *d) { (void)data; (void)wo; (void)d; }

static const struct wl_output_listener wl_out_listener = {
    .geometry = wl_out_geometry,
    .mode = wl_out_mode,
    .done = wl_out_done,
    .scale = wl_out_scale,
    .name = wl_out_name,
    .description = wl_out_desc,
};

static void registry_global(void *data, struct wl_registry *reg, uint32_t name, const char *iface, uint32_t ver) {
    AppState *st = data;
    if (strcmp(iface, wl_shm_interface.name) == 0) {
        st->shm = wl_registry_bind(reg, name, &wl_shm_interface, 1);
    } else if (strcmp(iface, zxdg_output_manager_v1_interface.name) == 0) {
        uint32_t v = ver < 3 ? ver : 3;
        st->xdg_out_mgr = wl_registry_bind(reg, name, &zxdg_output_manager_v1_interface, v);
    } else if (strcmp(iface, ext_output_image_capture_source_manager_v1_interface.name) == 0) {
        st->out_src_mgr = wl_registry_bind(reg, name, &ext_output_image_capture_source_manager_v1_interface, 1);
    } else if (strcmp(iface, ext_image_copy_capture_manager_v1_interface.name) == 0) {
        st->cap_mgr = wl_registry_bind(reg, name, &ext_image_copy_capture_manager_v1_interface, 1);
    } else if (strcmp(iface, wl_output_interface.name) == 0 && st->num_outputs < MAX_OUTPUTS) {
        uint32_t v = ver < 4 ? ver : 4;
        OutputInfo *o = &st->outputs[st->num_outputs++];
        memset(o, 0, sizeof(*o));
        o->name = name;
        o->wl_out = wl_registry_bind(reg, name, &wl_output_interface, v);
        wl_output_add_listener(o->wl_out, &wl_out_listener, o);
    }
}
static void registry_remove(void *data, struct wl_registry *reg, uint32_t name) { (void)data; (void)reg; (void)name; }
static const struct wl_registry_listener reg_listener = { .global = registry_global, .global_remove = registry_remove };

static int fmt_priority(uint32_t fmt) {
    switch (fmt) {
    case WL_SHM_FORMAT_XRGB8888: return 100;
    case WL_SHM_FORMAT_ARGB8888: return 95;
    case WL_SHM_FORMAT_XBGR8888: return 90;
    case WL_SHM_FORMAT_ABGR8888: return 85;
    case WL_SHM_FORMAT_XRGB2101010: return 60;
    case WL_SHM_FORMAT_ARGB2101010: return 55;
    case WL_SHM_FORMAT_XBGR2101010: return 50;
    case WL_SHM_FORMAT_ABGR2101010: return 45;
    default: return 0;
    }
}

static void sess_buffer_size(void *data, struct ext_image_copy_capture_session_v1 *s, uint32_t w, uint32_t h) {
    (void)s;
    AppState *st = data;
    st->cap_w = w;
    st->cap_h = h;
    st->has_size = true;
}
static void sess_shm_format(void *data, struct ext_image_copy_capture_session_v1 *s, uint32_t fmt) {
    (void)s;
    AppState *st = data;
    if (fmt_priority(fmt) > fmt_priority(st->selected_fmt))
        st->selected_fmt = fmt;
}
static void sess_dmabuf_dev(void *data, struct ext_image_copy_capture_session_v1 *s, struct wl_array *dev) { (void)data; (void)s; (void)dev; }
static void sess_dmabuf_fmt(void *data, struct ext_image_copy_capture_session_v1 *s, uint32_t f, struct wl_array *m) { (void)data; (void)s; (void)f; (void)m; }
static void sess_done(void *data, struct ext_image_copy_capture_session_v1 *s) {
    (void)s;
    ((AppState *)data)->constraints_done = true;
}
static void sess_stopped(void *data, struct ext_image_copy_capture_session_v1 *s) {
    (void)s;
    ((AppState *)data)->session_stopped = true;
}

static const struct ext_image_copy_capture_session_v1_listener sess_listener = {
    .buffer_size = sess_buffer_size,
    .shm_format = sess_shm_format,
    .dmabuf_device = sess_dmabuf_dev,
    .dmabuf_format = sess_dmabuf_fmt,
    .done = sess_done,
    .stopped = sess_stopped,
};

static void frame_transform(void *data, struct ext_image_copy_capture_frame_v1 *f, uint32_t t) { (void)data; (void)f; (void)t; }
static void frame_damage(void *data, struct ext_image_copy_capture_frame_v1 *f, int32_t x, int32_t y, int32_t w, int32_t h) { (void)data; (void)f; (void)x; (void)y; (void)w; (void)h; }
static void frame_ptime(void *data, struct ext_image_copy_capture_frame_v1 *f, uint32_t hi, uint32_t lo, uint32_t ns) { (void)data; (void)f; (void)hi; (void)lo; (void)ns; }
static void frame_ready(void *data, struct ext_image_copy_capture_frame_v1 *f) {
    (void)f;
    AppState *st = data;
    st->frame_done = true;
    st->frame_ok = true;
    st->frame_pending = false;
    st->ready_slot = st->active_slot;
    st->have_frame = true;
}
static void frame_failed(void *data, struct ext_image_copy_capture_frame_v1 *f, uint32_t reason) {
    (void)f;
    AppState *st = data;
    st->frame_done = true;
    st->frame_ok = false;
    st->frame_pending = false;
    if (reason == EXT_IMAGE_COPY_CAPTURE_FRAME_V1_FAILURE_REASON_BUFFER_CONSTRAINTS)
        st->frame_need_realloc = true;
    else if (reason == EXT_IMAGE_COPY_CAPTURE_FRAME_V1_FAILURE_REASON_STOPPED)
        st->session_stopped = true;
}

static const struct ext_image_copy_capture_frame_v1_listener frame_listener = {
    .transform = frame_transform,
    .damage = frame_damage,
    .presentation_time = frame_ptime,
    .ready = frame_ready,
    .failed = frame_failed,
};

static void free_slot(ShmSlot *sl) {
    if (sl->buffer) { wl_buffer_destroy(sl->buffer); sl->buffer = NULL; }
    if (sl->pool) { wl_shm_pool_destroy(sl->pool); sl->pool = NULL; }
    if (sl->data && sl->data != MAP_FAILED) { munmap(sl->data, sl->size); sl->data = NULL; }
    if (sl->fd >= 0) { close(sl->fd); sl->fd = -1; }
    sl->size = 0;
}

static int alloc_slot(struct wl_shm *shm, ShmSlot *sl, uint32_t w, uint32_t h, uint32_t fmt) {
    free_slot(sl);
    size_t sz = (size_t)w * (size_t)h * 4;
    int fd = memfd_create("hade-cap", MFD_CLOEXEC);
    if (fd < 0) return -1;
    if (ftruncate(fd, (off_t)sz) < 0) { close(fd); return -1; }
    uint8_t *ptr = mmap(NULL, sz, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (ptr == MAP_FAILED) { close(fd); return -1; }
    sl->fd = fd;
    sl->size = sz;
    sl->data = ptr;
    sl->pool = wl_shm_create_pool(shm, fd, (int32_t)sz);
    sl->buffer = wl_shm_pool_create_buffer(sl->pool, 0, (int32_t)w, (int32_t)h, (int32_t)(w * 4), fmt);
    return (sl->pool && sl->buffer) ? 0 : -1;
}

static bool write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = buf;
    while (len > 0) {
        ssize_t n = write(fd, p, len);
        if (n < 0) {
            if (errno == EINTR) continue;
            return false;
        }
        p += n;
        len -= (size_t)n;
    }
    return true;
}

static const char *ffmpeg_pixfmt(uint32_t shm_fmt) {
    switch (shm_fmt) {
    case WL_SHM_FORMAT_XBGR8888:
    case WL_SHM_FORMAT_ABGR8888:
    case WL_SHM_FORMAT_XBGR2101010:
    case WL_SHM_FORMAT_ABGR2101010:
        return "rgb0";
    default:
        return "bgr0";
    }
}

static bool is_10bit_fmt(uint32_t fmt) {
    return fmt == WL_SHM_FORMAT_XRGB2101010 || fmt == WL_SHM_FORMAT_ARGB2101010 ||
           fmt == WL_SHM_FORMAT_XBGR2101010 || fmt == WL_SHM_FORMAT_ABGR2101010;
}

static bool emit_cropped_frame(AppState *st, int pipe_fd, uint32_t cx, uint32_t cy, uint32_t cw, uint32_t ch) {
    if (!st->have_frame) return true;
    const uint8_t *src = st->slots[st->ready_slot].data;
    if (!src) return true;

    if (cx >= st->cap_w || cy >= st->cap_h) return true;
    if (cx + cw > st->cap_w) cw = (st->cap_w - cx) & ~1u;
    if (cy + ch > st->cap_h) ch = (st->cap_h - cy) & ~1u;
    if (cw < 2 || ch < 2) return true;

    bool pack10 = is_10bit_fmt(st->selected_fmt);
    size_t row_bytes = (size_t)cw * 4;
    if (!pack10 && cx == 0 && cw == st->cap_w) {
        return write_all(pipe_fd, src + (size_t)cy * st->cap_w * 4, (size_t)ch * row_bytes);
    }

    if (st->row_buf_cap < row_bytes) {
        free(st->row_buf);
        st->row_buf = malloc(row_bytes);
        st->row_buf_cap = row_bytes;
    }

    for (uint32_t y = 0; y < ch; y++) {
        const uint8_t *row_in = src + ((size_t)(cy + y) * st->cap_w + cx) * 4;
        if (!pack10) {
            if (!write_all(pipe_fd, row_in, row_bytes)) return false;
        } else {
            const uint32_t *p32 = (const uint32_t *)row_in;
            uint32_t *pout = (uint32_t *)st->row_buf;
            for (uint32_t x = 0; x < cw; x++) {
                uint32_t v = p32[x];
                uint32_t c0 = ((v >> 0) & 0x3FF) >> 2;
                uint32_t c1 = ((v >> 10) & 0x3FF) >> 2;
                uint32_t c2 = ((v >> 20) & 0x3FF) >> 2;
                pout[x] = c0 | (c1 << 8) | (c2 << 16) | 0xFF000000u;
            }
            if (!write_all(pipe_fd, st->row_buf, row_bytes)) return false;
        }
    }
    return true;
}

static bool detect_pactl_default_monitor(char *buf, size_t len) {
    FILE *fp = popen("pactl get-default-sink 2>/dev/null", "r");
    if (!fp) return false;
    char sink[256] = {0};
    bool ok = fgets(sink, sizeof(sink), fp) != NULL;
    pclose(fp);
    if (!ok) return false;
    size_t n = strlen(sink);
    while (n > 0 && (sink[n - 1] == '\n' || sink[n - 1] == '\r')) sink[--n] = '\0';
    if (!n) return false;
    snprintf(buf, len, "%s.monitor", sink);
    return true;
}

static pid_t spawn_ffmpeg(const char *out_path, const char *pixfmt, uint32_t w, uint32_t h,
                          int fps, const char *audio_mode, bool use_vaapi, int *pipe_write_fd) {
    int pipefd[2];
    if (pipe2(pipefd, O_CLOEXEC) < 0) return -1;

    pid_t pid = fork();
    if (pid < 0) {
        close(pipefd[0]); close(pipefd[1]);
        return -1;
    }
    if (pid == 0) {
        dup2(pipefd[0], STDIN_FILENO);
        close(pipefd[0]);
        close(pipefd[1]);

        int devnull = open("/dev/null", O_WRONLY);
        if (devnull >= 0) { dup2(devnull, STDOUT_FILENO); close(devnull); }

        char size_str[32], fps_str[16], mon_src[280];
        snprintf(size_str, sizeof(size_str), "%ux%u", w, h);
        snprintf(fps_str, sizeof(fps_str), "%d", fps);

        bool want_sys = strcmp(audio_mode, "system") == 0 || strcmp(audio_mode, "both") == 0;
        bool want_mic = strcmp(audio_mode, "mic") == 0 || strcmp(audio_mode, "both") == 0;
        if (want_sys && !detect_pactl_default_monitor(mon_src, sizeof(mon_src)))
            snprintf(mon_src, sizeof(mon_src), "@DEFAULT_AUDIO_SINK@.monitor");

        const char *argv[64];
        int ac = 0;
        argv[ac++] = "ffmpeg";
        argv[ac++] = "-hide_banner";
        argv[ac++] = "-loglevel"; argv[ac++] = "error";
        argv[ac++] = "-y";
        argv[ac++] = "-f"; argv[ac++] = "rawvideo";
        argv[ac++] = "-pix_fmt"; argv[ac++] = pixfmt;
        argv[ac++] = "-s"; argv[ac++] = size_str;
        argv[ac++] = "-r"; argv[ac++] = fps_str;
        argv[ac++] = "-i"; argv[ac++] = "pipe:0";

        if (want_sys) {
            argv[ac++] = "-f"; argv[ac++] = "pulse";
            argv[ac++] = "-i"; argv[ac++] = mon_src;
        }
        if (want_mic) {
            argv[ac++] = "-f"; argv[ac++] = "pulse";
            argv[ac++] = "-i"; argv[ac++] = "default";
        }

        if (use_vaapi) {
            argv[ac++] = "-vaapi_device"; argv[ac++] = "/dev/dri/renderD128";
            argv[ac++] = "-vf"; argv[ac++] = "format=nv12,hwupload";
            argv[ac++] = "-c:v"; argv[ac++] = "h264_vaapi";
            argv[ac++] = "-qp"; argv[ac++] = "20";
        } else {
            argv[ac++] = "-c:v"; argv[ac++] = "libx264";
            argv[ac++] = "-preset"; argv[ac++] = "veryfast";
            argv[ac++] = "-crf"; argv[ac++] = "20";
            argv[ac++] = "-pix_fmt"; argv[ac++] = "yuv420p";
        }

        if (want_sys && want_mic) {
            argv[ac++] = "-filter_complex"; argv[ac++] = "[1:a][2:a]amix=inputs=2:duration=longest[a]";
            argv[ac++] = "-map"; argv[ac++] = "0:v";
            argv[ac++] = "-map"; argv[ac++] = "[a]";
        }
        if (want_sys || want_mic) {
            argv[ac++] = "-c:a"; argv[ac++] = "aac";
            argv[ac++] = "-b:a"; argv[ac++] = "192k";
            argv[ac++] = "-shortest";
        }
        argv[ac++] = "-movflags"; argv[ac++] = "+faststart";
        argv[ac++] = out_path;
        argv[ac] = NULL;

        execvp("ffmpeg", (char *const *)argv);
        _exit(127);
    }

    close(pipefd[0]);
    *pipe_write_fd = pipefd[1];
    return pid;
}

static struct ext_image_copy_capture_frame_v1 *submit_capture(AppState *st, struct ext_image_copy_capture_session_v1 *sess) {
    int slot = st->have_frame ? (1 - st->ready_slot) : 0;
    st->active_slot = slot;
    st->frame_done = false;
    st->frame_ok = false;
    st->frame_pending = true;
    struct ext_image_copy_capture_frame_v1 *fr = ext_image_copy_capture_session_v1_create_frame(sess);
    ext_image_copy_capture_frame_v1_add_listener(fr, &frame_listener, st);
    ext_image_copy_capture_frame_v1_attach_buffer(fr, st->slots[slot].buffer);
    ext_image_copy_capture_frame_v1_damage_buffer(fr, 0, 0, (int32_t)st->cap_w, (int32_t)st->cap_h);
    ext_image_copy_capture_frame_v1_capture(fr);
    return fr;
}

int main(int argc, char **argv) {
    const char *out_name = NULL;
    const char *region_str = NULL;
    const char *out_path = NULL;
    const char *audio_mode = "none";
    int fps = 60;
    int paint_cursor = 1;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--output") == 0 && i + 1 < argc) out_name = argv[++i];
        else if (strcmp(argv[i], "--region") == 0 && i + 1 < argc) region_str = argv[++i];
        else if (strcmp(argv[i], "--out") == 0 && i + 1 < argc) out_path = argv[++i];
        else if (strcmp(argv[i], "--audio") == 0 && i + 1 < argc) audio_mode = argv[++i];
        else if (strcmp(argv[i], "--fps") == 0 && i + 1 < argc) fps = atoi(argv[++i]);
        else if (strcmp(argv[i], "--cursor") == 0 && i + 1 < argc) paint_cursor = atoi(argv[++i]);
    }
    if (!out_path) {
        fprintf(stderr, "Usage: %s [--output NAME] [--region X,Y,W,H] [--fps 60] [--cursor 1|0] [--audio none|system|mic|both] --out FILE.mp4\n", argv[0]);
        return 2;
    }
    if (fps < 1) fps = 1;
    if (fps > 120) fps = 120;

    int rx = 0, ry = 0, rw = 0, rh = 0;
    bool has_region = false;
    if (region_str) {
        if (sscanf(region_str, "%d,%d,%d,%d", &rx, &ry, &rw, &rh) == 4 && rw > 1 && rh > 1)
            has_region = true;
    }

    signal(SIGINT, handle_sig);
    signal(SIGTERM, handle_sig);
    signal(SIGPIPE, SIG_IGN);

    AppState st;
    memset(&st, 0, sizeof(st));
    st.slots[0].fd = -1;
    st.slots[1].fd = -1;

    st.display = wl_display_connect(NULL);
    if (!st.display) { fprintf(stderr, "Cannot connect to Wayland display\n"); return 1; }
    st.registry = wl_display_get_registry(st.display);
    wl_registry_add_listener(st.registry, &reg_listener, &st);
    wl_display_roundtrip(st.display);

    if (!st.shm || !st.cap_mgr || !st.out_src_mgr || st.num_outputs == 0) {
        fprintf(stderr, "Missing required Wayland capture protocols\n");
        return 1;
    }
    if (st.xdg_out_mgr) {
        for (int i = 0; i < st.num_outputs; i++) {
            st.outputs[i].xdg_out = zxdg_output_manager_v1_get_xdg_output(st.xdg_out_mgr, st.outputs[i].wl_out);
            zxdg_output_v1_add_listener(st.outputs[i].xdg_out, &xdg_out_listener, &st.outputs[i]);
        }
    }
    wl_display_roundtrip(st.display);
    wl_display_roundtrip(st.display);

    OutputInfo *target = &st.outputs[0];
    if (out_name && out_name[0]) {
        for (int i = 0; i < st.num_outputs; i++) {
            if (strcmp(st.outputs[i].out_name, out_name) == 0) { target = &st.outputs[i]; break; }
        }
    } else if (has_region) {
        int cx = rx + rw / 2, cy = ry + rh / 2;
        for (int i = 0; i < st.num_outputs; i++) {
            OutputInfo *o = &st.outputs[i];
            if (cx >= o->logical_x && cx < o->logical_x + o->logical_w &&
                cy >= o->logical_y && cy < o->logical_y + o->logical_h) {
                target = o; break;
            }
        }
    }

    struct ext_image_capture_source_v1 *src =
        ext_output_image_capture_source_manager_v1_create_source(st.out_src_mgr, target->wl_out);
    struct ext_image_copy_capture_session_v1 *sess =
        ext_image_copy_capture_manager_v1_create_session(st.cap_mgr, src, paint_cursor ? 1u : 0u);
    ext_image_copy_capture_session_v1_add_listener(sess, &sess_listener, &st);

    while (!st.constraints_done && !st.session_stopped) {
        if (wl_display_dispatch(st.display) < 0) break;
    }
    if (st.session_stopped || !st.has_size || !st.selected_fmt) {
        fprintf(stderr, "Capture session failed to negotiate constraints\n");
        return 1;
    }

    if (alloc_slot(st.shm, &st.slots[0], st.cap_w, st.cap_h, st.selected_fmt) < 0 ||
        alloc_slot(st.shm, &st.slots[1], st.cap_w, st.cap_h, st.selected_fmt) < 0) {
        fprintf(stderr, "SHM buffer allocation failed\n");
        return 1;
    }

    uint32_t crop_x = 0, crop_y = 0, crop_w = st.cap_w, crop_h = st.cap_h;
    if (has_region && target->logical_w > 0 && target->logical_h > 0) {
        double sx = (double)st.cap_w / (double)target->logical_w;
        double sy = (double)st.cap_h / (double)target->logical_h;
        int32_t lx0 = rx - target->logical_x;
        int32_t ly0 = ry - target->logical_y;
        int32_t lx1 = lx0 + rw;
        int32_t ly1 = ly0 + rh;
        if (lx0 < 0) lx0 = 0;
        if (ly0 < 0) ly0 = 0;
        if (lx1 > target->logical_w) lx1 = target->logical_w;
        if (ly1 > target->logical_h) ly1 = target->logical_h;
        crop_x = (uint32_t)(lx0 * sx);
        crop_y = (uint32_t)(ly0 * sy);
        crop_w = (uint32_t)((lx1 - lx0) * sx);
        crop_h = (uint32_t)((ly1 - ly0) * sy);
    }
    crop_w &= ~1u;
    crop_h &= ~1u;
    if (crop_w < 2) crop_w = st.cap_w & ~1u;
    if (crop_h < 2) crop_h = st.cap_h & ~1u;

    // Wait for initial frame before starting ffmpeg so VA-API/x264 receives pixels immediately
    struct ext_image_copy_capture_frame_v1 *cur_frame = submit_capture(&st, sess);
    while (!st.have_frame && !st.session_stopped && !g_stop) {
        if (wl_display_dispatch(st.display) < 0) break;
        if (st.frame_done && !st.frame_ok && !st.session_stopped) {
            ext_image_copy_capture_frame_v1_destroy(cur_frame);
            if (st.frame_need_realloc) {
                st.frame_need_realloc = false;
                alloc_slot(st.shm, &st.slots[0], st.cap_w, st.cap_h, st.selected_fmt);
                alloc_slot(st.shm, &st.slots[1], st.cap_w, st.cap_h, st.selected_fmt);
            }
            cur_frame = submit_capture(&st, sess);
        }
    }
    if (cur_frame) { ext_image_copy_capture_frame_v1_destroy(cur_frame); cur_frame = NULL; }
    if (!st.have_frame || g_stop) return 0;

    bool has_vaapi = access("/dev/dri/renderD128", R_OK | W_OK) == 0;
    int ff_fd = -1;
    pid_t ff_pid = spawn_ffmpeg(out_path, ffmpeg_pixfmt(st.selected_fmt), crop_w, crop_h, fps, audio_mode, has_vaapi, &ff_fd);
    if (ff_pid < 0) {
        fprintf(stderr, "Failed to start ffmpeg\n");
        return 1;
    }

    int tfd = timerfd_create(CLOCK_MONOTONIC, TFD_CLOEXEC);
    long interval_ns = 1000000000L / fps;
    struct itimerspec its = {
        .it_interval = { .tv_sec = interval_ns / 1000000000L, .tv_nsec = interval_ns % 1000000000L },
        .it_value = { .tv_sec = 0, .tv_nsec = 1000000L },
    };
    timerfd_settime(tfd, 0, &its, NULL);

    cur_frame = submit_capture(&st, sess);
    int wl_fd = wl_display_get_fd(st.display);

    while (!g_stop && !st.session_stopped) {
        while (wl_display_prepare_read(st.display) != 0)
            wl_display_dispatch_pending(st.display);
        wl_display_flush(st.display);

        struct pollfd fds[2] = {
            { .fd = wl_fd, .events = POLLIN },
            { .fd = tfd,   .events = POLLIN },
        };
        int pr = poll(fds, 2, 100);
        if (pr < 0) {
            wl_display_cancel_read(st.display);
            if (errno == EINTR) continue;
            break;
        }
        if (fds[0].revents & POLLIN) {
            if (wl_display_read_events(st.display) < 0) break;
            wl_display_dispatch_pending(st.display);
        } else {
            wl_display_cancel_read(st.display);
        }

        if (st.frame_done && cur_frame) {
            ext_image_copy_capture_frame_v1_destroy(cur_frame);
            cur_frame = NULL;
            if (!st.session_stopped) {
                if (st.frame_need_realloc) {
                    st.frame_need_realloc = false;
                    alloc_slot(st.shm, &st.slots[0], st.cap_w, st.cap_h, st.selected_fmt);
                    alloc_slot(st.shm, &st.slots[1], st.cap_w, st.cap_h, st.selected_fmt);
                }
                cur_frame = submit_capture(&st, sess);
            }
        }

        if (fds[1].revents & POLLIN) {
            uint64_t exp = 0;
            ssize_t r = read(tfd, &exp, sizeof(exp));
            (void)r;
            if (!emit_cropped_frame(&st, ff_fd, crop_x, crop_y, crop_w, crop_h)) {
                if (has_vaapi) {
                    // Fallback to libx264 if VA-API failed on first write
                    close(ff_fd);
                    waitpid(ff_pid, NULL, 0);
                    has_vaapi = false;
                    ff_pid = spawn_ffmpeg(out_path, ffmpeg_pixfmt(st.selected_fmt), crop_w, crop_h, fps, audio_mode, false, &ff_fd);
                    if (ff_pid < 0 || !emit_cropped_frame(&st, ff_fd, crop_x, crop_y, crop_w, crop_h)) break;
                } else {
                    break;
                }
            }
        }
    }

    close(tfd);
    close(ff_fd);
    int status = 0;
    waitpid(ff_pid, &status, 0);

    if (cur_frame) ext_image_copy_capture_frame_v1_destroy(cur_frame);
    ext_image_copy_capture_session_v1_destroy(sess);
    ext_image_capture_source_v1_destroy(src);
    free_slot(&st.slots[0]);
    free_slot(&st.slots[1]);
    free(st.row_buf);
    for (int i = 0; i < st.num_outputs; i++) {
        if (st.outputs[i].xdg_out) zxdg_output_v1_destroy(st.outputs[i].xdg_out);
        if (st.outputs[i].wl_out) wl_output_destroy(st.outputs[i].wl_out);
    }
    if (st.xdg_out_mgr) zxdg_output_manager_v1_destroy(st.xdg_out_mgr);
    if (st.out_src_mgr) ext_output_image_capture_source_manager_v1_destroy(st.out_src_mgr);
    if (st.cap_mgr) ext_image_copy_capture_manager_v1_destroy(st.cap_mgr);
    if (st.shm) wl_shm_destroy(st.shm);
    wl_registry_destroy(st.registry);
    wl_display_disconnect(st.display);

    return WIFEXITED(status) ? WEXITSTATUS(status) : 0;
}
