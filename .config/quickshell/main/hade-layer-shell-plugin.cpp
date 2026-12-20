/*
 * hade-layer-shell-plugin.cpp - Custom Qt6 Wayland Shell Integration Plugin (zwlr_layer_shell_v1)
 *
 * Forces all QWindows in a process launched with QT_WAYLAND_SHELL_INTEGRATION=hade-layer-shell
 * onto the Wayland Background layer (zwlr_layer_shell_v1) with empty input region (click-through)
 * and target output selection via HADE_LAYER_OUTPUT.
 */

#include <QGuiApplication>
#include <QScreen>
#include <QtWaylandClient/private/qwaylanddisplay_p.h>
#include <QtWaylandClient/private/qwaylandscreen_p.h>
#include <QtWaylandClient/private/qwaylandshellintegration_p.h>
#include <QtWaylandClient/private/qwaylandshellintegrationplugin_p.h>
#include <QtWaylandClient/private/qwaylandshellsurface_p.h>
#include <QtWaylandClient/private/qwaylandwindow_p.h>

#include <wayland-client.h>
extern "C" {
#define namespace wl_namespace
#include "wlr-layer-shell-unstable-v1-client-protocol.h"
#undef namespace
}

#include <algorithm>

using namespace QtWaylandClient;

class HadeBackgroundSurface : public QWaylandShellSurface {
public:
    HadeBackgroundSurface(zwlr_layer_shell_v1 *layerShell, QWaylandWindow *window,
                          struct wl_output *targetOutput)
        : QWaylandShellSurface(window) {
        struct wl_surface *surface = wlSurface();
        m_layerSurface = zwlr_layer_shell_v1_get_layer_surface(
            layerShell, surface, targetOutput, ZWLR_LAYER_SHELL_V1_LAYER_BACKGROUND,
            "hade-we-web");

        zwlr_layer_surface_v1_set_anchor(
            m_layerSurface,
            ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP | ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM |
                ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT | ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT);
        zwlr_layer_surface_v1_set_exclusive_zone(m_layerSurface, -1);
        zwlr_layer_surface_v1_set_keyboard_interactivity(
            m_layerSurface, ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_NONE);
        zwlr_layer_surface_v1_set_size(m_layerSurface, 0, 0);

        if (auto *comp = window->display()->compositor()) {
            struct wl_region *empty = comp->create_region();
            wl_surface_set_input_region(surface, empty);
            wl_region_destroy(empty);
        }

        static const struct zwlr_layer_surface_v1_listener listener = {
            .configure = &HadeBackgroundSurface::handleConfigure,
            .closed = &HadeBackgroundSurface::handleClosed,
        };
        zwlr_layer_surface_v1_add_listener(m_layerSurface, &listener, this);
        wl_surface_commit(surface);
    }

    ~HadeBackgroundSurface() override {
        if (m_layerSurface) {
            zwlr_layer_surface_v1_destroy(m_layerSurface);
            m_layerSurface = nullptr;
        }
    }

    bool isExposed() const override { return m_configured; }

    void applyConfigure() override {
        if (m_hasPending) {
            zwlr_layer_surface_v1_ack_configure(m_layerSurface, m_pendingSerial);
            m_hasPending = false;
        }
        if (!m_pendingSize.isEmpty()) {
            resizeFromApplyConfigure(m_pendingSize);
        }
        if (!m_configured) {
            m_configured = true;
            window()->updateExposure();
        }
    }

private:
    static void handleConfigure(void *data, struct zwlr_layer_surface_v1 *,
                                uint32_t serial, uint32_t width, uint32_t height) {
        auto *self = static_cast<HadeBackgroundSurface *>(data);
        self->m_pendingSerial = serial;
        self->m_hasPending = true;
        if (width > 0 && height > 0) {
            self->m_pendingSize = QSize(static_cast<int>(width), static_cast<int>(height));
        }
        self->applyConfigureWhenPossible();
    }

    uint32_t m_pendingSerial = 0;
    bool m_hasPending = false;

    static void handleClosed(void *, struct zwlr_layer_surface_v1 *) {
        QCoreApplication::quit();
    }

    struct zwlr_layer_surface_v1 *m_layerSurface = nullptr;
    QSize m_pendingSize;
    bool m_configured = false;
};

class HadeLayerShellIntegration : public QWaylandShellIntegration {
public:
    HadeLayerShellIntegration() = default;
    ~HadeLayerShellIntegration() override {
        if (m_layerShell) {
            zwlr_layer_shell_v1_destroy(m_layerShell);
            m_layerShell = nullptr;
        }
    }

    bool initialize(QWaylandDisplay *display) override {
        m_display = display;
        for (const auto &global : display->globals()) {
            if (global.interface == QLatin1String("zwlr_layer_shell_v1")) {
                uint32_t ver = std::min<uint32_t>(global.version, 4);
                m_layerShell = static_cast<zwlr_layer_shell_v1 *>(
                    wl_registry_bind(global.registry, global.id,
                                     &zwlr_layer_shell_v1_interface, ver));
                break;
            }
        }
        return m_layerShell != nullptr;
    }

    QWaylandShellSurface *createShellSurface(QWaylandWindow *window) override {
        if (!m_layerShell) return nullptr;
        const QString wantOutput = QString::fromUtf8(qgetenv("HADE_LAYER_OUTPUT"));
        struct wl_output *targetOutput = nullptr;
        if (!wantOutput.isEmpty()) {
            for (QScreen *scr : QGuiApplication::screens()) {
                if (scr->name() == wantOutput) {
                    if (auto *ws = dynamic_cast<QWaylandScreen *>(scr->handle())) {
                        targetOutput = ws->output();
                        break;
                    }
                }
            }
        }
        if (!targetOutput && window->waylandScreen()) {
            targetOutput = window->waylandScreen()->output();
        }
        return new HadeBackgroundSurface(m_layerShell, window, targetOutput);
    }

private:
    QWaylandDisplay *m_display = nullptr;
    struct zwlr_layer_shell_v1 *m_layerShell = nullptr;
};

class HadeLayerShellPlugin : public QWaylandShellIntegrationPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QWaylandShellIntegrationFactoryInterface_iid FILE "hade-layer-shell.json")
public:
    QWaylandShellIntegration *create(const QString &key, const QStringList &) override {
        if (key == QLatin1String("hade-layer-shell")) {
            return new HadeLayerShellIntegration();
        }
        return nullptr;
    }
};

#include "hade-layer-shell-plugin.moc"
