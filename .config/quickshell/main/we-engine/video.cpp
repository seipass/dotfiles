#include "video.hpp"
#include <epoxy/egl.h>
#include <clocale>
#include <cstdio>

VideoRenderer::~VideoRenderer() {
    if (m_gl) {
        mpv_render_context_set_update_callback(m_gl, nullptr, nullptr);
        mpv_render_context_free(m_gl);
        m_gl = nullptr;
    }
    if (m_mpv) {
        mpv_terminate_destroy(m_mpv);
        m_mpv = nullptr;
    }
}

void VideoRenderer::onMpvUpdate(void *ctx) {
    auto *self = static_cast<VideoRenderer *>(ctx);
    self->m_needsRender.store(true);
}

void *VideoRenderer::getProcAddress(void *, const char *name) {
    return reinterpret_cast<void *>(eglGetProcAddress(name));
}

bool VideoRenderer::load(const std::string &filePath, bool muted, int targetW, int targetH) {
    std::setlocale(LC_NUMERIC, "C");
    m_mpv = mpv_create();
    if (!m_mpv) return false;

    mpv_set_option_string(m_mpv, "vo", "libmpv");
    mpv_set_option_string(m_mpv, "hwdec", "auto-safe");
    mpv_set_option_string(m_mpv, "loop-file", "inf");
    mpv_set_option_string(m_mpv, "keepaspect", "no");
    mpv_set_option_string(m_mpv, "panscan", "1.0");
    mpv_set_option_string(m_mpv, "audio", muted ? "no" : "auto");
    if (muted) {
        mpv_set_option_string(m_mpv, "mute", "yes");
    } else {
        mpv_set_option_string(m_mpv, "volume", "70");
    }
    mpv_set_option_string(m_mpv, "terminal", "no");
    mpv_set_option_string(m_mpv, "osc", "no");
    mpv_set_option_string(m_mpv, "osd-level", "0");
    mpv_set_option_string(m_mpv, "sub", "no");

    if (mpv_initialize(m_mpv) < 0) {
        std::fprintf(stderr, "[we-video] mpv_initialize failed\n");
        return false;
    }

    mpv_opengl_init_params glInit{&VideoRenderer::getProcAddress, nullptr};
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)},
        {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &glInit},
        {MPV_RENDER_PARAM_INVALID, nullptr},
    };
    if (mpv_render_context_create(&m_gl, m_mpv, params) < 0) {
        std::fprintf(stderr, "[we-video] mpv_render_context_create failed\n");
        return false;
    }
    mpv_render_context_set_update_callback(m_gl, &VideoRenderer::onMpvUpdate, this);

    m_fbo.create(std::max(64, targetW), std::max(64, targetH), false, false);

    const char *cmd[] = {"loadfile", filePath.c_str(), nullptr};
    if (mpv_command(m_mpv, cmd) < 0) {
        std::fprintf(stderr, "[we-video] loadfile failed: %s\n", filePath.c_str());
        return false;
    }
    return true;
}

void VideoRenderer::render() {
    if (!m_mpv || !m_gl || !m_fbo.fbo) return;
    // Drain mpv event queue
    while (mpv_event *ev = mpv_wait_event(m_mpv, 0)) {
        if (ev->event_id == MPV_EVENT_NONE) break;
    }
    if (!m_needsRender.exchange(false)) return;

    mpv_opengl_fbo mfbo{static_cast<int>(m_fbo.fbo), m_fbo.width, m_fbo.height, 0};
    int flipY = 0; // keep OpenGL FBO bottom-left orientation
    mpv_render_param rparams[] = {
        {MPV_RENDER_PARAM_OPENGL_FBO, &mfbo},
        {MPV_RENDER_PARAM_FLIP_Y, &flipY},
        {MPV_RENDER_PARAM_INVALID, nullptr},
    };
    mpv_render_context_render(m_gl, rparams);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
}
