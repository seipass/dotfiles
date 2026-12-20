#pragma once
#include "vfs.hpp"
#include <epoxy/gl.h>
#include <array>
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

struct ShaderUniformMeta {
    std::string glslName;     // e.g. g_Speed
    std::string glslType;     // float, vec2, vec3, vec4, int, sampler2D
    std::string materialKey;  // lowercase "material"
    std::string labelKey;     // lowercase "label"
    std::string comboName;    // optional "combo"
    std::string defaultTex;   // optional default texture path for sampler2D
    bool formatCombo = false; // "formatcombo": true
    int samplerSlot = -1;     // 0..7 for g_Texture0..7
    bool hasDefault = false;
    std::array<float, 4> defaultVal = {0, 0, 0, 1};
    int defaultComponents = 1;
};

struct ShaderProgram {
    GLuint program = 0;
    std::string name;
    std::vector<ShaderUniformMeta> uniforms;
    std::unordered_map<std::string, GLint> locCache;
    std::unordered_map<std::string, std::string> materialToGlsl; // lowercase material/label -> glslName

    ~ShaderProgram() {
        if (program) glDeleteProgram(program);
    }

    GLint loc(const std::string &uname);
    void setFloat(const std::string &uname, float v);
    void setInt(const std::string &uname, int v);
    void setVec2(const std::string &uname, float x, float y);
    void setVec3(const std::string &uname, float x, float y, float z);
    void setVec4(const std::string &uname, float x, float y, float z, float w);
    void setMat4(const std::string &uname, const float *m16);
    void setMat3(const std::string &uname, const float *m9);
};

class ShaderManager {
public:
    explicit ShaderManager(const VFS &vfs);

    // Inspect shader metadata (defaults, combos, default textures) before compiling
    void inspectMetadata(const std::string &shaderName,
                         std::unordered_map<std::string, int> &defaultCombos,
                         std::vector<ShaderUniformMeta> &uniforms);

    std::shared_ptr<ShaderProgram> compile(const std::string &shaderName,
                                           const std::unordered_map<std::string, int> &combos);

    // Built-in utility programs
    std::shared_ptr<ShaderProgram> blitProgram();
    std::shared_ptr<ShaderProgram> fallbackLayerProgram();
    std::shared_ptr<ShaderProgram> particleProgram();
    std::shared_ptr<ShaderProgram> mesh3dProgram();
    std::shared_ptr<ShaderProgram> bloomBrightProgram();
    std::shared_ptr<ShaderProgram> bloomBlurProgram();
    std::shared_ptr<ShaderProgram> bloomCombineProgram();

private:
    std::string loadAndPreprocess(const std::string &path, int depth,
                                  std::unordered_set<std::string> &included,
                                  std::unordered_map<std::string, int> &defaultCombos,
                                  std::vector<ShaderUniformMeta> &uniforms);
    std::string transpile(const std::string &src, bool isFrag,
                          const std::unordered_map<std::string, int> &combos);
    static GLuint compileStage(GLenum type, const std::string &code, const std::string &label);
    static std::shared_ptr<ShaderProgram> linkRaw(const std::string &name,
                                                  const std::string &vsCode,
                                                  const std::string &fsCode);

    const VFS &m_vfs;
    std::unordered_map<std::string, std::shared_ptr<ShaderProgram>> m_cache;
    std::shared_ptr<ShaderProgram> m_blit;
    std::shared_ptr<ShaderProgram> m_fallback;
    std::shared_ptr<ShaderProgram> m_particle;
    std::shared_ptr<ShaderProgram> m_mesh3d;
    std::shared_ptr<ShaderProgram> m_bloomBright;
    std::shared_ptr<ShaderProgram> m_bloomBlur;
    std::shared_ptr<ShaderProgram> m_bloomCombine;
};
