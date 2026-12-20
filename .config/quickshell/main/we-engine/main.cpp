/*
 * hade-we-engine - Native C++20 / OpenGL 3.3 Core / EGL / Wayland / libmpv Wallpaper Engine Runtime
 *
 * Renders Scene (2D official shaders + multi-pass FBO effects + GPU instanced textured particles +
 * global bloom + 3D .mdl) and Video (libmpv hardware decode) ONCE per frame in a SINGLE process
 * and blits cleanly to all Wayland monitors on zwlr_layer_shell_v1 Background layer.
 */

#include "scene.hpp"
#include "shader.hpp"
#include "video.hpp"
#include "wayland_egl.hpp"

#include <atomic>
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <poll.h>
#include <string>
#include <sys/prctl.h>
#include <thread>

namespace fs = std::filesystem;

static std::atomic<bool> g_running{true};
static void onSignal(int) { g_running.store(false); }

static void usage(const char *argv0) {
    std::fprintf(stderr,
        "Usage: %s --mode <scene|video> --source <path> [--assets <we_assets_dir>] "
        "[--output <name>] [--fps 30] [--muted]\n", argv0);
}

int main(int argc, char **argv) {
    prctl(PR_SET_PDEATHSIG, SIGTERM);
    std::signal(SIGTERM, onSignal);
    std::signal(SIGINT, onSignal);
    std::signal(SIGPIPE, SIG_IGN);

    std::string mode = "scene";
    std::string source;
    std::string assetsDir;
    std::string outputFilter;
    int fps = 30;
    bool muted = true;

    for (int i = 1; i < argc; ++i) {
        if ((std::strcmp(argv[i], "--mode") == 0 || std::strcmp(argv[i], "-m") == 0) && i + 1 < argc) {
            mode = argv[++i];
        } else if ((std::strcmp(argv[i], "--source") == 0 || std::strcmp(argv[i], "-s") == 0) && i + 1 < argc) {
            source = argv[++i];
        } else if (std::strcmp(argv[i], "--assets") == 0 && i + 1 < argc) {
            assetsDir = argv[++i];
        } else if ((std::strcmp(argv[i], "--output") == 0 || std::strcmp(argv[i], "-o") == 0) && i + 1 < argc) {
            outputFilter = argv[++i];
        } else if ((std::strcmp(argv[i], "--fps") == 0 || std::strcmp(argv[i], "-f") == 0) && i + 1 < argc) {
            fps = std::clamp(std::atoi(argv[++i]), 10, 120);
        } else if (std::strcmp(argv[i], "--muted") == 0) {
            muted = true;
        } else if (std::strcmp(argv[i], "--audio") == 0) {
            muted = false;
        }
    }

    if (source.empty()) {
        usage(argv[0]);
        return 2;
    }

    if (assetsDir.empty()) {
        const char *home = std::getenv("HOME");
        if (home) {
            fs::path def = fs::path(home) / ".local/share/Steam/steamapps/common/wallpaper_engine/assets";
            if (fs::is_directory(def)) assetsDir = def.string();
        }
    }

    WaylandEGLHost wl;
    if (!wl.init(outputFilter)) {
        return 1;
    }

    // Create fullscreen blit VAO + shader
    VFS emptyVfs;
    ShaderManager blitMgr(emptyVfs);
    auto blitProg = blitMgr.blitProgram();
    if (!blitProg) return 1;

    const float blitVerts[] = {
        -1.0f, -1.0f,  0.0f, 0.0f,
         1.0f, -1.0f,  1.0f, 0.0f,
         1.0f,  1.0f,  1.0f, 1.0f,
        -1.0f, -1.0f,  0.0f, 0.0f,
         1.0f,  1.0f,  1.0f, 1.0f,
        -1.0f,  1.0f,  0.0f, 1.0f,
    };
    GLuint blitVao = 0, blitVbo = 0;
    glGenVertexArrays(1, &blitVao);
    glGenBuffers(1, &blitVbo);
    glBindVertexArray(blitVao);
    glBindBuffer(GL_ARRAY_BUFFER, blitVbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(blitVerts), blitVerts, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 4 * sizeof(float), (void *)0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 4 * sizeof(float), (void *)(2 * sizeof(float)));
    glBindVertexArray(0);

    std::unique_ptr<SceneRenderer> scene;
    std::unique_ptr<VideoRenderer> video;

    int maxOutW = 1920, maxOutH = 1080;
    for (const auto &o : wl.outputs()) {
        maxOutW = std::max(maxOutW, o->width);
        maxOutH = std::max(maxOutH, o->height);
    }

    if (mode == "video") {
        video = std::make_unique<VideoRenderer>();
        if (!video->load(source, muted, maxOutW, maxOutH)) {
            std::fprintf(stderr, "[hade-we-engine] failed to load video: %s\n", source.c_str());
            return 1;
        }
    } else {
        scene = std::make_unique<SceneRenderer>();
        if (!scene->load(source, assetsDir)) {
            std::fprintf(stderr, "[hade-we-engine] failed to load scene: %s\n", source.c_str());
            return 1;
        }
    }

    using Clock = std::chrono::steady_clock;
    auto framePeriod = std::chrono::microseconds(1000000 / fps);
    auto lastTime = Clock::now();
    auto nextFrame = lastTime;

    while (g_running.load() && wl.hasOutputs()) {
        wl.dispatchPending();

        auto now = Clock::now();
        float dt = std::chrono::duration<float>(now - lastTime).count();
        lastTime = now;

        // Render scene / video ONCE into shared FBO on primary context
        wl.makeCurrent(wl.outputs()[0].get());
        GLuint outTex = 0;
        int srcW = maxOutW, srcH = maxOutH;
        bool shouldPresent = true;

        if (scene) {
            scene->update(dt);
            scene->render();
            outTex = scene->outputTexture();
            srcW = scene->sceneWidth();
            srcH = scene->sceneHeight();
        } else if (video) {
            shouldPresent = video->hasNewFrame();
            video->render();
            outTex = video->outputTexture();
            srcW = video->width();
            srcH = video->height();
        }

        if (outTex && shouldPresent) {
            float srcAspect = float(srcW) / std::max(1.0f, float(srcH));
            for (const auto &o : wl.outputs()) {
                if (o->closed || o->width <= 0 || o->height <= 0) continue;
                wl.makeCurrent(o.get());
                glBindFramebuffer(GL_FRAMEBUFFER, 0);
                glViewport(0, 0, o->width, o->height);
                glDisable(GL_DEPTH_TEST);
                glDisable(GL_BLEND);
                glDisable(GL_CULL_FACE);

                // PreserveAspectCrop UV rect
                float dstAspect = float(o->width) / std::max(1.0f, float(o->height));
                float u0 = 0.0f, v0 = 0.0f, uw = 1.0f, vh = 1.0f;
                if (srcAspect > dstAspect) {
                    uw = dstAspect / srcAspect;
                    u0 = (1.0f - uw) * 0.5f;
                } else if (srcAspect < dstAspect) {
                    vh = srcAspect / dstAspect;
                    v0 = (1.0f - vh) * 0.5f;
                }

                glUseProgram(blitProg->program);
                blitProg->setVec4("uUvRect", u0, v0, uw, vh);
                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_2D, outTex);
                blitProg->setInt("uTex", 0);
                glBindVertexArray(blitVao);
                glDrawArrays(GL_TRIANGLES, 0, 6);
                glBindVertexArray(0);
                wl.swapBuffers(o.get());
            }
        }

        nextFrame += framePeriod;
        auto after = Clock::now();
        if (nextFrame < after) nextFrame = after;
        auto waitMs = std::chrono::duration_cast<std::chrono::milliseconds>(nextFrame - after).count();
        if (waitMs > 0) {
            pollfd pfd{wl.fd(), POLLIN, 0};
            poll(&pfd, 1, static_cast<int>(waitMs));
        }
    }

    glDeleteBuffers(1, &blitVbo);
    glDeleteVertexArrays(1, &blitVao);
    return 0;
}
