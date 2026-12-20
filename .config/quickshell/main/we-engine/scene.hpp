#pragma once
#include "math_util.hpp"
#include "shader.hpp"
#include "texture.hpp"
#include "vfs.hpp"
#include <epoxy/gl.h>
#include <array>
#include <filesystem>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

struct FBO {
    GLuint fbo = 0;
    GLuint colorTex = 0;
    GLuint depthRbo = 0;
    int width = 0;
    int height = 0;

    ~FBO() { destroy(); }
    void destroy();
    bool create(int w, int h, bool withDepth = false, bool hdr = false);
};

enum class BlendMode {
    Normal = 0,
    Translucent = 1,
    Additive = 2,
    Screen = 3,
    Multiply = 4,
};

struct UniformValue {
    std::string name; // material key or glsl name
    std::array<float, 4> val = {0, 0, 0, 1};
    int comps = 1;
};

struct MaterialPass {
    std::string shaderName;
    BlendMode blend = BlendMode::Translucent;
    bool depthTest = false;
    bool depthWrite = false;
    bool noCull = true;
    std::unordered_map<std::string, int> combos;
    std::vector<UniformValue> constants;
    std::vector<std::string> textureNames;
    std::vector<std::shared_ptr<Texture>> textures;
    std::shared_ptr<ShaderProgram> program;

    // Effect pass FBO routing
    std::string targetFbo;
    std::vector<std::pair<int, std::string>> binds; // (slot, fboName or "previous")
};

struct EffectInstance {
    std::string name;
    bool visible = true;
    std::vector<MaterialPass> passes;
    std::unordered_map<std::string, int> fboScales; // fboName -> divisor (1, 2, 4...)
};

struct ImageObject {
    std::string name;
    bool visible = true;
    bool copyBackground = false;
    bool fullscreen = false;
    Vec3 origin = {960, 540, 0};
    Vec3 angles = {0, 0, 0};
    Vec3 scale = {1, 1, 1};
    Vec2 size = {0, 0};
    Vec2 parallaxDepth = {1, 1};
    Vec3 color = {1, 1, 1};
    float alpha = 1.0f;
    float brightness = 1.0f;
    MaterialPass basePass;
    std::vector<EffectInstance> effects;
    // Per-object ping-pong FBOs (created lazily only if effects exist)
    std::unique_ptr<FBO> ping;
    std::unique_ptr<FBO> pong;
    std::unordered_map<std::string, std::unique_ptr<FBO>> namedFbos;
};

struct Particle {
    Vec3 pos;
    Vec3 vel;
    Vec3 color;
    float alpha = 1.0f;
    float baseAlpha = 1.0f;
    float size = 16.0f;
    float baseSize = 16.0f;
    float rot = 0.0f;
    float rotVel = 0.0f;
    float age = 0.0f;
    float life = 4.0f;
    float phase = 0.0f;
    float frame = 0.0f;
};

struct ParticleSystem {
    std::string name;
    bool visible = true;
    Vec3 origin = {0, 0, 0};
    Vec3 scale = {1, 1, 1};
    Vec2 parallaxDepth = {1, 1};
    std::shared_ptr<Texture> texture;
    BlendMode blend = BlendMode::Additive;
    float overbright = 1.0f;
    int maxCount = 64;
    float rate = 12.0f;
    int instantCount = 0;
    bool boxEmitter = false;
    Vec3 emitterOrigin = {0, 0, 0};
    Vec3 distMax = {400, 400, 0};
    Vec3 distMin = {0, 0, 0};
    Vec3 directions = {1, 1, 0};
    float lifeMin = 2.0f, lifeMax = 5.0f;
    float sizeMin = 12.0f, sizeMax = 28.0f;
    Vec3 velMin = {-20, -20, 0}, velMax = {20, 20, 0};
    float turbInitSpeedMin = 0, turbInitSpeedMax = 0;
    Vec3 colorMin = {1, 1, 1}, colorMax = {1, 1, 1};
    float alphaMin = 0.5f, alphaMax = 1.0f;
    float rotMin = 0.0f, rotMax = 0.0f;
    float angVelMin = 0.0f, angVelMax = 0.0f;
    bool randomFrame = false;
    float animSpeed = 1.0f;

    // Operators
    Vec3 gravity = {0, 0, 0};
    float drag = 0.0f;
    float turbScale = 0.0f;
    float turbSpeed = 0.0f;
    float fadeInTime = 0.15f;
    float fadeOutTime = 0.80f;
    bool hasSizeChange = false;
    float sizeStart = 1.0f, sizeEnd = 1.0f;
    bool hasColorChange = false;
    Vec3 colorEnd = {1, 1, 1};
    float oscAlphaFreq = 0.0f, oscAlphaMin = 1.0f, oscAlphaMax = 1.0f;
    bool hasVortex = false;
    Vec3 vortexOrigin = {0, 0, 0};
    float vortexRadius = 500.0f, vortexSpeed = 0.0f;

    float spawnCarry = 0.0f;
    std::vector<Particle> particles;
};

struct SubMesh3D {
    GLuint vao = 0;
    GLuint vbo = 0;
    GLuint ibo = 0;
    GLsizei indexCount = 0;
    std::shared_ptr<Texture> albedo;
    bool hasTex = false;
    Vec3 tint = {1, 1, 1};
    float alpha = 1.0f;
    BlendMode blend = BlendMode::Normal;
    bool unlit = false;
    bool noCull = false;
    bool depthWrite = true;
    float metal = 0.25f;
    float rough = 0.65f;
    Vec2 scroll = {0, 0};

    ~SubMesh3D() {
        if (ibo) glDeleteBuffers(1, &ibo);
        if (vbo) glDeleteBuffers(1, &vbo);
        if (vao) glDeleteVertexArrays(1, &vao);
    }
};

struct MeshObject3D {
    std::string name;
    Vec3 origin = {0, 0, 0};
    Vec3 angles = {0, 0, 0};
    Vec3 scale = {1, 1, 1};
    Vec3 spin = {0, 0, 0};
    std::vector<std::unique_ptr<SubMesh3D>> submeshes;
};

struct Light3D {
    Vec3 pos = {0, 5, 5};
    Vec3 color = {1, 1, 1};
    float radius = 20.0f;
};

struct CameraKeyframe {
    Vec3 eye, center, up;
    float t = 0.0f;
};

struct CameraPath {
    float duration = 20.0f;
    std::vector<CameraKeyframe> keys;
};

class SceneRenderer {
public:
    SceneRenderer();
    ~SceneRenderer();

    bool load(const std::filesystem::path &projectOrPkg, const std::filesystem::path &assetsDir);
    void update(float dt);
    void render();

    GLuint outputTexture() const;
    int sceneWidth() const { return m_renderW; }
    int sceneHeight() const { return m_renderH; }
    bool isLoaded() const { return m_loaded; }

private:
    void initQuadGeometry();
    void loadParticleTree(const std::string &partPath, const Vec3 &origin, const Vec3 &scale,
                          const Vec2 &parallax, const Vec3 &tint, float alpha, int depth);
    void parseMaterialPass(const std::string &matPath, MaterialPass &pass,
                           const std::unordered_map<std::string, Vec3> &userColors);
    void compilePass(MaterialPass &pass, bool hasPrevSlot0,
                     const std::shared_ptr<Texture> &slot0Tex);
    void render2D();
    void render3D();
    void renderParticles(const Mat4 &viewProj, const Vec3 &camRight, const Vec3 &camUp,
                         const Vec2 &camOff);
    void applyBloom();
    void setBlendState(BlendMode mode);
    void spawnParticle(ParticleSystem &ps, bool prewarm);

    VFS m_vfs;
    std::unique_ptr<TextureManager> m_texMgr;
    std::unique_ptr<ShaderManager> m_shMgr;

    bool m_loaded = false;
    bool m_is3D = false;
    float m_time = 0.0f;

    float m_orthoW = 1920.0f;
    float m_orthoH = 1080.0f;
    int m_renderW = 1920;
    int m_renderH = 1080;

    Vec3 m_clearColor = {0.06f, 0.06f, 0.08f};
    Vec3 m_ambientColor = {0.2f, 0.2f, 0.22f};
    Vec3 m_skyColor = {0.38f, 0.40f, 0.46f};

    bool m_bloom = false;
    float m_bloomStrength = 0.35f;
    float m_bloomThreshold = 0.65f;

    bool m_parallax = false;
    float m_parallaxAmount = 0.5f;
    Vec2 m_camOffset = {0, 0};

    // 3D Camera
    Vec3 m_camEye = {0, 1, 4};
    Vec3 m_camCenter = {0, 0, 0};
    Vec3 m_camUp = {0, 1, 0};
    float m_camFov = 48.0f;
    std::vector<CameraPath> m_camPaths;
    std::vector<Light3D> m_lights;

    // Scene entities (preserving draw order via item list)
    enum class DrawKind { Image, Particle };
    struct DrawItem { DrawKind kind; size_t idx; };
    std::vector<DrawItem> m_drawOrder;
    std::vector<std::unique_ptr<ImageObject>> m_images;
    std::vector<std::unique_ptr<ParticleSystem>> m_particles;
    std::vector<std::unique_ptr<MeshObject3D>> m_meshes3D;

    // Shared GL resources
    GLuint m_quadVao = 0, m_quadVbo = 0;       // centered [-0.5..0.5] quad with UV
    GLuint m_fsVao = 0, m_fsVbo = 0;           // fullscreen [-1..1] quad with UV
    GLuint m_partVao = 0, m_partQuadVbo = 0, m_partInstVbo = 0;

    FBO m_sceneFbo;
    FBO m_copyFbo;
    FBO m_bloomA;
    FBO m_bloomB;
    FBO m_finalFbo;
};
