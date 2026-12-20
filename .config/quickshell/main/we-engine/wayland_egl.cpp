#include "wayland_egl.hpp"
#include <algorithm>
#include <cstdio>
#include <cstring>

extern "C" {
#define namespace wl_namespace
#include "wlr-layer-shell-unstable-v1-client-protocol.h"
#undef namespace
}

WaylandEGLHost::~WaylandEGLHost() {
    for (auto &o : m_outputs) destroyOutput(*o);
    m_outputs.clear();

    if (m_eglDisplay != EGL_NO_DISPLAY) {
        eglMakeCurrent(m_eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (m_dummySurface != EGL_NO_SURFACE) eglDestroySurface(m_eglDisplay, m_dummySurface);
        if (m_eglContext != EGL_NO_CONTEXT) eglDestroyContext(m_eglDisplay, m_eglContext);
        eglTerminate(m_eglDisplay);
    }
    if (m_dummyEglWin) wl_egl_window_destroy(m_dummyEglWin);
    if (m_dummyWlSurf) wl_surface_destroy(m_dummyWlSurf);
    if (m_layerShell) zwlr_layer_shell_v1_destroy(m_layerShell);
    if (m_compositor) wl_compositor_destroy(m_compositor);
    if (m_registry) wl_registry_destroy(m_registry);
    if (m_display) wl_display_disconnect(m_display);
}

void WaylandEGLHost::destroyOutput(OutputSurface &out) {
    if (out.eglSurface != EGL_NO_SURFACE && m_eglDisplay != EGL_NO_DISPLAY) {
        eglDestroySurface(m_eglDisplay, out.eglSurface);
        out.eglSurface = EGL_NO_SURFACE;
    }
    if (out.eglWindow) { wl_egl_window_destroy(out.eglWindow); out.eglWindow = nullptr; }
    if (out.layerSurface) { zwlr_layer_surface_v1_destroy(out.layerSurface); out.layerSurface = nullptr; }
    if (out.surface) { wl_surface_destroy(out.surface); out.surface = nullptr; }
    if (out.output) { wl_output_destroy(out.output); out.output = nullptr; }
}

void WaylandEGLHost::outName(void *data, wl_output *, const char *name) {
    auto *o = static_cast<OutputSurface *>(data);
    o->name = name ? name : "";
}

void WaylandEGLHost::outDone(void *, wl_output *) {}

void WaylandEGLHost::layerConfigure(void *data, zwlr_layer_surface_v1 *ls, uint32_t serial, uint32_t w, uint32_t h) {
    auto *o = static_cast<OutputSurface *>(data);
    zwlr_layer_surface_v1_ack_configure(ls, serial);
    if (w > 0 && h > 0) {
        o->pendingW = static_cast<int>(w);
        o->pendingH = static_cast<int>(h);
        if (o->eglWindow && (o->width != o->pendingW || o->height != o->pendingH)) {
            wl_egl_window_resize(o->eglWindow, o->pendingW, o->pendingH, 0, 0);
        }
        o->width = o->pendingW;
        o->height = o->pendingH;
    }
    o->configured = true;
}

void WaylandEGLHost::layerClosed(void *data, zwlr_layer_surface_v1 *) {
    auto *o = static_cast<OutputSurface *>(data);
    o->closed = true;
}

void WaylandEGLHost::regGlobal(void *data, wl_registry *reg, uint32_t name, const char *iface, uint32_t ver) {
    auto *self = static_cast<WaylandEGLHost *>(data);
    if (std::strcmp(iface, wl_compositor_interface.name) == 0) {
        self->m_compositor = static_cast<wl_compositor *>(
            wl_registry_bind(reg, name, &wl_compositor_interface, std::min(ver, 5u)));
    } else if (std::strcmp(iface, zwlr_layer_shell_v1_interface.name) == 0) {
        self->m_layerShell = static_cast<zwlr_layer_shell_v1 *>(
            wl_registry_bind(reg, name, &zwlr_layer_shell_v1_interface, std::min(ver, 4u)));
    } else if (std::strcmp(iface, wl_output_interface.name) == 0) {
        auto out = std::make_unique<OutputSurface>();
        out->globalName = name;
        out->output = static_cast<wl_output *>(
            wl_registry_bind(reg, name, &wl_output_interface, std::min(ver, 4u)));
        static const wl_output_listener ol = {
            &WaylandEGLHost::outGeometry,
            &WaylandEGLHost::outMode,
            &WaylandEGLHost::outDone,
            &WaylandEGLHost::outScale,
            &WaylandEGLHost::outName,
            &WaylandEGLHost::outDesc,
        };
        wl_output_add_listener(out->output, &ol, out.get());
        self->m_outputs.push_back(std::move(out));
    }
}

void WaylandEGLHost::regRemove(void *data, wl_registry *, uint32_t name) {
    auto *self = static_cast<WaylandEGLHost *>(data);
    for (auto it = self->m_outputs.begin(); it != self->m_outputs.end(); ++it) {
        if ((*it)->globalName == name) {
            self->destroyOutput(**it);
            self->m_outputs.erase(it);
            break;
        }
    }
}

void WaylandEGLHost::createLayerSurface(OutputSurface &out) {
    out.surface = wl_compositor_create_surface(m_compositor);
    out.layerSurface = zwlr_layer_shell_v1_get_layer_surface(
        m_layerShell, out.surface, out.output,
        ZWLR_LAYER_SHELL_V1_LAYER_BACKGROUND, "hade-we-engine");

    zwlr_layer_surface_v1_set_anchor(
        out.layerSurface,
        ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP | ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM |
        ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT | ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT);
    zwlr_layer_surface_v1_set_exclusive_zone(out.layerSurface, -1);
    zwlr_layer_surface_v1_set_keyboard_interactivity(
        out.layerSurface, ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_NONE);
    zwlr_layer_surface_v1_set_size(out.layerSurface, 0, 0);

    // Click-through empty input region
    wl_region *empty = wl_compositor_create_region(m_compositor);
    wl_surface_set_input_region(out.surface, empty);
    wl_region_destroy(empty);

    static const zwlr_layer_surface_v1_listener ll = {
        &WaylandEGLHost::layerConfigure,
        &WaylandEGLHost::layerClosed,
    };
    zwlr_layer_surface_v1_add_listener(out.layerSurface, &ll, &out);
    wl_surface_commit(out.surface);
}

bool WaylandEGLHost::init(const std::string &outputFilter) {
    m_outputFilter = outputFilter;
    m_display = wl_display_connect(nullptr);
    if (!m_display) {
        std::fprintf(stderr, "[we-wl] failed to connect to Wayland display\n");
        return false;
    }

    m_registry = wl_display_get_registry(m_display);
    static const wl_registry_listener rl = {&WaylandEGLHost::regGlobal, &WaylandEGLHost::regRemove};
    wl_registry_add_listener(m_registry, &rl, this);
    wl_display_roundtrip(m_display);
    wl_display_roundtrip(m_display); // receive wl_output names

    if (!m_compositor || !m_layerShell) {
        std::fprintf(stderr, "[we-wl] missing wl_compositor or zwlr_layer_shell_v1\n");
        return false;
    }

    // Filter outputs if requested
    if (!m_outputFilter.empty()) {
        m_outputs.erase(std::remove_if(m_outputs.begin(), m_outputs.end(), [&](const auto &o) {
            if (o->name != m_outputFilter) {
                destroyOutput(*o);
                return true;
            }
            return false;
        }), m_outputs.end());
    }
    if (m_outputs.empty()) {
        std::fprintf(stderr, "[we-wl] no matching Wayland outputs\n");
        return false;
    }

    // Initialize EGL + OpenGL 3.3 Core context (1 shared context for all outputs!)
    m_eglDisplay = eglGetDisplay(reinterpret_cast<EGLNativeDisplayType>(m_display));
    if (m_eglDisplay == EGL_NO_DISPLAY || !eglInitialize(m_eglDisplay, nullptr, nullptr)) {
        std::fprintf(stderr, "[we-egl] eglInitialize failed\n");
        return false;
    }
    if (!eglBindAPI(EGL_OPENGL_API)) {
        std::fprintf(stderr, "[we-egl] eglBindAPI(EGL_OPENGL_API) failed\n");
        return false;
    }

    const EGLint cfgAttribs[] = {
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_ALPHA_SIZE, 0,
        EGL_NONE,
    };
    EGLint numCfg = 0;
    if (!eglChooseConfig(m_eglDisplay, cfgAttribs, &m_eglConfig, 1, &numCfg) || numCfg < 1) {
        std::fprintf(stderr, "[we-egl] eglChooseConfig failed\n");
        return false;
    }

    const EGLint ctxAttribs[] = {
        EGL_CONTEXT_MAJOR_VERSION, 3,
        EGL_CONTEXT_MINOR_VERSION, 3,
        EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,
        EGL_NONE,
    };
    m_eglContext = eglCreateContext(m_eglDisplay, m_eglConfig, EGL_NO_CONTEXT, ctxAttribs);
    if (m_eglContext == EGL_NO_CONTEXT) {
        std::fprintf(stderr, "[we-egl] eglCreateContext(3.3 core) failed\n");
        return false;
    }

    // Create layer surfaces on all outputs
    for (auto &o : m_outputs) createLayerSurface(*o);
    wl_display_roundtrip(m_display);

    // Create wl_egl_window + EGLSurface per configured output
    for (auto &o : m_outputs) {
        int w = o->width > 0 ? o->width : 1920;
        int h = o->height > 0 ? o->height : 1080;
        o->width = w;
        o->height = h;
        o->eglWindow = wl_egl_window_create(o->surface, w, h);
        o->eglSurface = eglCreateWindowSurface(
            m_eglDisplay, m_eglConfig, reinterpret_cast<EGLNativeWindowType>(o->eglWindow), nullptr);
        if (o->eglSurface == EGL_NO_SURFACE) {
            std::fprintf(stderr, "[we-egl] failed to create surface for %s\n", o->name.c_str());
            return false;
        }
    }

    if (!makeCurrent(m_outputs[0].get())) return false;
    eglSwapInterval(m_eglDisplay, 0); // We pace frames once across all outputs
    return true;
}

bool WaylandEGLHost::makeCurrent(OutputSurface *out) {
    EGLSurface s = out ? out->eglSurface : (m_outputs.empty() ? EGL_NO_SURFACE : m_outputs[0]->eglSurface);
    return eglMakeCurrent(m_eglDisplay, s, s, m_eglContext) == EGL_TRUE;
}

void WaylandEGLHost::swapBuffers(OutputSurface *out) {
    if (!out || out->eglSurface == EGL_NO_SURFACE) return;
    eglSwapBuffers(m_eglDisplay, out->eglSurface);
}

void WaylandEGLHost::dispatchPending() {
    wl_display_dispatch_pending(m_display);
    wl_display_flush(m_display);
}

int WaylandEGLHost::fd() const {
    return m_display ? wl_display_get_fd(m_display) : -1;
}
