#pragma once
#include "scene.hpp"
#include <mpv/client.h>
#include <mpv/render_gl.h>
#include <atomic>
#include <string>

class VideoRenderer {
public:
    VideoRenderer() = default;
    ~VideoRenderer();

    bool load(const std::string &filePath, bool muted, int targetW, int targetH);
    void render();
    bool hasNewFrame() const { return m_needsRender.load(); }
    GLuint outputTexture() const { return m_fbo.colorTex; }
    int width() const { return m_fbo.width; }
    int height() const { return m_fbo.height; }

private:
    static void onMpvUpdate(void *ctx);
    static void *getProcAddress(void *ctx, const char *name);

    mpv_handle *m_mpv = nullptr;
    mpv_render_context *m_gl = nullptr;
    FBO m_fbo;
    std::atomic<bool> m_needsRender{true};
};
