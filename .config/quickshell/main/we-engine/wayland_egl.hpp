#pragma once
#include <epoxy/egl.h>
#include <epoxy/gl.h>
#include <wayland-client.h>
#include <wayland-egl.h>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

struct zwlr_layer_shell_v1;
struct zwlr_layer_surface_v1;

struct OutputSurface {
    uint32_t globalName = 0;
    std::string name;
    wl_output *output = nullptr;
    wl_surface *surface = nullptr;
    zwlr_layer_surface_v1 *layerSurface = nullptr;
    wl_egl_window *eglWindow = nullptr;
    EGLSurface eglSurface = EGL_NO_SURFACE;
    int width = 0;
    int height = 0;
    int pendingW = 0;
    int pendingH = 0;
    bool configured = false;
    bool closed = false;
};

class WaylandEGLHost {
public:
    WaylandEGLHost() = default;
    ~WaylandEGLHost();

    bool init(const std::string &outputFilter);
    void dispatchPending();
    bool hasOutputs() const { return !m_outputs.empty(); }
    const std::vector<std::unique_ptr<OutputSurface>> &outputs() const { return m_outputs; }

    bool makeCurrent(OutputSurface *out = nullptr);
    void swapBuffers(OutputSurface *out);
    int fd() const;

private:
    void createLayerSurface(OutputSurface &out);
    void destroyOutput(OutputSurface &out);

    static void regGlobal(void *data, wl_registry *reg, uint32_t name, const char *iface, uint32_t ver);
    static void regRemove(void *data, wl_registry *reg, uint32_t name);
    static void outName(void *data, wl_output *o, const char *name);
    static void outDone(void *data, wl_output *o);
    static void outGeometry(void *, wl_output *, int32_t, int32_t, int32_t, int32_t, int32_t, const char *, const char *, int32_t) {}
    static void outMode(void *, wl_output *, uint32_t, int32_t, int32_t, int32_t) {}
    static void outScale(void *, wl_output *, int32_t) {}
    static void outDesc(void *, wl_output *, const char *) {}
    static void layerConfigure(void *data, zwlr_layer_surface_v1 *ls, uint32_t serial, uint32_t w, uint32_t h);
    static void layerClosed(void *data, zwlr_layer_surface_v1 *ls);

    wl_display *m_display = nullptr;
    wl_registry *m_registry = nullptr;
    wl_compositor *m_compositor = nullptr;
    zwlr_layer_shell_v1 *m_layerShell = nullptr;

    EGLDisplay m_eglDisplay = EGL_NO_DISPLAY;
    EGLConfig m_eglConfig = nullptr;
    EGLContext m_eglContext = EGL_NO_CONTEXT;
    EGLSurface m_dummySurface = EGL_NO_SURFACE;
    wl_surface *m_dummyWlSurf = nullptr;
    wl_egl_window *m_dummyEglWin = nullptr;

    std::string m_outputFilter;
    std::vector<std::unique_ptr<OutputSurface>> m_outputs;
};
