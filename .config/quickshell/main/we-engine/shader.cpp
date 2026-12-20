#include "shader.hpp"
#include <yyjson.h>
#include <algorithm>
#include <cctype>
#include <cstdio>
#include <sstream>

namespace {

std::string toLower(std::string s) {
    for (char &c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string trim(const std::string &s) {
    size_t a = 0;
    while (a < s.size() && std::isspace(static_cast<unsigned char>(s[a]))) ++a;
    size_t b = s.size();
    while (b > a && std::isspace(static_cast<unsigned char>(s[b - 1]))) --b;
    return s.substr(a, b - a);
}

bool isIdentChar(char c) {
    return std::isalnum(static_cast<unsigned char>(c)) || c == '_';
}

std::string replaceWord(const std::string &src, const std::string &from, const std::string &to) {
    if (from.empty()) return src;
    std::string out;
    out.reserve(src.size() + 64);
    size_t i = 0;
    while (i < src.size()) {
        if (i + from.size() <= src.size() &&
            src.compare(i, from.size(), from) == 0 &&
            (i == 0 || !isIdentChar(src[i - 1])) &&
            (i + from.size() == src.size() || !isIdentChar(src[i + from.size()]))) {
            out += to;
            i += from.size();
        } else {
            out.push_back(src[i++]);
        }
    }
    return out;
}

void parseDefaultVal(yyjson_val *dv, std::array<float, 4> &out, int &comps, bool &has) {
    if (!dv) return;
    if (yyjson_is_num(dv)) {
        out[0] = static_cast<float>(yyjson_get_num(dv));
        comps = 1;
        has = true;
    } else if (yyjson_is_bool(dv)) {
        out[0] = yyjson_get_bool(dv) ? 1.0f : 0.0f;
        comps = 1;
        has = true;
    } else if (yyjson_is_str(dv)) {
        const char *s = yyjson_get_str(dv);
        std::istringstream iss(s ? s : "");
        float v = 0;
        int n = 0;
        while (n < 4 && (iss >> v)) {
            out[n++] = v;
        }
        if (n > 0) {
            comps = n;
            has = true;
        }
    }
}

void parseShaderMetadataLine(const std::string &line,
                             std::unordered_map<std::string, int> &defaultCombos,
                             std::vector<ShaderUniformMeta> &uniforms) {
    std::string t = trim(line);
    // 1. // [COMBO] {...}
    size_t cpos = t.find("[COMBO]");
    if (cpos != std::string::npos && t.rfind("//", 0) == 0) {
        size_t jstart = t.find('{', cpos);
        if (jstart != std::string::npos) {
            yyjson_doc *doc = yyjson_read(t.c_str() + jstart, t.size() - jstart, 0);
            if (doc) {
                yyjson_val *root = yyjson_doc_get_root(doc);
                yyjson_val *cname = yyjson_obj_get(root, "combo");
                yyjson_val *defv = yyjson_obj_get(root, "default");
                if (cname && yyjson_is_str(cname)) {
                    int dv = 0;
                    if (defv && yyjson_is_num(defv)) dv = static_cast<int>(yyjson_get_num(defv));
                    else if (defv && yyjson_is_bool(defv)) dv = yyjson_get_bool(defv) ? 1 : 0;
                    std::string key = yyjson_get_str(cname);
                    if (defaultCombos.find(key) == defaultCombos.end())
                        defaultCombos[key] = dv;
                }
                yyjson_doc_free(doc);
            }
        }
        return;
    }

    // 2. uniform <type> <name>; // {...}
    if (t.rfind("uniform ", 0) == 0) {
        size_t semi = t.find(';');
        if (semi == std::string::npos) return;
        std::string decl = trim(t.substr(8, semi - 8));
        // Strip qualifiers like highp/mediump/lowp
        std::istringstream iss(decl);
        std::string tok1, tok2;
        iss >> tok1 >> tok2;
        if (tok1 == "highp" || tok1 == "mediump" || tok1 == "lowp") {
            tok1 = tok2;
            iss >> tok2;
        }
        if (tok1.empty() || tok2.empty()) return;
        // Strip array suffix [N]
        size_t br = tok2.find('[');
        if (br != std::string::npos) tok2 = tok2.substr(0, br);

        ShaderUniformMeta meta;
        meta.glslType = tok1;
        meta.glslName = tok2;
        if (tok1 == "sampler2D" && tok2.rfind("g_Texture", 0) == 0 && tok2.size() >= 10 &&
            std::isdigit(static_cast<unsigned char>(tok2[9]))) {
            meta.samplerSlot = tok2[9] - '0';
        }

        size_t comment = t.find("//", semi);
        if (comment != std::string::npos) {
            size_t jstart = t.find('{', comment);
            if (jstart != std::string::npos) {
                yyjson_doc *doc = yyjson_read(t.c_str() + jstart, t.size() - jstart, 0);
                if (doc) {
                    yyjson_val *root = yyjson_doc_get_root(doc);
                    if (yyjson_val *m = yyjson_obj_get(root, "material"); m && yyjson_is_str(m))
                        meta.materialKey = toLower(yyjson_get_str(m));
                    if (yyjson_val *l = yyjson_obj_get(root, "label"); l && yyjson_is_str(l))
                        meta.labelKey = toLower(yyjson_get_str(l));
                    if (yyjson_val *cb = yyjson_obj_get(root, "combo"); cb && yyjson_is_str(cb))
                        meta.comboName = yyjson_get_str(cb);
                    if (yyjson_val *fc = yyjson_obj_get(root, "formatcombo"); fc && yyjson_is_bool(fc))
                        meta.formatCombo = yyjson_get_bool(fc);
                    if (yyjson_val *dv = yyjson_obj_get(root, "default")) {
                        if (tok1 == "sampler2D" && yyjson_is_str(dv)) {
                            meta.defaultTex = yyjson_get_str(dv);
                        } else {
                            parseDefaultVal(dv, meta.defaultVal, meta.defaultComponents, meta.hasDefault);
                        }
                    }
                    yyjson_doc_free(doc);
                }
            }
        }
        // Avoid duplicates
        for (auto &ex : uniforms) {
            if (ex.glslName == meta.glslName) {
                if (ex.materialKey.empty()) ex.materialKey = meta.materialKey;
                if (ex.labelKey.empty()) ex.labelKey = meta.labelKey;
                if (ex.comboName.empty()) ex.comboName = meta.comboName;
                if (ex.defaultTex.empty()) ex.defaultTex = meta.defaultTex;
                if (!ex.hasDefault && meta.hasDefault) {
                    ex.hasDefault = true;
                    ex.defaultVal = meta.defaultVal;
                    ex.defaultComponents = meta.defaultComponents;
                }
                return;
            }
        }
        uniforms.push_back(std::move(meta));
    }
}

const char *WE_GLSL_PREAMBLE_COMMON = R"GLSL(
#define GLSL 1
#define HLSL 0
#define SHADERVERSION 33
#define PLATFORM_ANDROID 0
#define FORMAT_RGBA8888 0
#define FORMAT_RGB888 1
#define FORMAT_RGB565 2
#define FORMAT_ETC1_RGB8 3
#define FORMAT_DXT5 4
#define FORMAT_ETC2_RGBA8 5
#define FORMAT_DXT3 6
#define FORMAT_DXT1 7
#define FORMAT_RG88 8
#define FORMAT_R8 9
#define FORMAT_RG1616F 10
#define FORMAT_R16F 11
#define FORMAT_BC7 12
#define CAST2(x) vec2(x)
#define CAST3(x) vec3(x)
#define CAST4(x) vec4(x)
#define CAST3X3(x) mat3(x)
#define CAST4X4(x) mat4(x)
#define frac fract
#define saturate(x) clamp((x), 0.0, 1.0)
#define lerp mix
#define atan2 atan
#define rsqrt inversesqrt
#define ddx dFdx
#define ddy dFdy
#define clip(x) if ((x) < 0.0) discard
#define texSample2D texture
#define texSample2DLod textureLod
#define texSample2DProj textureProj
#define texSample2DGrad textureGrad
#define texture2D texture
#define texture2DLod textureLod
#define texture2DProj textureProj
#define DECLARE_SAMPLER2D_PARAMETER(x) sampler2D x
#define PASS_SAMPLER2D_PARAMETER(x) x

vec4 mul(vec4 v, mat4 m) { return m * v; }
vec4 mul(mat4 m, vec4 v) { return m * v; }
mat4 mul(mat4 a, mat4 b) { return b * a; }
vec3 mul(vec3 v, mat3 m) { return m * v; }
vec3 mul(mat3 m, vec3 v) { return transpose(m) * v; }
mat3 mul(mat3 a, mat3 b) { return b * a; }
vec2 mul(vec2 v, mat2 m) { return m * v; }
vec2 mul(mat2 m, vec2 v) { return m * v; }
vec3 mul(vec4 v, mat4x3 m) {
    return vec3(
        dot(v, vec4(m[0].x, m[1].x, m[2].x, m[3].x)),
        dot(v, vec4(m[0].y, m[1].y, m[2].y, m[3].y)),
        dot(v, vec4(m[0].z, m[1].z, m[2].z, m[3].z))
    );
}
)GLSL";

} // namespace

GLint ShaderProgram::loc(const std::string &uname) {
    auto it = locCache.find(uname);
    if (it != locCache.end()) return it->second;
    GLint l = glGetUniformLocation(program, uname.c_str());
    locCache[uname] = l;
    return l;
}
void ShaderProgram::setFloat(const std::string &u, float v) { GLint l = loc(u); if (l >= 0) glUniform1f(l, v); }
void ShaderProgram::setInt(const std::string &u, int v) { GLint l = loc(u); if (l >= 0) glUniform1i(l, v); }
void ShaderProgram::setVec2(const std::string &u, float x, float y) { GLint l = loc(u); if (l >= 0) glUniform2f(l, x, y); }
void ShaderProgram::setVec3(const std::string &u, float x, float y, float z) { GLint l = loc(u); if (l >= 0) glUniform3f(l, x, y, z); }
void ShaderProgram::setVec4(const std::string &u, float x, float y, float z, float w) { GLint l = loc(u); if (l >= 0) glUniform4f(l, x, y, z, w); }
void ShaderProgram::setMat4(const std::string &u, const float *m16) { GLint l = loc(u); if (l >= 0) glUniformMatrix4fv(l, 1, GL_FALSE, m16); }
void ShaderProgram::setMat3(const std::string &u, const float *m9) { GLint l = loc(u); if (l >= 0) glUniformMatrix3fv(l, 1, GL_FALSE, m9); }

ShaderManager::ShaderManager(const VFS &vfs) : m_vfs(vfs) {}

std::string ShaderManager::loadAndPreprocess(const std::string &path, int depth,
                                             std::unordered_set<std::string> &included,
                                             std::unordered_map<std::string, int> &defaultCombos,
                                             std::vector<ShaderUniformMeta> &uniforms) {
    if (depth > 12) return "";
    std::string text;
    std::vector<std::string> cands = {
        path,
        "shaders/" + path,
        "shaders/effects/" + path,
    };
    std::string resolved;
    for (const auto &c : cands) {
        if (m_vfs.readText(c, text)) {
            resolved = toLower(VFS::normalize(c));
            break;
        }
    }
    if (resolved.empty()) return "";
    if (depth > 0 && included.count(resolved)) return "";
    if (depth > 0) included.insert(resolved);

    std::istringstream iss(text);
    std::string line;
    std::string out;
    out.reserve(text.size() + 256);

    while (std::getline(iss, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        std::string t = trim(line);
        if (t.rfind("#version", 0) == 0) continue;
        if (t.rfind("#include", 0) == 0) {
            size_t q1 = t.find('"');
            size_t q2 = (q1 != std::string::npos) ? t.find('"', q1 + 1) : std::string::npos;
            if (q1 != std::string::npos && q2 != std::string::npos) {
                std::string inc = t.substr(q1 + 1, q2 - q1 - 1);
                out += "\n// begin include " + inc + "\n";
                out += loadAndPreprocess(inc, depth + 1, included, defaultCombos, uniforms);
                out += "\n// end include " + inc + "\n";
                continue;
            }
        }
        parseShaderMetadataLine(line, defaultCombos, uniforms);
        out += line;
        out.push_back('\n');
    }
    return out;
}

std::string ShaderManager::transpile(const std::string &src, bool isFrag,
                                     const std::unordered_map<std::string, int> &combos) {
    std::string hdr = "#version 330 core\n";
    hdr += WE_GLSL_PREAMBLE_COMMON;
    for (const auto &kv : combos) {
        hdr += "#define " + kv.first + " " + std::to_string(kv.second) + "\n";
    }
    if (isFrag) {
        hdr += "layout(location = 0) out vec4 _we_fragColor;\n";
    }

    // Rewrite line-by-line for attribute/varying, strip comments for keyword replacement
    std::istringstream iss(src);
    std::string line;
    std::string body;
    body.reserve(src.size() + 512);
    while (std::getline(iss, line)) {
        // Split inline // comment so we don't mutate comments
        size_t cpos = line.find("//");
        std::string code = (cpos == std::string::npos) ? line : line.substr(0, cpos);
        std::string t = trim(code);

        if (t.rfind("#", 0) != 0) {
            if (!isFrag) {
                code = replaceWord(code, "attribute", "in");
                code = replaceWord(code, "varying", "out");
            } else {
                code = replaceWord(code, "varying", "in");
                code = replaceWord(code, "gl_FragColor", "_we_fragColor");
            }
            // Guard GLSL 400+ reserved keyword `sample` used in official WE shaders (e.g. godrays)
            code = replaceWord(code, "sample", "_we_sample");
            code = replaceWord(code, "smooth", "_we_smooth");
        }
        body += code;
        body.push_back('\n');
    }
    return hdr + body;
}

void ShaderManager::inspectMetadata(const std::string &shaderName,
                                    std::unordered_map<std::string, int> &defaultCombos,
                                    std::vector<ShaderUniformMeta> &uniforms) {
    std::unordered_set<std::string> incV, incF;
    loadAndPreprocess(shaderName + ".vert", 0, incV, defaultCombos, uniforms);
    loadAndPreprocess(shaderName + ".frag", 0, incF, defaultCombos, uniforms);
}

GLuint ShaderManager::compileStage(GLenum type, const std::string &code, const std::string &label) {
    GLuint s = glCreateShader(type);
    const char *ptr = code.c_str();
    glShaderSource(s, 1, &ptr, nullptr);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        GLint len = 0;
        glGetShaderiv(s, GL_INFO_LOG_LENGTH, &len);
        std::string log(std::max(1, len), '\0');
        glGetShaderInfoLog(s, len, nullptr, log.data());
        std::fprintf(stderr, "[we-shader] compile failed (%s): %s\n", label.c_str(), log.c_str());
        glDeleteShader(s);
        return 0;
    }
    return s;
}

std::shared_ptr<ShaderProgram> ShaderManager::linkRaw(const std::string &name,
                                                      const std::string &vsCode,
                                                      const std::string &fsCode) {
    GLuint vs = compileStage(GL_VERTEX_SHADER, vsCode, name + ".vert");
    if (!vs) return nullptr;
    GLuint fs = compileStage(GL_FRAGMENT_SHADER, fsCode, name + ".frag");
    if (!fs) { glDeleteShader(vs); return nullptr; }

    GLuint prog = glCreateProgram();
    glAttachShader(prog, vs);
    glAttachShader(prog, fs);
    // Standard WE vertex attribute bindings
    glBindAttribLocation(prog, 0, "a_Position");
    glBindAttribLocation(prog, 1, "a_TexCoord");
    glBindAttribLocation(prog, 2, "a_Normal");
    glBindAttribLocation(prog, 3, "a_Tangent4");
    glBindAttribLocation(prog, 4, "a_Color");
    glLinkProgram(prog);
    glDeleteShader(vs);
    glDeleteShader(fs);

    GLint ok = 0;
    glGetProgramiv(prog, GL_LINK_STATUS, &ok);
    if (!ok) {
        GLint len = 0;
        glGetProgramiv(prog, GL_INFO_LOG_LENGTH, &len);
        std::string log(std::max(1, len), '\0');
        glGetProgramInfoLog(prog, len, nullptr, log.data());
        std::fprintf(stderr, "[we-shader] link failed (%s): %s\n", name.c_str(), log.c_str());
        glDeleteProgram(prog);
        return nullptr;
    }

    auto sp = std::make_shared<ShaderProgram>();
    sp->program = prog;
    sp->name = name;
    return sp;
}

std::shared_ptr<ShaderProgram> ShaderManager::compile(const std::string &shaderName,
                                                      const std::unordered_map<std::string, int> &combos) {
    // Build deterministic cache key
    std::vector<std::pair<std::string, int>> sorted(combos.begin(), combos.end());
    std::sort(sorted.begin(), sorted.end());
    std::string key = toLower(shaderName);
    for (const auto &kv : sorted) {
        key += "|" + kv.first + "=" + std::to_string(kv.second);
    }
    auto it = m_cache.find(key);
    if (it != m_cache.end()) return it->second;

    std::unordered_map<std::string, int> defCombos;
    std::vector<ShaderUniformMeta> uniforms;
    std::unordered_set<std::string> incV, incF;
    std::string rawV = loadAndPreprocess(shaderName + ".vert", 0, incV, defCombos, uniforms);
    std::string rawF = loadAndPreprocess(shaderName + ".frag", 0, incF, defCombos, uniforms);

    if (rawV.empty() || rawF.empty()) {
        std::fprintf(stderr, "[we-shader] missing shader files for '%s'\n", shaderName.c_str());
        m_cache[key] = nullptr;
        return nullptr;
    }

    // Merge defaults + overrides
    std::unordered_map<std::string, int> merged = defCombos;
    for (const auto &kv : combos) merged[kv.first] = kv.second;

    std::string vs = transpile(rawV, false, merged);
    std::string fs = transpile(rawF, true, merged);
    auto prog = linkRaw(shaderName, vs, fs);
    if (prog) {
        prog->uniforms = std::move(uniforms);
        for (const auto &u : prog->uniforms) {
            if (!u.materialKey.empty()) prog->materialToGlsl[u.materialKey] = u.glslName;
            if (!u.labelKey.empty()) prog->materialToGlsl[u.labelKey] = u.glslName;
            prog->materialToGlsl[toLower(u.glslName)] = u.glslName;
        }
    }
    m_cache[key] = prog;
    return prog;
}

std::shared_ptr<ShaderProgram> ShaderManager::blitProgram() {
    if (m_blit) return m_blit;
    const char *vs = R"GLSL(
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aUv;
uniform vec4 uUvRect;
out vec2 vUv;
void main() {
    gl_Position = vec4(aPos, 0.0, 1.0);
    vUv = uUvRect.xy + aUv * uUvRect.zw;
}
)GLSL";
    const char *fs = R"GLSL(
#version 330 core
in vec2 vUv;
uniform sampler2D uTex;
layout(location = 0) out vec4 fragColor;
void main() {
    fragColor = texture(uTex, vUv);
}
)GLSL";
    m_blit = linkRaw("builtin_blit", vs, fs);
    return m_blit;
}

std::shared_ptr<ShaderProgram> ShaderManager::fallbackLayerProgram() {
    if (m_fallback) return m_fallback;
    const char *vs = R"GLSL(
#version 330 core
layout(location = 0) in vec3 a_Position;
layout(location = 1) in vec2 a_TexCoord;
uniform mat4 g_ModelViewProjectionMatrix;
uniform vec4 g_Texture0Rotation;
uniform vec2 g_Texture0Translation;
uniform int uSprite;
out vec2 vUv;
void main() {
    gl_Position = g_ModelViewProjectionMatrix * vec4(a_Position, 1.0);
    if (uSprite != 0)
        vUv = g_Texture0Translation + a_TexCoord.x * g_Texture0Rotation.xy + a_TexCoord.y * g_Texture0Rotation.zw;
    else
        vUv = a_TexCoord;
}
)GLSL";
    const char *fs = R"GLSL(
#version 330 core
in vec2 vUv;
uniform sampler2D g_Texture0;
uniform vec4 g_Color4;
uniform float g_UserAlpha;
uniform float g_Brightness;
layout(location = 0) out vec4 fragColor;
void main() {
    vec4 c = texture(g_Texture0, vUv);
    c.rgb *= g_Color4.rgb * g_Brightness;
    c.a *= g_Color4.a * g_UserAlpha;
    fragColor = c;
}
)GLSL";
    m_fallback = linkRaw("builtin_fallback", vs, fs);
    return m_fallback;
}

std::shared_ptr<ShaderProgram> ShaderManager::particleProgram() {
    if (m_particle) return m_particle;
    const char *vs = R"GLSL(
#version 330 core
layout(location = 0) in vec2 aQuadPos;
layout(location = 1) in vec2 aQuadUv;
layout(location = 2) in vec4 aInstPosRot;   // xyz = pos, w = rotation rad
layout(location = 3) in vec4 aInstSizeUv;   // x = size, y = frameIdx (unused), zw = unused
layout(location = 4) in vec4 aInstColor;    // rgba
layout(location = 5) in vec4 aInstUvRect;   // xy = offset, zw = size
uniform mat4 uViewProj;
uniform vec3 uCamRight;
uniform vec3 uCamUp;
out vec2 vUv;
out vec4 vColor;
void main() {
    float c = cos(aInstPosRot.w);
    float s = sin(aInstPosRot.w);
    vec2 r = vec2(aQuadPos.x * c - aQuadPos.y * s, aQuadPos.x * s + aQuadPos.y * c) * aInstSizeUv.x;
    vec3 wp = aInstPosRot.xyz + uCamRight * r.x + uCamUp * r.y;
    gl_Position = uViewProj * vec4(wp, 1.0);
    vUv = aInstUvRect.xy + aQuadUv * aInstUvRect.zw;
    vColor = aInstColor;
}
)GLSL";
    const char *fs = R"GLSL(
#version 330 core
in vec2 vUv;
in vec4 vColor;
uniform sampler2D uTex;
uniform int uHasTex;
uniform int uTexFormat;
uniform float uOverbright;
layout(location = 0) out vec4 fragColor;
void main() {
    vec4 tex = vec4(1.0);
    if (uHasTex != 0) {
        tex = texture(uTex, vUv);
        if (uTexFormat == 8) tex = vec4(tex.r, tex.r, tex.r, tex.g);
        else if (uTexFormat == 9) tex = vec4(1.0, 1.0, 1.0, tex.r);
    } else {
        float d = length(vUv - vec2(0.5)) * 2.0;
        tex = vec4(1.0, 1.0, 1.0, clamp(1.0 - d * d, 0.0, 1.0));
    }
    vec4 col = tex * vColor;
    col.rgb *= uOverbright;
    if (col.a < 0.004) discard;
    fragColor = col;
}
)GLSL";
    m_particle = linkRaw("builtin_particle", vs, fs);
    return m_particle;
}

std::shared_ptr<ShaderProgram> ShaderManager::mesh3dProgram() {
    if (m_mesh3d) return m_mesh3d;
    const char *vs = R"GLSL(
#version 330 core
layout(location = 0) in vec3 a_Position;
layout(location = 1) in vec2 a_TexCoord;
layout(location = 2) in vec3 a_Normal;
uniform mat4 uModel;
uniform mat4 uViewProj;
uniform mat3 uNormalMat;
out vec3 vWorldPos;
out vec3 vNormal;
out vec2 vUv;
void main() {
    vec4 wp = uModel * vec4(a_Position, 1.0);
    vWorldPos = wp.xyz;
    vNormal = normalize(uNormalMat * a_Normal);
    vUv = a_TexCoord;
    gl_Position = uViewProj * wp;
}
)GLSL";
    const char *fs = R"GLSL(
#version 330 core
in vec3 vWorldPos;
in vec3 vNormal;
in vec2 vUv;
uniform sampler2D uAlbedo;
uniform int uHasTex;
uniform vec3 uTint;
uniform float uAlpha;
uniform int uUnlit;
uniform float uMetal;
uniform float uRough;
uniform float uTime;
uniform vec2 uScroll;
uniform vec3 uCamPos;
uniform vec3 uAmbient;
uniform vec3 uSkyColor;
uniform int uLightCount;
uniform vec3 uLightPos[4];
uniform vec3 uLightColor[4];
uniform float uLightRadius[4];
layout(location = 0) out vec4 fragColor;
void main() {
    vec2 uv = vUv + uScroll * uTime;
    vec4 tc = uHasTex != 0 ? texture(uAlbedo, uv) : vec4(1.0);
    vec3 base = tc.rgb * uTint;
    float alpha = tc.a * uAlpha;
    if (alpha < 0.01) discard;
    if (uUnlit != 0) {
        fragColor = vec4(base, alpha);
        return;
    }
    vec3 N = normalize(gl_FrontFacing ? vNormal : -vNormal);
    vec3 V = normalize(uCamPos - vWorldPos);
    float hemi = N.y * 0.5 + 0.5;
    vec3 lit = base * (uAmbient + mix(uAmbient * 0.6 + vec3(0.08), uSkyColor + vec3(0.22), hemi));
    float shininess = mix(96.0, 12.0, clamp(uRough, 0.05, 1.0));
    float specStr = mix(0.25, 0.85, clamp(uMetal, 0.0, 1.0));
    for (int i = 0; i < 4; ++i) {
        if (i >= uLightCount) break;
        vec3 Lv = uLightPos[i] - vWorldPos;
        float dist = length(Lv);
        vec3 L = Lv / max(dist, 0.0001);
        float att = clamp(1.0 - dist / max(uLightRadius[i], 0.5), 0.0, 1.0);
        att = att * att;
        float ndl = max(dot(N, L), 0.0);
        vec3 H = normalize(L + V);
        float spec = pow(max(dot(N, H), 0.0), shininess) * specStr;
        lit += (base * ndl + vec3(spec)) * uLightColor[i] * att;
    }
    float rim = pow(1.0 - max(dot(N, V), 0.0), 3.0) * 0.16;
    lit += (uSkyColor + vec3(0.18)) * rim;
    lit = lit / (lit + vec3(0.85)) * 1.15;
    fragColor = vec4(lit, alpha);
}
)GLSL";
    m_mesh3d = linkRaw("builtin_mesh3d", vs, fs);
    return m_mesh3d;
}

std::shared_ptr<ShaderProgram> ShaderManager::bloomBrightProgram() {
    if (m_bloomBright) return m_bloomBright;
    const char *vs = R"GLSL(
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aUv;
out vec2 vUv;
void main() { gl_Position = vec4(aPos, 0.0, 1.0); vUv = aUv; }
)GLSL";
    const char *fs = R"GLSL(
#version 330 core
in vec2 vUv;
uniform sampler2D uTex;
uniform float uThreshold;
layout(location = 0) out vec4 fragColor;
void main() {
    vec3 c = texture(uTex, vUv).rgb;
    float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
    float w = smoothstep(uThreshold, uThreshold + 0.25, lum);
    fragColor = vec4(c * w, 1.0);
}
)GLSL";
    m_bloomBright = linkRaw("builtin_bloom_bright", vs, fs);
    return m_bloomBright;
}

std::shared_ptr<ShaderProgram> ShaderManager::bloomBlurProgram() {
    if (m_bloomBlur) return m_bloomBlur;
    const char *vs = R"GLSL(
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aUv;
out vec2 vUv;
void main() { gl_Position = vec4(aPos, 0.0, 1.0); vUv = aUv; }
)GLSL";
    const char *fs = R"GLSL(
#version 330 core
in vec2 vUv;
uniform sampler2D uTex;
uniform vec2 uStep;
layout(location = 0) out vec4 fragColor;
void main() {
    vec3 acc = texture(uTex, vUv).rgb * 0.227027;
    acc += texture(uTex, vUv + uStep * 1.384615).rgb * 0.316216;
    acc += texture(uTex, vUv - uStep * 1.384615).rgb * 0.316216;
    acc += texture(uTex, vUv + uStep * 3.230769).rgb * 0.070270;
    acc += texture(uTex, vUv - uStep * 3.230769).rgb * 0.070270;
    fragColor = vec4(acc, 1.0);
}
)GLSL";
    m_bloomBlur = linkRaw("builtin_bloom_blur", vs, fs);
    return m_bloomBlur;
}

std::shared_ptr<ShaderProgram> ShaderManager::bloomCombineProgram() {
    if (m_bloomCombine) return m_bloomCombine;
    const char *vs = R"GLSL(
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aUv;
out vec2 vUv;
void main() { gl_Position = vec4(aPos, 0.0, 1.0); vUv = aUv; }
)GLSL";
    const char *fs = R"GLSL(
#version 330 core
in vec2 vUv;
uniform sampler2D uScene;
uniform sampler2D uBloom;
uniform float uStrength;
layout(location = 0) out vec4 fragColor;
void main() {
    vec4 base = texture(uScene, vUv);
    vec3 glow = texture(uBloom, vUv).rgb * uStrength;
    fragColor = vec4(base.rgb + glow, 1.0);
}
)GLSL";
    m_bloomCombine = linkRaw("builtin_bloom_combine", vs, fs);
    return m_bloomCombine;
}
