/*
 * hade-we-web.cpp - Self-hosted Wallpaper Engine Web & 3D-WebGL Renderer
 *
 * Features:
 *  - Custom QtWayland shell integration plugin (hade-layer-shell) -> zwlr_layer_shell_v1 Background
 *  - Custom QWebEngineUrlScheme ("hadewp://wallpaper/...") with SecureScheme + CorsEnabled +
 *    FetchApiAllowed so Angular/React/Three.js/fetch()/ES modules/history.replaceState() work
 *    without file:// SecurityError or CORS failures
 *  - Reactive Wallpaper Engine JS API shim (wallpaperPropertyListener setter, audio, media stubs)
 *  - PR_SET_PDEATHSIG(SIGTERM) + instant signal shutdown so processes never linger across switches
 */

#include <QApplication>
#include <QCommandLineParser>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeDatabase>
#include <QScreen>
#include <QUrl>
#include <QWebEnginePage>
#include <QWebEngineProfile>
#include <QWebEngineScript>
#include <QWebEngineScriptCollection>
#include <QWebEngineSettings>
#include <QWebEngineUrlRequestJob>
#include <QWebEngineUrlScheme>
#include <QWebEngineUrlSchemeHandler>
#include <QWebEngineView>
#include <QWindow>

#include <csignal>
#include <cstdio>
#include <cstring>
#include <string>
#include <sys/prctl.h>
#include <unistd.h>

class WallpaperSchemeHandler : public QWebEngineUrlSchemeHandler {
public:
    explicit WallpaperSchemeHandler(QString rootDir, QObject *parent = nullptr)
        : QWebEngineUrlSchemeHandler(parent), m_rootDir(QDir(rootDir).canonicalPath()) {}

    static QByteArray mimeForPath(const QString &path) {
        const QString low = path.toLower();
        if (low.endsWith(".html") || low.endsWith(".htm")) return "text/html";
        if (low.endsWith(".js") || low.endsWith(".mjs")) return "application/javascript";
        if (low.endsWith(".css")) return "text/css";
        if (low.endsWith(".json")) return "application/json";
        if (low.endsWith(".svg")) return "image/svg+xml";
        if (low.endsWith(".png")) return "image/png";
        if (low.endsWith(".jpg") || low.endsWith(".jpeg")) return "image/jpeg";
        if (low.endsWith(".webp")) return "image/webp";
        if (low.endsWith(".gif")) return "image/gif";
        if (low.endsWith(".wasm")) return "application/wasm";
        if (low.endsWith(".mp3")) return "audio/mpeg";
        if (low.endsWith(".ogg")) return "audio/ogg";
        if (low.endsWith(".wav")) return "audio/wav";
        if (low.endsWith(".mp4")) return "video/mp4";
        if (low.endsWith(".webm")) return "video/webm";
        if (low.endsWith(".woff2")) return "font/woff2";
        if (low.endsWith(".woff")) return "font/woff";
        if (low.endsWith(".ttf")) return "font/ttf";
        QMimeDatabase db;
        QByteArray m = db.mimeTypeForFile(path).name().toUtf8();
        return m.isEmpty() ? QByteArray("application/octet-stream") : m;
    }

    void requestStarted(QWebEngineUrlRequestJob *job) override {
        const QUrl reqUrl = job->requestUrl();
        QString relPath = reqUrl.path();
        while (relPath.startsWith('/')) relPath.remove(0, 1);

        QString absPath;
        if (relPath.startsWith("__fs__/")) {
            absPath = QStringLiteral("/") + relPath.mid(7);
        } else {
            if (relPath.isEmpty()) relPath = QStringLiteral("index.html");
            absPath = m_rootDir + QStringLiteral("/") + relPath;
        }

        QFileInfo fi(absPath);
        if (fi.isDir()) {
            fi = QFileInfo(fi.absoluteFilePath() + QStringLiteral("/index.html"));
        }
        const QString canon = fi.canonicalFilePath();
        if (canon.isEmpty() || !fi.isFile()) {
            job->fail(QWebEngineUrlRequestJob::UrlNotFound);
            return;
        }

        auto *file = new QFile(canon, job);
        if (!file->open(QIODevice::ReadOnly)) {
            job->fail(QWebEngineUrlRequestJob::RequestDenied);
            return;
        }
        job->reply(mimeForPath(canon), file);
    }

private:
    QString m_rootDir;
};

static QString buildWeApiShim(const QString &projectJsonPath, int fps) {
    QByteArray propsJson = "{}";
    if (!projectJsonPath.isEmpty()) {
        QFile f(projectJsonPath);
        if (f.open(QIODevice::ReadOnly)) {
            QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
            if (doc.isObject()) {
                QJsonObject gen = doc.object().value("general").toObject();
                QJsonObject props = gen.value("properties").toObject();
                if (!props.isEmpty()) {
                    propsJson = QJsonDocument(props).toJson(QJsonDocument::Compact);
                }
            }
        }
    }

    return QStringLiteral(R"JS(
(function() {
    if (window.__hadeWeShimLoaded) return;
    window.__hadeWeShimLoaded = true;

    const __initialProps = %1;
    const __fps = %2;
    const __audioListeners = [];
    let __listenerObj = null;
    let __dispatchedFor = null;

    function dispatchProps(listener) {
        if (!listener || listener === __dispatchedFor) return;
        __dispatchedFor = listener;
        try {
            if (typeof listener.applyGeneralProperties === 'function') {
                listener.applyGeneralProperties({ fps: __fps, language: 'ja-jp' });
            }
            if (typeof listener.applyUserProperties === 'function') {
                listener.applyUserProperties(__initialProps);
            }
            if (typeof listener.setPaused === 'function') {
                listener.setPaused(false);
            }
        } catch (e) {
            console.warn('[hade-we-web] listener error:', e);
        }
    }

    Object.defineProperty(window, 'wallpaperPropertyListener', {
        configurable: true,
        enumerable: true,
        get: function() { return __listenerObj; },
        set: function(v) {
            __listenerObj = v;
            __dispatchedFor = null;
            if (v) {
                if (document.readyState === 'loading') {
                    window.addEventListener('DOMContentLoaded', () => setTimeout(() => dispatchProps(v), 20), { once: true });
                } else {
                    setTimeout(() => dispatchProps(v), 20);
                }
            }
        }
    });

    window.wallpaperRegisterAudioListener = function(cb) {
        if (typeof cb === 'function') __audioListeners.push(cb);
    };
    window.wallpaperRegisterMediaStatusListener = function(cb) {
        if (typeof cb === 'function') setTimeout(() => { try { cb({ enabled: false }); } catch (_) {} }, 50);
    };
    window.wallpaperRegisterMediaPropertiesListener = function() {};
    window.wallpaperRegisterMediaPlaybackListener = function() {};
    window.wallpaperRegisterMediaTimelineListener = function() {};
    window.wallpaperRegisterMediaThumbnailListener = function() {};
    window.wallpaperRequestRandomFileForProperty = function(prop, cb) {
        if (typeof cb === 'function') cb(prop, "");
    };

    window.addEventListener('DOMContentLoaded', () => setTimeout(() => dispatchProps(__listenerObj), 40));
    window.addEventListener('load', () => setTimeout(() => dispatchProps(__listenerObj), 120));

    const bands = new Array(128).fill(0);
    let tick = 0;
    setInterval(() => {
        if (__audioListeners.length === 0) return;
        tick += 0.08;
        for (let i = 0; i < 128; i++) {
            const env = Math.exp(-Math.pow((i % 64) / 22.0, 2));
            bands[i] = Math.max(0, (0.04 + 0.03 * Math.sin(tick + i * 0.23)) * env);
        }
        for (const cb of __audioListeners) {
            try { cb(bands); } catch (_) {}
        }
    }, Math.max(16, Math.floor(1000 / Math.max(10, __fps))));
})();
)JS").arg(QString::fromUtf8(propsJson)).arg(fps);
}

static void handleSignal(int) {
    _exit(0);
}

int main(int argc, char *argv[]) {
    prctl(PR_SET_PDEATHSIG, SIGTERM);

    std::string outArg;
    for (int i = 1; i + 1 < argc; ++i) {
        if (std::strcmp(argv[i], "--output") == 0 || std::strcmp(argv[i], "-o") == 0) {
            outArg = argv[i + 1];
            break;
        }
    }

    QFileInfo exeInfo(QString::fromLocal8Bit(argv[0]));
    QString pluginDir = exeInfo.absolutePath() + QStringLiteral("/qt-plugins");
    QByteArray existingPlugins = qgetenv("QT_PLUGIN_PATH");
    QByteArray newPluginPath = pluginDir.toUtf8();
    if (!existingPlugins.isEmpty()) {
        newPluginPath += ":" + existingPlugins;
    }

    qputenv("QT_QPA_PLATFORM", "wayland");
    qputenv("QT_PLUGIN_PATH", newPluginPath);
    qputenv("QT_WAYLAND_SHELL_INTEGRATION", "hade-layer-shell");
    if (!outArg.empty()) {
        qputenv("HADE_LAYER_OUTPUT", outArg.c_str());
    }
    qputenv("QTWEBENGINE_CHROMIUM_FLAGS",
            "--autoplay-policy=no-user-gesture-required --enable-webgl --ignore-gpu-blocklist");

    QWebEngineUrlScheme scheme("hadewp");
    scheme.setSyntax(QWebEngineUrlScheme::Syntax::Host);
    scheme.setFlags(QWebEngineUrlScheme::SecureScheme |
                    QWebEngineUrlScheme::LocalAccessAllowed |
                    QWebEngineUrlScheme::CorsEnabled |
                    QWebEngineUrlScheme::FetchApiAllowed |
                    QWebEngineUrlScheme::ContentSecurityPolicyIgnored);
    QWebEngineUrlScheme::registerScheme(scheme);

    QApplication app(argc, argv);
    QApplication::setApplicationName("hade-we-web");
    std::signal(SIGTERM, handleSignal);
    std::signal(SIGINT, handleSignal);

    QCommandLineParser parser;
    parser.addOption({{"u", "url"}, "HTML file path or URL", "url"});
    parser.addOption({{"o", "output"}, "Target Wayland output name", "output"});
    parser.addOption({{"p", "project"}, "Optional project.json path", "project"});
    parser.addOption({{"m", "muted"}, "Mute audio"});
    parser.addOption({{"f", "fps"}, "Target FPS hint", "fps", "30"});
    parser.process(app);

    const QString rawUrl = parser.value("url");
    if (rawUrl.isEmpty()) {
        std::fprintf(stderr, "Usage: hade-we-web --url <file_or_url> [--output <name>] [--project <project.json>] [--muted] [--fps 30]\n");
        return 2;
    }

    const QString outputName = parser.value("output");
    const QString projectPath = parser.value("project");
    const bool muted = parser.isSet("muted");
    const int fps = qBound(10, parser.value("fps").toInt(), 120);

    QUrl parsed = rawUrl.contains("://") ? QUrl(rawUrl) : QUrl::fromLocalFile(QFileInfo(rawUrl).absoluteFilePath());
    QUrl loadUrl = parsed;

    QWebEngineView view;
    view.setAttribute(Qt::WA_ShowWithoutActivating, true);
    view.setWindowFlags(Qt::FramelessWindowHint | Qt::WindowDoesNotAcceptFocus);

    if (parsed.isLocalFile()) {
        QFileInfo fi(parsed.toLocalFile());
        auto *handler = new WallpaperSchemeHandler(fi.absolutePath(), &view);
        view.page()->profile()->installUrlSchemeHandler("hadewp", handler);
        loadUrl = QUrl(QStringLiteral("hadewp://wallpaper/%1")
                           .arg(QString::fromUtf8(QUrl::toPercentEncoding(fi.fileName()))));
    }

    auto *settings = view.settings();
    settings->setAttribute(QWebEngineSettings::LocalContentCanAccessFileUrls, true);
    settings->setAttribute(QWebEngineSettings::LocalContentCanAccessRemoteUrls, true);
    settings->setAttribute(QWebEngineSettings::PlaybackRequiresUserGesture, false);
    settings->setAttribute(QWebEngineSettings::WebGLEnabled, true);
    settings->setAttribute(QWebEngineSettings::Accelerated2dCanvasEnabled, true);
    settings->setAttribute(QWebEngineSettings::ShowScrollBars, false);

    view.page()->setAudioMuted(muted);
    view.page()->setBackgroundColor(QColor("#141218"));

    QWebEngineScript shim;
    shim.setName("hade-we-api-shim");
    shim.setInjectionPoint(QWebEngineScript::DocumentCreation);
    shim.setWorldId(QWebEngineScript::MainWorld);
    shim.setRunsOnSubFrames(true);
    shim.setSourceCode(buildWeApiShim(projectPath, fps));
    view.page()->scripts().insert(shim);

    QScreen *targetScreen = QGuiApplication::primaryScreen();
    if (!outputName.isEmpty()) {
        for (QScreen *scr : QGuiApplication::screens()) {
            if (scr->name() == outputName) {
                targetScreen = scr;
                break;
            }
        }
    }
    if (targetScreen) {
        view.resize(targetScreen->size());
    } else {
        view.resize(1920, 1080);
    }

    view.load(loadUrl);
    view.show();

    return app.exec();
}
