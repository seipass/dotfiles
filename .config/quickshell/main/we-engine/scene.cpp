#include "scene.hpp"
#include <yyjson.h>
#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <sstream>

namespace fs = std::filesystem;

namespace {

std::string toLower(std::string s) {
    for (char &c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

yyjson_doc *parseJsonLenient(const std::string &raw) {
    if (raw.empty()) return nullptr;
    yyjson_read_flag flags = YYJSON_READ_ALLOW_TRAILING_COMMAS | YYJSON_READ_ALLOW_COMMENTS;
    return yyjson_read(raw.c_str(), raw.size(), flags);
}

yyjson_val *unwrapVal(yyjson_val *v) {
    if (v && yyjson_is_obj(v)) {
        if (yyjson_val *inner = yyjson_obj_get(v, "value")) return inner;
    }
    return v;
}

float jNum(yyjson_val *v, float def = 0.0f) {
    v = unwrapVal(v);
    if (!v) return def;
    if (yyjson_is_num(v)) return static_cast<float>(yyjson_get_num(v));
    if (yyjson_is_bool(v)) return yyjson_get_bool(v) ? 1.0f : 0.0f;
    if (yyjson_is_str(v)) {
        const char *s = yyjson_get_str(v);
        if (s && *s) {
            char *end = nullptr;
            float f = std::strtof(s, &end);
            if (end != s) return f;
        }
    }
    return def;
}

bool jBool(yyjson_val *v, bool def = true) {
    v = unwrapVal(v);
    if (!v) return def;
    if (yyjson_is_bool(v)) return yyjson_get_bool(v);
    if (yyjson_is_num(v)) return yyjson_get_num(v) != 0.0;
    if (yyjson_is_str(v)) {
        std::string s = toLower(yyjson_get_str(v));
        return !(s.empty() || s == "0" || s == "false" || s == "no");
    }
    return def;
}

std::string jStr(yyjson_val *v, const std::string &def = "") {
    v = unwrapVal(v);
    if (v && yyjson_is_str(v)) return yyjson_get_str(v);
    return def;
}

int parseFloats(yyjson_val *v, float *out, int maxN, const float *defaults) {
    for (int i = 0; i < maxN; ++i) out[i] = defaults ? defaults[i] : 0.0f;
    v = unwrapVal(v);
    if (!v) return 0;
    if (yyjson_is_num(v)) {
        float x = static_cast<float>(yyjson_get_num(v));
        for (int i = 0; i < maxN; ++i) out[i] = x;
        return 1;
    }
    if (yyjson_is_arr(v)) {
        int n = 0;
        size_t idx, max;
        yyjson_val *el;
        yyjson_arr_foreach(v, idx, max, el) {
            if (n >= maxN) break;
            out[n] = jNum(el, out[n]); ++n;
        }
        return n;
    }
    if (yyjson_is_str(v)) {
        std::istringstream iss(yyjson_get_str(v));
        int n = 0;
        float x = 0;
        while (n < maxN && (iss >> x)) out[n++] = x;
        return n;
    }
    return 0;
}

Vec2 jVec2(yyjson_val *v, Vec2 def) {
    float d[2] = {def.x, def.y}, o[2];
    parseFloats(v, o, 2, d);
    return {o[0], o[1]};
}

Vec3 jVec3(yyjson_val *v, Vec3 def) {
    float d[3] = {def.x, def.y, def.z}, o[3];
    parseFloats(v, o, 3, d);
    return {o[0], o[1], o[2]};
}

BlendMode parseBlendMode(const std::string &s) {
    std::string l = toLower(s);
    if (l == "additive" || l == "add" || l == "linear_dodge" || l == "lighter") return BlendMode::Additive;
    if (l == "screen" || l == "lighten") return BlendMode::Screen;
    if (l == "multiply" || l == "darken") return BlendMode::Multiply;
    if (l == "normal" || l == "opaque") return BlendMode::Normal;
    return BlendMode::Translucent;
}

float rand01() {
    static uint32_t state = 0x12345678u;
    state ^= state << 13;
    state ^= state >> 17;
    state ^= state << 5;
    return (state & 0x00FFFFFFu) / float(0x01000000u);
}

float randRange(float a, float b) {
    return a + (b - a) * rand01();
}

void parseMdlFile(const std::vector<uint8_t> &b,
                  std::vector<std::tuple<std::string, std::vector<float>, std::vector<uint16_t>>> &out) {
    if (b.size() < 24) return;
    size_t nul = 0;
    while (nul < b.size() && b[nul] != 0) ++nul;
    if (nul >= b.size()) return;
    std::string magic(reinterpret_cast<const char *>(b.data()), nul);
    if (magic.rfind("MDLV", 0) != 0) return;
    int ver = std::atoi(magic.c_str() + 4);
    size_t pos = nul + 1;
    if (pos + 12 > b.size()) return;

    auto readU32 = [&](uint32_t &v) -> bool {
        if (pos + 4 > b.size()) return false;
        std::memcpy(&v, b.data() + pos, 4);
        pos += 4;
        return true;
    };

    uint32_t mdlFlags = 0, skinCnt = 0, meshCnt = 0;
    if (!readU32(mdlFlags) || !readU32(skinCnt) || !readU32(meshCnt)) return;
    if (meshCnt > 1024) return;

    for (uint32_t mi = 0; mi < meshCnt; ++mi) {
        if (pos >= b.size()) break;
        std::string firstMat;
        for (uint32_t si = 0; si < std::max(1u, skinCnt); ++si) {
            size_t end = pos;
            while (end < b.size() && b[end] != 0) ++end;
            if (end >= b.size()) return;
            if (si == 0) firstMat.assign(reinterpret_cast<const char *>(b.data() + pos), end - pos);
            pos = end + 1;
        }
        uint32_t zero = 0;
        if (!readU32(zero)) break;
        uint32_t flags = mdlFlags;
        if (ver >= 23) {
            if (pos + 28 > b.size()) break;
            pos += 24; // bbox
            if (!readU32(flags)) break;
        }
        uint32_t vbytes = 0, ibytes = 0;
        if (!readU32(vbytes) || pos + vbytes + 4 > b.size()) break;
        const uint8_t *vdata = b.data() + pos;
        pos += vbytes;
        if (!readU32(ibytes) || pos + ibytes > b.size()) break;
        const uint8_t *idata = b.data() + pos;
        pos += ibytes;
        if (ver >= 23 && mi + 1 < meshCnt) {
            while (pos < b.size() && b[pos] == 0) ++pos;
        }

        int off = 0, posOff = -1, normOff = -1, uvOff = -1;
        if (flags & 1)  { posOff = off;  off += 12; }
        if (flags & 2)  { normOff = off; off += 12; }
        if (flags & 4)  { off += 16; }
        if (flags & 8)  { uvOff = off;   off += 8; }
        if (flags & 16) { off += 4; }
        if (flags & 32) { if (uvOff < 0) uvOff = off; off += 16; }
        if (off <= 0 || posOff < 0 || vbytes < static_cast<uint32_t>(off) || ibytes < 6) continue;

        uint32_t vcount = vbytes / static_cast<uint32_t>(off);
        std::vector<float> verts(vcount * 8);
        for (uint32_t vi = 0; vi < vcount; ++vi) {
            const uint8_t *vp = vdata + size_t(vi) * off;
            float p[3] = {0, 0, 0}, n[3] = {0, 1, 0}, uv[2] = {0, 0};
            std::memcpy(p, vp + posOff, 12);
            if (normOff >= 0) std::memcpy(n, vp + normOff, 12);
            if (uvOff >= 0) std::memcpy(uv, vp + uvOff, 8);
            verts[vi * 8 + 0] = p[0]; verts[vi * 8 + 1] = p[1]; verts[vi * 8 + 2] = p[2];
            verts[vi * 8 + 3] = uv[0]; verts[vi * 8 + 4] = uv[1];
            verts[vi * 8 + 5] = n[0]; verts[vi * 8 + 6] = n[1]; verts[vi * 8 + 7] = n[2];
        }
        std::vector<uint16_t> idx(ibytes / 2);
        std::memcpy(idx.data(), idata, idx.size() * 2);
        out.emplace_back(std::move(firstMat), std::move(verts), std::move(idx));
    }
}

} // namespace

// --- FBO ---

void FBO::destroy() {
    if (depthRbo) { glDeleteRenderbuffers(1, &depthRbo); depthRbo = 0; }
    if (colorTex) { glDeleteTextures(1, &colorTex); colorTex = 0; }
    if (fbo) { glDeleteFramebuffers(1, &fbo); fbo = 0; }
    width = height = 0;
}

bool FBO::create(int w, int h, bool withDepth, bool hdr) {
    if (w <= 0 || h <= 0) return false;
    if (fbo && width == w && height == h) return true;
    destroy();
    width = w;
    height = h;
    glGenFramebuffers(1, &fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);

    glGenTextures(1, &colorTex);
    glBindTexture(GL_TEXTURE_2D, colorTex);
    glTexImage2D(GL_TEXTURE_2D, 0, hdr ? GL_RGBA16F : GL_RGBA8, w, h, 0, GL_RGBA,
                 hdr ? GL_HALF_FLOAT : GL_UNSIGNED_BYTE, nullptr);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, colorTex, 0);

    if (withDepth) {
        glGenRenderbuffers(1, &depthRbo);
        glBindRenderbuffer(GL_RENDERBUFFER, depthRbo);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8, w, h);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, depthRbo);
    }

    GLenum status = glCheckFramebufferStatus(GL_FRAMEBUFFER);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    if (status != GL_FRAMEBUFFER_COMPLETE) {
        std::fprintf(stderr, "[we-fbo] incomplete framebuffer %dx%d status=0x%x\n", w, h, status);
        destroy();
        return false;
    }
    return true;
}

// --- SceneRenderer ---

SceneRenderer::SceneRenderer() = default;

SceneRenderer::~SceneRenderer() {
    if (m_quadVbo) glDeleteBuffers(1, &m_quadVbo);
    if (m_quadVao) glDeleteVertexArrays(1, &m_quadVao);
    if (m_fsVbo) glDeleteBuffers(1, &m_fsVbo);
    if (m_fsVao) glDeleteVertexArrays(1, &m_fsVao);
    if (m_partInstVbo) glDeleteBuffers(1, &m_partInstVbo);
    if (m_partQuadVbo) glDeleteBuffers(1, &m_partQuadVbo);
    if (m_partVao) glDeleteVertexArrays(1, &m_partVao);
}

void SceneRenderer::initQuadGeometry() {
    if (m_quadVao) return;

    // Centered unit quad [-0.5..0.5] with standard WE top-down UV (y=+0.5 -> v=0, y=-0.5 -> v=1)
    const float quadVerts[] = {
        -0.5f, -0.5f, 0.0f,  0.0f, 1.0f,
         0.5f, -0.5f, 0.0f,  1.0f, 1.0f,
         0.5f,  0.5f, 0.0f,  1.0f, 0.0f,
        -0.5f, -0.5f, 0.0f,  0.0f, 1.0f,
         0.5f,  0.5f, 0.0f,  1.0f, 0.0f,
        -0.5f,  0.5f, 0.0f,  0.0f, 0.0f,
    };
    glGenVertexArrays(1, &m_quadVao);
    glGenBuffers(1, &m_quadVbo);
    glBindVertexArray(m_quadVao);
    glBindBuffer(GL_ARRAY_BUFFER, m_quadVbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(quadVerts), quadVerts, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 5 * sizeof(float), (void *)0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 5 * sizeof(float), (void *)(3 * sizeof(float)));

    // Fullscreen NDC quad [-1..1] with FBO UV (bottom-left 0,0 -> top-right 1,1)
    const float fsVerts[] = {
        -1.0f, -1.0f, 0.0f,  0.0f, 0.0f,
         1.0f, -1.0f, 0.0f,  1.0f, 0.0f,
         1.0f,  1.0f, 0.0f,  1.0f, 1.0f,
        -1.0f, -1.0f, 0.0f,  0.0f, 0.0f,
         1.0f,  1.0f, 0.0f,  1.0f, 1.0f,
        -1.0f,  1.0f, 0.0f,  0.0f, 1.0f,
    };
    glGenVertexArrays(1, &m_fsVao);
    glGenBuffers(1, &m_fsVbo);
    glBindVertexArray(m_fsVao);
    glBindBuffer(GL_ARRAY_BUFFER, m_fsVbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(fsVerts), fsVerts, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 5 * sizeof(float), (void *)0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 5 * sizeof(float), (void *)(3 * sizeof(float)));

    // Instanced particle VAO
    const float pQuad[] = {
        -0.5f, -0.5f,  0.0f, 1.0f,
         0.5f, -0.5f,  1.0f, 1.0f,
         0.5f,  0.5f,  1.0f, 0.0f,
        -0.5f, -0.5f,  0.0f, 1.0f,
         0.5f,  0.5f,  1.0f, 0.0f,
        -0.5f,  0.5f,  0.0f, 0.0f,
    };
    glGenVertexArrays(1, &m_partVao);
    glGenBuffers(1, &m_partQuadVbo);
    glGenBuffers(1, &m_partInstVbo);
    glBindVertexArray(m_partVao);
    glBindBuffer(GL_ARRAY_BUFFER, m_partQuadVbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(pQuad), pQuad, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 4 * sizeof(float), (void *)0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 4 * sizeof(float), (void *)(2 * sizeof(float)));

    glBindBuffer(GL_ARRAY_BUFFER, m_partInstVbo);
    // Per-instance: 4 x vec4 = 64 bytes
    for (int attr = 2; attr <= 5; ++attr) {
        glEnableVertexAttribArray(attr);
        glVertexAttribPointer(attr, 4, GL_FLOAT, GL_FALSE, 16 * sizeof(float),
                              (void *)((attr - 2) * 4 * sizeof(float)));
        glVertexAttribDivisor(attr, 1);
    }
    glBindVertexArray(0);
}

void SceneRenderer::setBlendState(BlendMode mode) {
    switch (mode) {
        case BlendMode::Normal:
            glDisable(GL_BLEND);
            break;
        case BlendMode::Additive:
            glEnable(GL_BLEND);
            glBlendFuncSeparate(GL_SRC_ALPHA, GL_ONE, GL_ONE, GL_ONE);
            break;
        case BlendMode::Screen:
            glEnable(GL_BLEND);
            glBlendFuncSeparate(GL_ONE, GL_ONE_MINUS_SRC_COLOR, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            break;
        case BlendMode::Multiply:
            glEnable(GL_BLEND);
            glBlendFuncSeparate(GL_DST_COLOR, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            break;
        case BlendMode::Translucent:
        default:
            glEnable(GL_BLEND);
            glBlendFuncSeparate(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            break;
    }
}

void SceneRenderer::parseMaterialPass(const std::string &matPath, MaterialPass &pass,
                                      const std::unordered_map<std::string, Vec3> &userColors) {
    std::string text;
    if (!m_vfs.readText(matPath, text)) return;
    yyjson_doc *doc = parseJsonLenient(text);
    if (!doc) return;
    yyjson_val *root = yyjson_doc_get_root(doc);
    yyjson_val *passes = yyjson_obj_get(root, "passes");
    if (passes && yyjson_is_arr(passes) && yyjson_arr_size(passes) > 0) {
        yyjson_val *p0 = yyjson_arr_get_first(passes);
        if (auto *sh = yyjson_obj_get(p0, "shader"); sh && yyjson_is_str(sh))
            pass.shaderName = yyjson_get_str(sh);
        if (auto *bl = yyjson_obj_get(p0, "blending"); bl && yyjson_is_str(bl))
            pass.blend = parseBlendMode(yyjson_get_str(bl));
        if (auto *cm = yyjson_obj_get(p0, "cullmode"); cm && yyjson_is_str(cm))
            pass.noCull = (toLower(yyjson_get_str(cm)) == "nocull");
        if (auto *dw = yyjson_obj_get(p0, "depthwrite"); dw && yyjson_is_str(dw))
            pass.depthWrite = (toLower(yyjson_get_str(dw)) != "disabled");
        if (auto *dt = yyjson_obj_get(p0, "depthtest"); dt && yyjson_is_str(dt))
            pass.depthTest = (toLower(yyjson_get_str(dt)) != "disabled");

        if (auto *combos = yyjson_obj_get(p0, "combos"); combos && yyjson_is_obj(combos)) {
            size_t idx, max;
            yyjson_val *k, *v;
            yyjson_obj_foreach(combos, idx, max, k, v) {
                pass.combos[yyjson_get_str(k)] = static_cast<int>(jNum(v, 0));
            }
        }
        if (auto *csv = yyjson_obj_get(p0, "constantshadervalues"); csv && yyjson_is_obj(csv)) {
            size_t idx, max;
            yyjson_val *k, *v;
            yyjson_obj_foreach(csv, idx, max, k, v) {
                UniformValue uv;
                uv.name = toLower(yyjson_get_str(k));
                float def[4] = {0, 0, 0, 1};
                uv.comps = std::max(1, parseFloats(v, uv.val.data(), 4, def));
                pass.constants.push_back(std::move(uv));
            }
        }
        if (auto *usv = yyjson_obj_get(p0, "usershadervalues"); usv && yyjson_is_obj(usv)) {
            size_t idx, max;
            yyjson_val *k, *v;
            yyjson_obj_foreach(usv, idx, max, k, v) {
                std::string uk = toLower(yyjson_get_str(k));
                auto it = userColors.find(uk);
                if (it != userColors.end() && yyjson_is_str(v)) {
                    UniformValue uv;
                    uv.name = toLower(yyjson_get_str(v));
                    uv.val = {it->second.x, it->second.y, it->second.z, 1.0f};
                    uv.comps = 3;
                    pass.constants.push_back(std::move(uv));
                }
            }
        }
        if (auto *texs = yyjson_obj_get(p0, "textures"); texs && yyjson_is_arr(texs)) {
            size_t idx, max;
            yyjson_val *el;
            yyjson_arr_foreach(texs, idx, max, el) {
                if (pass.textureNames.size() <= idx) pass.textureNames.resize(idx + 1);
                if (el && yyjson_is_str(el)) {
                    std::string tn = yyjson_get_str(el);
                    if (!tn.empty()) pass.textureNames[idx] = tn;
                }
            }
        }
    }
    yyjson_doc_free(doc);
}

void SceneRenderer::compilePass(MaterialPass &pass, bool hasPrevSlot0,
                                const std::shared_ptr<Texture> &slot0Tex) {
    if (pass.shaderName.empty()) return;

    // Inspect shader defaults and sampler metadata
    std::unordered_map<std::string, int> defCombos;
    std::vector<ShaderUniformMeta> metas;
    m_shMgr->inspectMetadata(pass.shaderName, defCombos, metas);

    // Resolve textures for slots 0..7
    size_t maxSlots = std::max<size_t>(pass.textureNames.size(), 4);
    for (const auto &m : metas) {
        if (m.samplerSlot >= 0 && static_cast<size_t>(m.samplerSlot + 1) > maxSlots)
            maxSlots = static_cast<size_t>(m.samplerSlot + 1);
    }
    pass.textures.resize(maxSlots);
    pass.textureNames.resize(maxSlots);

    for (const auto &m : metas) {
        if (m.samplerSlot < 0) continue;
        size_t s = static_cast<size_t>(m.samplerSlot);
        bool boundViaFbo = false;
        for (const auto &b : pass.binds) {
            if (b.first == m.samplerSlot) { boundViaFbo = true; break; }
        }
        if (s == 0 && hasPrevSlot0) {
            boundViaFbo = true;
        }
        if (!boundViaFbo) {
            if (!pass.textureNames[s].empty()) {
                if (pass.textureNames[s].rfind("_rt_", 0) != 0) {
                    pass.textures[s] = m_texMgr->get(pass.textureNames[s]);
                }
            } else if (!m.defaultTex.empty() && m.defaultTex.rfind("_rt_", 0) != 0) {
                pass.textures[s] = m_texMgr->get(m.defaultTex);
            }
        }

        // Auto-set combo if texture is explicitly provided (e.g. MASK, TIMEOFFSET, NORMALMAP)
        if (!m.comboName.empty() && !pass.textureNames[s].empty()) {
            if (pass.combos.find(m.comboName) == pass.combos.end()) {
                pass.combos[m.comboName] = 1;
            }
        }
        // Set TEXnFORMAT combo based on actual texture format
        if (m.formatCombo || s <= 3) {
            std::shared_ptr<Texture> t = (s == 0 && slot0Tex) ? slot0Tex : pass.textures[s];
            if (t) {
                std::string fkey = "TEX" + std::to_string(s) + "FORMAT";
                if (pass.combos.find(fkey) == pass.combos.end()) {
                    pass.combos[fkey] = t->format;
                }
            }
        }
    }

    // Ensure slot0 sprite combo if applicable
    std::shared_ptr<Texture> t0 = slot0Tex ? slot0Tex : (pass.textures.empty() ? nullptr : pass.textures[0]);
    if (t0 && ((t0->isSprite && !t0->frames.empty()) ||
               (t0->imgWidth > 0 && t0->texWidth > 0 && (t0->imgWidth < t0->texWidth || t0->imgHeight < t0->texHeight)))) {
        pass.combos["SPRITESHEET"] = 1;
    }

    // Disable unsupported reflection/lighting combos on 2D passes unless explicitly configured
    if (pass.shaderName == "genericimage2") {
        if (pass.combos.find("LIGHTING") == pass.combos.end()) pass.combos["LIGHTING"] = 0;
        if (pass.combos.find("REFLECTION") == pass.combos.end()) pass.combos["REFLECTION"] = 0;
    }

    pass.program = m_shMgr->compile(pass.shaderName, pass.combos);
}

void SceneRenderer::spawnParticle(ParticleSystem &ps, bool prewarm) {
    Particle p;
    // Emitter position
    Vec3 offset = {0, 0, 0};
    if (ps.boxEmitter) {
        offset.x = randRange(-ps.distMax.x, ps.distMax.x) * ps.directions.x;
        offset.y = randRange(-ps.distMax.y, ps.distMax.y) * ps.directions.y;
        offset.z = randRange(-ps.distMax.z, ps.distMax.z) * ps.directions.z;
    } else {
        // Sphere/ellipse random
        float ang = randRange(0.0f, 6.2831853f);
        float r0 = std::sqrt(rand01());
        float rx = ps.distMin.x + (ps.distMax.x - ps.distMin.x) * r0;
        float ry = ps.distMin.y + (ps.distMax.y - ps.distMin.y) * r0;
        offset.x = std::cos(ang) * rx * ps.directions.x;
        offset.y = std::sin(ang) * ry * ps.directions.y;
        offset.z = 0.0f;
    }

    p.pos = {
        ps.origin.x + (ps.emitterOrigin.x + offset.x) * ps.scale.x,
        ps.origin.y + (ps.emitterOrigin.y + offset.y) * ps.scale.y,
        ps.origin.z + (ps.emitterOrigin.z + offset.z) * ps.scale.z
    };

    if (ps.turbInitSpeedMax > 0.0f) {
        float ang = randRange(0.0f, 6.2831853f);
        float spd = randRange(ps.turbInitSpeedMin, ps.turbInitSpeedMax);
        p.vel = {std::cos(ang) * spd * ps.scale.x, std::sin(ang) * spd * ps.scale.y, 0.0f};
    } else {
        p.vel = {
            randRange(ps.velMin.x, ps.velMax.x) * ps.scale.x,
            randRange(ps.velMin.y, ps.velMax.y) * ps.scale.y,
            randRange(ps.velMin.z, ps.velMax.z) * ps.scale.z
        };
    }

    p.life = std::max(0.2f, randRange(ps.lifeMin, ps.lifeMax));
    p.age = prewarm ? randRange(0.0f, p.life) : 0.0f;
    float avgScale = (std::fabs(ps.scale.x) + std::fabs(ps.scale.y)) * 0.5f;
    p.baseSize = std::max(2.0f, randRange(ps.sizeMin, ps.sizeMax) * avgScale);
    p.size = p.baseSize;
    p.baseAlpha = randRange(ps.alphaMin, ps.alphaMax);
    p.alpha = p.baseAlpha;
    p.color = {
        randRange(ps.colorMin.x, ps.colorMax.x),
        randRange(ps.colorMin.y, ps.colorMax.y),
        randRange(ps.colorMin.z, ps.colorMax.z)
    };
    p.rot = randRange(ps.rotMin, ps.rotMax);
    p.rotVel = randRange(ps.angVelMin, ps.angVelMax);
    p.phase = randRange(0.0f, 6.2831853f);
    if (ps.texture && ps.texture->isSprite && !ps.texture->frames.empty()) {
        p.frame = ps.randomFrame ? randRange(0.0f, float(ps.texture->frames.size())) : 0.0f;
    }

    if (prewarm) {
        // Advance position roughly by initial age
        p.pos = p.pos + p.vel * (p.age * 0.5f) + ps.gravity * (0.25f * p.age * p.age);
    }
    ps.particles.push_back(p);
}

void SceneRenderer::loadParticleTree(const std::string &partPath, const Vec3 &origin, const Vec3 &scale,
                                     const Vec2 &parallax, const Vec3 &tint, float alpha, int depth) {
    if (depth > 3) return;
    std::string text;
    if (!m_vfs.readText(partPath, text)) return;
    yyjson_doc *doc = parseJsonLenient(text);
    if (!doc) return;
    yyjson_val *root = yyjson_doc_get_root(doc);

    auto ps = std::make_unique<ParticleSystem>();
    ps->name = partPath;
    ps->origin = origin;
    ps->scale = scale;
    ps->parallaxDepth = parallax;
    ps->maxCount = std::clamp(static_cast<int>(jNum(yyjson_obj_get(root, "maxcount"), 64.0f)), 4, 400);
    ps->animSpeed = std::max(0.05f, jNum(yyjson_obj_get(root, "sequencemultiplier"), 1.0f));
    std::string amode = toLower(jStr(yyjson_obj_get(root, "animationmode"), "sequence"));
    ps->randomFrame = (amode == "randomframe");

    // Material & texture
    std::string matPath = jStr(yyjson_obj_get(root, "material"));
    if (!matPath.empty()) {
        MaterialPass mp;
        parseMaterialPass(matPath, mp, {});
        ps->blend = mp.blend;
        for (const auto &c : mp.constants) {
            if (c.name.find("overbright") != std::string::npos) ps->overbright = std::max(0.2f, c.val[0]);
        }
        if (!mp.textureNames.empty() && !mp.textureNames[0].empty()) {
            ps->texture = m_texMgr->get(mp.textureNames[0]);
        }
    }

    // Emitter
    if (auto *ems = yyjson_obj_get(root, "emitter"); ems && yyjson_is_arr(ems) && yyjson_arr_size(ems) > 0) {
        yyjson_val *e0 = yyjson_arr_get_first(ems);
        std::string ename = toLower(jStr(yyjson_obj_get(e0, "name"), "sphererandom"));
        ps->boxEmitter = (ename.find("box") != std::string::npos);
        ps->rate = std::clamp(jNum(yyjson_obj_get(e0, "rate"), 12.0f), 0.2f, 120.0f);
        ps->instantCount = static_cast<int>(jNum(yyjson_obj_get(e0, "instantaneous"), 0.0f));
        ps->emitterOrigin = jVec3(yyjson_obj_get(e0, "origin"), {0, 0, 0});
        ps->distMax = jVec3(yyjson_obj_get(e0, "distancemax"), {300, 300, 0});
        ps->distMin = jVec3(yyjson_obj_get(e0, "distancemin"), {0, 0, 0});
        ps->directions = jVec3(yyjson_obj_get(e0, "directions"), {1, 1, 0});
    }

    // Initializers
    if (auto *inits = yyjson_obj_get(root, "initializer"); inits && yyjson_is_arr(inits)) {
        size_t idx, max;
        yyjson_val *el;
        yyjson_arr_foreach(inits, idx, max, el) {
            std::string nm = toLower(jStr(yyjson_obj_get(el, "name")));
            if (nm.find("lifetime") != std::string::npos) {
                ps->lifeMin = std::max(0.2f, jNum(yyjson_obj_get(el, "min"), ps->lifeMin));
                ps->lifeMax = std::max(ps->lifeMin, jNum(yyjson_obj_get(el, "max"), ps->lifeMax));
            } else if (nm.find("size") != std::string::npos) {
                ps->sizeMin = std::max(1.0f, jNum(yyjson_obj_get(el, "min"), ps->sizeMin));
                ps->sizeMax = std::max(ps->sizeMin, jNum(yyjson_obj_get(el, "max"), ps->sizeMax));
            } else if (nm.find("turbulentvelocity") != std::string::npos) {
                ps->turbInitSpeedMin = jNum(yyjson_obj_get(el, "speedmin"), 0.0f);
                ps->turbInitSpeedMax = jNum(yyjson_obj_get(el, "speedmax"), 60.0f);
            } else if (nm.find("velocity") != std::string::npos) {
                ps->velMin = jVec3(yyjson_obj_get(el, "min"), ps->velMin);
                ps->velMax = jVec3(yyjson_obj_get(el, "max"), ps->velMax);
            } else if (nm.find("color") != std::string::npos) {
                Vec3 cmin = jVec3(yyjson_obj_get(el, "min"), {255, 255, 255});
                Vec3 cmax = jVec3(yyjson_obj_get(el, "max"), {255, 255, 255});
                if (std::max({cmin.x, cmin.y, cmin.z, cmax.x, cmax.y, cmax.z}) > 1.5f) {
                    cmin = cmin * (1.0f / 255.0f);
                    cmax = cmax * (1.0f / 255.0f);
                }
                ps->colorMin = cmin * tint;
                ps->colorMax = cmax * tint;
            } else if (nm.find("alpha") != std::string::npos) {
                ps->alphaMin = jNum(yyjson_obj_get(el, "min"), ps->alphaMin) * alpha;
                ps->alphaMax = jNum(yyjson_obj_get(el, "max"), ps->alphaMax) * alpha;
            } else if (nm.find("angularvelocity") != std::string::npos) {
                Vec3 amin = jVec3(yyjson_obj_get(el, "min"), {-0.5f, -0.5f, -0.5f});
                Vec3 amax = jVec3(yyjson_obj_get(el, "max"), {0.5f, 0.5f, 0.5f});
                ps->angVelMin = amin.z;
                ps->angVelMax = amax.z;
            } else if (nm.find("rotation") != std::string::npos) {
                Vec3 rmin = jVec3(yyjson_obj_get(el, "min"), {0, 0, 0});
                Vec3 rmax = jVec3(yyjson_obj_get(el, "max"), {0, 0, 6.2831853f});
                ps->rotMin = rmin.z;
                ps->rotMax = rmax.z;
            }
        }
    }

    // Operators
    if (auto *ops = yyjson_obj_get(root, "operator"); ops && yyjson_is_arr(ops)) {
        size_t idx, max;
        yyjson_val *el;
        yyjson_arr_foreach(ops, idx, max, el) {
            std::string nm = toLower(jStr(yyjson_obj_get(el, "name")));
            if (nm == "movement") {
                ps->gravity = jVec3(yyjson_obj_get(el, "gravity"), {0, 0, 0});
                ps->drag = jNum(yyjson_obj_get(el, "drag"), 0.0f);
            } else if (nm.find("turbulence") != std::string::npos) {
                ps->turbScale = jNum(yyjson_obj_get(el, "scale"), 0.05f);
                ps->turbSpeed = jNum(yyjson_obj_get(el, "speedmax"), 40.0f);
            } else if (nm.find("alphafade") != std::string::npos) {
                ps->fadeInTime = std::clamp(jNum(yyjson_obj_get(el, "fadeintime"), 0.15f), 0.01f, 0.9f);
                ps->fadeOutTime = std::clamp(jNum(yyjson_obj_get(el, "fadeouttime"), 0.8f), ps->fadeInTime, 0.99f);
            } else if (nm.find("sizechange") != std::string::npos) {
                ps->hasSizeChange = true;
                ps->sizeStart = jNum(yyjson_obj_get(el, "startvalue"), 1.0f);
                ps->sizeEnd = jNum(yyjson_obj_get(el, "endvalue"), 1.0f);
            } else if (nm.find("colorchange") != std::string::npos) {
                ps->hasColorChange = true;
                Vec3 ce = jVec3(yyjson_obj_get(el, "endvalue"), {1, 1, 1});
                if (std::max({ce.x, ce.y, ce.z}) > 1.5f) ce = ce * (1.0f / 255.0f);
                ps->colorEnd = ce * tint;
            } else if (nm.find("oscillatealpha") != std::string::npos) {
                ps->oscAlphaFreq = jNum(yyjson_obj_get(el, "frequencymin"), 1.0f);
                ps->oscAlphaMin = jNum(yyjson_obj_get(el, "scalemin"), 0.4f);
                ps->oscAlphaMax = jNum(yyjson_obj_get(el, "scalemax"), 1.0f);
            } else if (nm.find("vortex") != std::string::npos) {
                ps->hasVortex = true;
                ps->vortexOrigin = jVec3(yyjson_obj_get(el, "origin"), {0, 0, 0});
                ps->vortexRadius = jNum(yyjson_obj_get(el, "distanceouter"), 500.0f);
                ps->vortexSpeed = jNum(yyjson_obj_get(el, "speedouter"), 100.0f);
            }
        }
    }

    // Prewarm particles so frame 0 already looks alive
    int prewarmCount = std::min(ps->maxCount, ps->instantCount > 0 ? ps->instantCount : int(ps->maxCount * 0.65f));
    ps->particles.reserve(ps->maxCount);
    for (int i = 0; i < prewarmCount; ++i) spawnParticle(*ps, true);

    size_t idxOut = m_particles.size();
    m_particles.push_back(std::move(ps));
    m_drawOrder.push_back({DrawKind::Particle, idxOut});

    // Recurse into child particle emitters (e.g. wildfire -> wildfireembers)
    if (auto *ch = yyjson_obj_get(root, "children"); ch && yyjson_is_arr(ch)) {
        size_t idx, max;
        yyjson_val *el;
        yyjson_arr_foreach(ch, idx, max, el) {
            std::string cname = jStr(yyjson_obj_get(el, "name"));
            if (!cname.empty()) {
                loadParticleTree(cname, origin, scale, parallax, tint, alpha, depth + 1);
            }
        }
    }

    yyjson_doc_free(doc);
}

bool SceneRenderer::load(const fs::path &projectOrPkg, const fs::path &assetsDir) {
    initQuadGeometry();

    fs::path wpDir = fs::is_directory(projectOrPkg) ? projectOrPkg : projectOrPkg.parent_path();
    fs::path projPath = wpDir / "project.json";
    std::string sceneFile = "scene.json";
    std::unordered_map<std::string, Vec3> userColors;

    if (fs::is_regular_file(projPath)) {
        std::string ptxt;
        VFS tmpVfs;
        tmpVfs.addDir(wpDir);
        if (tmpVfs.readText("project.json", ptxt)) {
            if (yyjson_doc *pdoc = parseJsonLenient(ptxt)) {
                yyjson_val *pr = yyjson_doc_get_root(pdoc);
                std::string f = jStr(yyjson_obj_get(pr, "file"));
                if (!f.empty() && toLower(f).rfind(".json") != std::string::npos) sceneFile = f;
                if (auto *gen = yyjson_obj_get(pr, "general")) {
                    if (auto *props = yyjson_obj_get(gen, "properties"); props && yyjson_is_obj(props)) {
                        size_t idx, max;
                        yyjson_val *k, *v;
                        yyjson_obj_foreach(props, idx, max, k, v) {
                            if (jStr(yyjson_obj_get(v, "type")) == "color") {
                                userColors[toLower(yyjson_get_str(k))] = jVec3(yyjson_obj_get(v, "value"), {1, 1, 1});
                            }
                        }
                    }
                }
                yyjson_doc_free(pdoc);
            }
        }
    }

    // Mount PKG first (zero disk unpack!), then wallpaper dir, then official Steam WE assets/
    fs::path pkgPath = (projectOrPkg.extension() == ".pkg") ? projectOrPkg : (wpDir / "scene.pkg");
    if (fs::is_regular_file(pkgPath)) {
        m_vfs.mountPkg(pkgPath);
    }
    m_vfs.addDir(wpDir);
    if (!assetsDir.empty() && fs::is_directory(assetsDir)) {
        m_vfs.mountAssetsDir(assetsDir);
    }

    m_texMgr = std::make_unique<TextureManager>(m_vfs);
    m_shMgr = std::make_unique<ShaderManager>(m_vfs);

    std::string sceneText;
    if (!m_vfs.readText(sceneFile, sceneText) && !m_vfs.readText("scene.json", sceneText)) {
        std::fprintf(stderr, "[we-scene] cannot find %s\n", sceneFile.c_str());
        return false;
    }

    yyjson_doc *sdoc = parseJsonLenient(sceneText);
    if (!sdoc) {
        std::fprintf(stderr, "[we-scene] failed to parse scene json\n");
        return false;
    }
    yyjson_val *sroot = yyjson_doc_get_root(sdoc);
    yyjson_val *gen = yyjson_obj_get(sroot, "general");
    yyjson_val *cam = yyjson_obj_get(sroot, "camera");
    yyjson_val *objs = yyjson_obj_get(sroot, "objects");

    bool hasOrtho = false;
    if (gen && yyjson_is_obj(gen)) {
        m_clearColor = jVec3(yyjson_obj_get(gen, "clearcolor"), m_clearColor);
        m_ambientColor = jVec3(yyjson_obj_get(gen, "ambientcolor"), m_ambientColor);
        m_skyColor = jVec3(yyjson_obj_get(gen, "skylightcolor"), m_skyColor);
        m_bloom = jBool(yyjson_obj_get(gen, "bloom"), false);
        m_bloomStrength = std::clamp(jNum(yyjson_obj_get(gen, "bloomstrength"), 0.35f), 0.0f, 3.0f);
        m_bloomThreshold = std::clamp(jNum(yyjson_obj_get(gen, "bloomthreshold"), 0.65f), 0.05f, 1.5f);
        m_parallax = jBool(yyjson_obj_get(gen, "cameraparallax"), false);
        m_parallaxAmount = jNum(yyjson_obj_get(gen, "cameraparallaxamount"), 0.5f);
        m_camFov = jNum(yyjson_obj_get(gen, "fov"), 48.0f);

        if (auto *ortho = yyjson_obj_get(gen, "orthogonalprojection"); ortho && yyjson_is_obj(ortho)) {
            hasOrtho = true;
            m_orthoW = std::max(1.0f, jNum(yyjson_obj_get(ortho, "width"), 1920.0f));
            m_orthoH = std::max(1.0f, jNum(yyjson_obj_get(ortho, "height"), 1080.0f));
        }
    }

    // Check if this is a 3D perspective scene
    bool hasMdl = false;
    if (objs && yyjson_is_arr(objs)) {
        size_t idx, max;
        yyjson_val *o;
        yyjson_arr_foreach(objs, idx, max, o) {
            if (!jBool(yyjson_obj_get(o, "visible"), true)) continue;
            std::string mdl = toLower(jStr(yyjson_obj_get(o, "model")));
            if (mdl.size() > 4 && mdl.rfind(".mdl") == mdl.size() - 4) {
                hasMdl = true;
                break;
            }
        }
    }
    m_is3D = hasMdl && !hasOrtho;

    if (m_is3D) {
        m_renderW = 1920;
        m_renderH = 1080;
        if (std::max({m_ambientColor.x, m_ambientColor.y, m_ambientColor.z}) < 0.05f &&
            std::max({m_skyColor.x, m_skyColor.y, m_skyColor.z}) < 0.05f) {
            m_ambientColor = {0.22f, 0.22f, 0.25f};
            m_skyColor = {0.42f, 0.44f, 0.50f};
        }
        if (cam && yyjson_is_obj(cam)) {
            m_camEye = jVec3(yyjson_obj_get(cam, "eye"), m_camEye);
            m_camCenter = jVec3(yyjson_obj_get(cam, "center"), m_camCenter);
            m_camUp = jVec3(yyjson_obj_get(cam, "up"), m_camUp);
            if (auto *paths = yyjson_obj_get(cam, "paths"); paths && yyjson_is_arr(paths)) {
                size_t pidx, pmax;
                yyjson_val *pel;
                yyjson_arr_foreach(paths, pidx, pmax, pel) {
                    std::string pt;
                    if (m_vfs.readText(jStr(pel), pt)) {
                        if (yyjson_doc *cpdoc = parseJsonLenient(pt)) {
                            yyjson_val *cpr = yyjson_doc_get_root(cpdoc);
                            if (auto *parr = yyjson_obj_get(cpr, "paths"); parr && yyjson_is_arr(parr)) {
                                size_t i2, m2;
                                yyjson_val *pathObj;
                                yyjson_arr_foreach(parr, i2, m2, pathObj) {
                                    CameraPath cp;
                                    cp.duration = jNum(yyjson_obj_get(pathObj, "duration"), 20.0f);
                                    if (auto *trs = yyjson_obj_get(pathObj, "transforms"); trs && yyjson_is_arr(trs)) {
                                        size_t i3, m3;
                                        yyjson_val *tr;
                                        yyjson_arr_foreach(trs, i3, m3, tr) {
                                            CameraKeyframe kf;
                                            kf.eye = jVec3(yyjson_obj_get(tr, "eye"), m_camEye);
                                            kf.center = jVec3(yyjson_obj_get(tr, "center"), m_camCenter);
                                            kf.up = jVec3(yyjson_obj_get(tr, "up"), m_camUp);
                                            kf.t = jNum(yyjson_obj_get(tr, "timestamp"), 0.0f);
                                            cp.keys.push_back(kf);
                                        }
                                    }
                                    if (cp.keys.size() >= 2) m_camPaths.push_back(std::move(cp));
                                }
                            }
                            yyjson_doc_free(cpdoc);
                        }
                    }
                }
            }
        }
    } else {
        // Cap internal render resolution sensibly (keeps 4K/ultrawide crisp while saving VRAM)
        float scale = 1.0f;
        if (m_orthoW > 2560.0f || m_orthoH > 1440.0f) {
            scale = std::min(2560.0f / m_orthoW, 1440.0f / m_orthoH);
        }
        m_renderW = std::max(64, static_cast<int>(std::round(m_orthoW * scale)));
        m_renderH = std::max(64, static_cast<int>(std::round(m_orthoH * scale)));
    }

    // Parse all objects
    if (objs && yyjson_is_arr(objs)) {
        size_t idx, max;
        yyjson_val *o;
        yyjson_arr_foreach(objs, idx, max, o) {
            if (!yyjson_is_obj(o) || !jBool(yyjson_obj_get(o, "visible"), true)) continue;

            std::string name = jStr(yyjson_obj_get(o, "name"));
            Vec3 origin = jVec3(yyjson_obj_get(o, "origin"), m_is3D ? Vec3{0, 0, 0} : Vec3{m_orthoW * 0.5f, m_orthoH * 0.5f, 0});
            Vec3 angles = jVec3(yyjson_obj_get(o, "angles"), {0, 0, 0});
            Vec3 scale = jVec3(yyjson_obj_get(o, "scale"), {1, 1, 1});
            Vec2 parallax = jVec2(yyjson_obj_get(o, "parallaxDepth"), {1, 1});
            Vec3 color = jVec3(yyjson_obj_get(o, "color"), {1, 1, 1});
            float alpha = jNum(yyjson_obj_get(o, "alpha"), 1.0f);

            // Light
            if (auto *l = yyjson_obj_get(o, "light"); l && yyjson_is_str(l)) {
                Light3D lt;
                lt.pos = origin;
                float inten = jNum(yyjson_obj_get(o, "intensity"), 1.0f);
                lt.color = color * inten;
                lt.radius = std::max(1.0f, jNum(yyjson_obj_get(o, "radius"), 18.0f));
                m_lights.push_back(lt);
                continue;
            }

            // 3D Model
            std::string mdlRef = jStr(yyjson_obj_get(o, "model"));
            if (m_is3D && mdlRef.size() > 4 && toLower(mdlRef).rfind(".mdl") == mdlRef.size() - 4) {
                std::vector<uint8_t> mbytes;
                if (m_vfs.readBytes(mdlRef, mbytes)) {
                    std::vector<std::tuple<std::string, std::vector<float>, std::vector<uint16_t>>> subs;
                    parseMdlFile(mbytes, subs);
                    if (!subs.empty()) {
                        auto mo = std::make_unique<MeshObject3D>();
                        mo->name = name;
                        mo->origin = origin;
                        mo->angles = angles;
                        mo->scale = scale;
                        std::string mlow = toLower(mdlRef + " " + name);
                        if (mlow.find("orbit") != std::string::npos) mo->spin = {0, 0.25f, 0.12f};
                        else if (mlow.find("rays") != std::string::npos) mo->spin = {0, 0, 0.18f};
                        else if (mlow.find("dna") != std::string::npos || mlow.find("core") != std::string::npos ||
                                 mlow.find("sphere") != std::string::npos) mo->spin = {0, 0.22f, 0};

                        for (auto &[matRef, verts, indices] : subs) {
                            auto sm = std::make_unique<SubMesh3D>();
                            glGenVertexArrays(1, &sm->vao);
                            glGenBuffers(1, &sm->vbo);
                            glGenBuffers(1, &sm->ibo);
                            glBindVertexArray(sm->vao);
                            glBindBuffer(GL_ARRAY_BUFFER, sm->vbo);
                            glBufferData(GL_ARRAY_BUFFER, verts.size() * sizeof(float), verts.data(), GL_STATIC_DRAW);
                            glEnableVertexAttribArray(0);
                            glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 8 * sizeof(float), (void *)0);
                            glEnableVertexAttribArray(1);
                            glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 8 * sizeof(float), (void *)(3 * sizeof(float)));
                            glEnableVertexAttribArray(2);
                            glVertexAttribPointer(2, 3, GL_FLOAT, GL_FALSE, 8 * sizeof(float), (void *)(5 * sizeof(float)));
                            glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, sm->ibo);
                            glBufferData(GL_ELEMENT_ARRAY_BUFFER, indices.size() * sizeof(uint16_t), indices.data(), GL_STATIC_DRAW);
                            glBindVertexArray(0);
                            sm->indexCount = static_cast<GLsizei>(indices.size());
                            sm->tint = color;
                            sm->alpha = alpha;

                            MaterialPass mp;
                            parseMaterialPass(matRef, mp, userColors);
                            sm->blend = mp.blend;
                            sm->noCull = mp.noCull;
                            sm->depthWrite = mp.depthWrite;
                            std::string shl = toLower(mp.shaderName);
                            if (sm->blend == BlendMode::Additive ||
                                shl.find("unlit") != std::string::npos || shl.find("glow") != std::string::npos ||
                                shl.find("ray") != std::string::npos || shl.find("sky") != std::string::npos ||
                                shl.find("dome") != std::string::npos || shl.find("grid") != std::string::npos ||
                                shl.find("sun") != std::string::npos || shl.find("flow") != std::string::npos ||
                                shl.find("techno") != std::string::npos || shl.find("orbit") != std::string::npos ||
                                shl.find("jet") != std::string::npos || shl.find("aurora") != std::string::npos) {
                                sm->unlit = true;
                            }
                            if (shl.find("grid") != std::string::npos || shl.find("flow") != std::string::npos ||
                                shl.find("aurora") != std::string::npos || shl.find("jet") != std::string::npos) {
                                sm->scroll = {0.0f, 0.12f};
                            }
                            for (const auto &c : mp.constants) {
                                if (c.name == "metal") sm->metal = c.val[0];
                                else if (c.name == "rough") sm->rough = c.val[0];
                                else if (c.name == "alpha") sm->alpha *= c.val[0];
                                else if (c.comps >= 3 && (c.name.find("tint") != std::string::npos || c.name.find("paint") != std::string::npos)) {
                                    sm->tint = {c.val[0], c.val[1], c.val[2]};
                                }
                            }
                            if (!mp.textureNames.empty() && !mp.textureNames[0].empty()) {
                                sm->albedo = m_texMgr->get(mp.textureNames[0]);
                                sm->hasTex = (sm->albedo != nullptr);
                            }
                            mo->submeshes.push_back(std::move(sm));
                        }
                        m_meshes3D.push_back(std::move(mo));
                    }
                }
                continue;
            }

            // Particle object
            std::string partRef = jStr(yyjson_obj_get(o, "particle"));
            if (!partRef.empty()) {
                if (!m_is3D) {
                    loadParticleTree(partRef, origin, scale, parallax, color, alpha, 0);
                }
                continue;
            }

            // 2D Image object
            std::string imgRef = jStr(yyjson_obj_get(o, "image"));
            if (imgRef.empty() || m_is3D) continue;

            auto img = std::make_unique<ImageObject>();
            img->name = name;
            img->origin = origin;
            img->angles = angles;
            img->scale = scale;
            img->size = jVec2(yyjson_obj_get(o, "size"), {0, 0});
            img->parallaxDepth = parallax;
            img->color = color;
            img->alpha = alpha;
            img->brightness = jNum(yyjson_obj_get(o, "brightness"), 1.0f);
            img->copyBackground = jBool(yyjson_obj_get(o, "copybackground"), false);

            std::string mtext;
            if (m_vfs.readText(imgRef, mtext)) {
                if (yyjson_doc *mdoc = parseJsonLenient(mtext)) {
                    yyjson_val *mr = yyjson_doc_get_root(mdoc);
                    if (img->size.x <= 0) img->size.x = jNum(yyjson_obj_get(mr, "width"), 0.0f);
                    if (img->size.y <= 0) img->size.y = jNum(yyjson_obj_get(mr, "height"), 0.0f);
                    img->fullscreen = jBool(yyjson_obj_get(mr, "fullscreen"), false);
                    std::string matPath = jStr(yyjson_obj_get(mr, "material"));
                    if (!matPath.empty()) {
                        parseMaterialPass(matPath, img->basePass, userColors);
                    }
                    yyjson_doc_free(mdoc);
                }
            }

            // Ensure base texture
            if (img->basePass.textureNames.empty()) {
                img->basePass.textureNames.push_back(imgRef);
            }
            if (img->basePass.shaderName.empty()) {
                img->basePass.shaderName = "genericimage2";
            }
            compilePass(img->basePass, false, nullptr);

            std::shared_ptr<Texture> baseTex = img->basePass.textures.empty() ? nullptr : img->basePass.textures[0];
            if (baseTex) {
                if (img->size.x <= 0) img->size.x = float(baseTex->spriteW ? baseTex->spriteW : baseTex->imgWidth);
                if (img->size.y <= 0) img->size.y = float(baseTex->spriteH ? baseTex->spriteH : baseTex->imgHeight);
            }
            if (img->size.x <= 0) img->size.x = m_orthoW;
            if (img->size.y <= 0) img->size.y = m_orthoH;

            // Parse object effects (official WE multi-pass FBO chain!)
            if (auto *effs = yyjson_obj_get(o, "effects"); effs && yyjson_is_arr(effs)) {
                size_t eidx, emax;
                yyjson_val *ef;
                yyjson_arr_foreach(effs, eidx, emax, ef) {
                    if (!yyjson_is_obj(ef) || !jBool(yyjson_obj_get(ef, "visible"), true)) continue;
                    std::string efFile = jStr(yyjson_obj_get(ef, "file"));
                    if (efFile.empty()) continue;

                    std::string efText;
                    if (!m_vfs.readText(efFile, efText)) continue;
                    yyjson_doc *efDoc = parseJsonLenient(efText);
                    if (!efDoc) continue;
                    yyjson_val *efRoot = yyjson_doc_get_root(efDoc);

                    EffectInstance inst;
                    inst.name = jStr(yyjson_obj_get(ef, "name"), efFile);

                    // Parse FBO declarations (e.g. _rt_HalfCompoBuffer1 with scale 2)
                    if (auto *fbos = yyjson_obj_get(efRoot, "fbos"); fbos && yyjson_is_arr(fbos)) {
                        size_t fi, fm;
                        yyjson_val *fboEl;
                        yyjson_arr_foreach(fbos, fi, fm, fboEl) {
                            std::string fname = jStr(yyjson_obj_get(fboEl, "name"));
                            int sc = std::max(1, static_cast<int>(jNum(yyjson_obj_get(fboEl, "scale"), 1.0f)));
                            if (!fname.empty()) inst.fboScales[fname] = sc;
                        }
                    }

                    yyjson_val *efPassesDef = yyjson_obj_get(efRoot, "passes");
                    yyjson_val *efPassesOvr = yyjson_obj_get(ef, "passes");
                    if (efPassesDef && yyjson_is_arr(efPassesDef)) {
                        size_t pi, pm;
                        yyjson_val *pdef;
                        yyjson_arr_foreach(efPassesDef, pi, pm, pdef) {
                            MaterialPass mp;
                            mp.blend = BlendMode::Normal; // effect passes overwrite target FBO
                            std::string mpMat = jStr(yyjson_obj_get(pdef, "material"));
                            if (!mpMat.empty()) parseMaterialPass(mpMat, mp, userColors);

                            mp.targetFbo = jStr(yyjson_obj_get(pdef, "target"));
                            if (auto *binds = yyjson_obj_get(pdef, "bind"); binds && yyjson_is_arr(binds)) {
                                size_t bi, bm;
                                yyjson_val *b;
                                yyjson_arr_foreach(binds, bi, bm, b) {
                                    int slot = static_cast<int>(jNum(yyjson_obj_get(b, "index"), 0.0f));
                                    std::string bname = jStr(yyjson_obj_get(b, "name"));
                                    if (!bname.empty()) mp.binds.emplace_back(slot, bname);
                                }
                            }

                            // Apply per-instance overrides from scene.json
                            if (efPassesOvr && yyjson_is_arr(efPassesOvr) && pi < yyjson_arr_size(efPassesOvr)) {
                                yyjson_val *pov = yyjson_arr_get(efPassesOvr, pi);
                                if (pov && yyjson_is_obj(pov)) {
                                    if (auto *cb = yyjson_obj_get(pov, "combos"); cb && yyjson_is_obj(cb)) {
                                        size_t ci, cm; yyjson_val *ck, *cv;
                                        yyjson_obj_foreach(cb, ci, cm, ck, cv) {
                                            mp.combos[yyjson_get_str(ck)] = static_cast<int>(jNum(cv, 0));
                                        }
                                    }
                                    if (auto *csv = yyjson_obj_get(pov, "constantshadervalues"); csv && yyjson_is_obj(csv)) {
                                        size_t ci, cm; yyjson_val *ck, *cv;
                                        yyjson_obj_foreach(csv, ci, cm, ck, cv) {
                                            UniformValue uv;
                                            uv.name = toLower(yyjson_get_str(ck));
                                            float def[4] = {0, 0, 0, 1};
                                            uv.comps = std::max(1, parseFloats(cv, uv.val.data(), 4, def));
                                            mp.constants.push_back(std::move(uv));
                                        }
                                    }
                                    if (auto *tx = yyjson_obj_get(pov, "textures"); tx && yyjson_is_arr(tx)) {
                                        size_t ti, tm; yyjson_val *tel;
                                        yyjson_arr_foreach(tx, ti, tm, tel) {
                                            if (mp.textureNames.size() <= ti) mp.textureNames.resize(ti + 1);
                                            if (tel && yyjson_is_str(tel)) {
                                                std::string tn = yyjson_get_str(tel);
                                                if (!tn.empty()) mp.textureNames[ti] = tn;
                                            }
                                        }
                                    }
                                }
                            }

                            compilePass(mp, true, nullptr);
                            if (mp.program) {
                                inst.passes.push_back(std::move(mp));
                            }
                        }
                    }

                    if (!inst.passes.empty()) {
                        img->effects.push_back(std::move(inst));
                    }
                    yyjson_doc_free(efDoc);
                }
            }

            // Allocate per-object ping-pong FBOs if this image uses effects
            if (!img->effects.empty()) {
                int fw = std::clamp(static_cast<int>(std::round(img->size.x)), 64, m_renderW);
                int fh = std::clamp(static_cast<int>(std::round(img->size.y)), 64, m_renderH);
                img->ping = std::make_unique<FBO>();
                img->pong = std::make_unique<FBO>();
                img->ping->create(fw, fh, false, false);
                img->pong->create(fw, fh, false, false);
                for (const auto &ef : img->effects) {
                    for (const auto &[fn, div] : ef.fboScales) {
                        if (img->namedFbos.find(fn) == img->namedFbos.end()) {
                            auto fb = std::make_unique<FBO>();
                            fb->create(std::max(16, fw / div), std::max(16, fh / div), false, false);
                            img->namedFbos[fn] = std::move(fb);
                        }
                    }
                }
            }

            size_t idxOut = m_images.size();
            m_images.push_back(std::move(img));
            m_drawOrder.push_back({DrawKind::Image, idxOut});
        }
    }

    yyjson_doc_free(sdoc);

    // Create scene FBOs
    m_sceneFbo.create(m_renderW, m_renderH, m_is3D, m_bloom);
    m_copyFbo.create(m_renderW, m_renderH, false, false);
    if (m_bloom) {
        m_bloomA.create(std::max(64, m_renderW / 2), std::max(64, m_renderH / 2), false, true);
        m_bloomB.create(std::max(64, m_renderW / 2), std::max(64, m_renderH / 2), false, true);
        m_finalFbo.create(m_renderW, m_renderH, false, false);
    }

    m_loaded = (!m_images.empty() || !m_particles.empty() || !m_meshes3D.empty());
    std::fprintf(stderr, "[we-scene] loaded %s (%s %dx%d): %zu images, %zu particle systems, %zu 3D meshes, bloom=%d\n",
                 wpDir.filename().c_str(), m_is3D ? "3D" : "2D", m_renderW, m_renderH,
                 m_images.size(), m_particles.size(), m_meshes3D.size(), m_bloom ? 1 : 0);
    return m_loaded;
}

void SceneRenderer::update(float dt) {
    dt = std::clamp(dt, 0.001f, 0.1f);
    m_time += dt;

    if (m_parallax) {
        m_camOffset.x = std::sin(m_time * 0.35f) * 20.0f * m_parallaxAmount;
        m_camOffset.y = std::cos(m_time * 0.27f) * 12.0f * m_parallaxAmount;
    } else {
        m_camOffset = {0, 0};
    }

    // Update particles
    for (auto &psPtr : m_particles) {
        auto &ps = *psPtr;
        float damp = std::max(0.05f, 1.0f - ps.drag * dt);
        float avgScale = (std::fabs(ps.scale.x) + std::fabs(ps.scale.y)) * 0.5f;

        for (size_t i = 0; i < ps.particles.size(); ) {
            Particle &p = ps.particles[i];
            p.age += dt;
            if (p.age >= p.life) {
                ps.particles[i] = ps.particles.back();
                ps.particles.pop_back();
                continue;
            }
            p.vel = (p.vel + ps.gravity * dt) * damp;
            if (ps.turbSpeed > 0.01f) {
                float freq = std::max(0.3f, ps.turbScale * 6.0f);
                p.vel.x += std::sin(m_time * freq + p.phase) * ps.turbSpeed * dt * avgScale;
                p.vel.y += std::cos(m_time * freq * 0.83f + p.phase) * ps.turbSpeed * dt * avgScale;
            }
            if (ps.hasVortex) {
                Vec3 vc = ps.origin + ps.vortexOrigin * avgScale;
                Vec3 d = p.pos - vc;
                float r = std::hypot(d.x, d.y);
                if (r > 1.0f && r < ps.vortexRadius * avgScale) {
                    float f = (1.0f - r / (ps.vortexRadius * avgScale)) * ps.vortexSpeed * dt;
                    p.vel.x += (-d.y / r) * f;
                    p.vel.y += ( d.x / r) * f;
                }
            }
            p.pos = p.pos + p.vel * dt;
            p.rot += p.rotVel * dt;

            float frac = p.age / p.life;
            float a = p.baseAlpha;
            if (frac < ps.fadeInTime) a *= frac / ps.fadeInTime;
            else if (frac > ps.fadeOutTime) a *= std::max(0.0f, (1.0f - frac) / (1.0f - ps.fadeOutTime));
            if (ps.oscAlphaFreq > 0.01f) {
                float osc = 0.5f + 0.5f * std::sin(m_time * ps.oscAlphaFreq * 6.283f + p.phase);
                a *= ps.oscAlphaMin + (ps.oscAlphaMax - ps.oscAlphaMin) * osc;
            }
            p.alpha = a;

            if (ps.hasSizeChange) {
                p.size = p.baseSize * (ps.sizeStart + (ps.sizeEnd - ps.sizeStart) * frac);
            }
            if (ps.texture && ps.texture->isSprite && !ps.texture->frames.empty() && !ps.randomFrame) {
                p.frame = frac * float(ps.texture->frames.size()) * ps.animSpeed;
            }
            ++i;
        }

        ps.spawnCarry += ps.rate * dt;
        while (ps.spawnCarry >= 1.0f && static_cast<int>(ps.particles.size()) < ps.maxCount) {
            spawnParticle(ps, false);
            ps.spawnCarry -= 1.0f;
        }
        if (static_cast<int>(ps.particles.size()) >= ps.maxCount) ps.spawnCarry = 0.0f;
    }
}

void SceneRenderer::renderParticles(const Mat4 &viewProj, const Vec3 &camRight, const Vec3 &camUp,
                                    const Vec2 &camOff) {
    auto prog = m_shMgr->particleProgram();
    if (!prog) return;
    glUseProgram(prog->program);
    prog->setMat4("uViewProj", viewProj.m);
    prog->setVec3("uCamRight", camRight.x, camRight.y, camRight.z);
    prog->setVec3("uCamUp", camUp.x, camUp.y, camUp.z);
    glDisable(GL_DEPTH_TEST);
    glDepthMask(GL_FALSE);
    glDisable(GL_CULL_FACE);

    std::vector<float> instData;
    glBindVertexArray(m_partVao);

    for (const auto &psPtr : m_particles) {
        const auto &ps = *psPtr;
        if (!ps.visible || ps.particles.empty()) continue;

        setBlendState(ps.blend);
        glActiveTexture(GL_TEXTURE0);
        if (ps.texture && ps.texture->id) {
            glBindTexture(GL_TEXTURE_2D, ps.texture->id);
            prog->setInt("uHasTex", 1);
            prog->setInt("uTexFormat", ps.texture->format);
        } else {
            glBindTexture(GL_TEXTURE_2D, m_texMgr->white()->id);
            prog->setInt("uHasTex", 0);
            prog->setInt("uTexFormat", 0);
        }
        prog->setInt("uTex", 0);
        prog->setFloat("uOverbright", ps.overbright);

        instData.clear();
        instData.reserve(ps.particles.size() * 16);
        float px = camOff.x * ps.parallaxDepth.x;
        float py = camOff.y * ps.parallaxDepth.y;

        for (const auto &p : ps.particles) {
            if (p.alpha <= 0.004f || p.size <= 0.5f) continue;
            float u = 0, v = 0, uw = 1, vh = 1;
            if (ps.texture && ps.texture->isSprite && !ps.texture->frames.empty()) {
                size_t fi = static_cast<size_t>(std::floor(p.frame)) % ps.texture->frames.size();
                const auto &fr = ps.texture->frames[fi];
                float tw = float(std::max(1u, ps.texture->texWidth));
                float th = float(std::max(1u, ps.texture->texHeight));
                u = fr.x / tw;
                v = fr.y / th;
                uw = (fr.wx != 0 ? std::fabs(fr.wx) : std::fabs(fr.wy)) / tw;
                vh = (fr.hy != 0 ? std::fabs(fr.hy) : std::fabs(fr.hx)) / th;
            }
            float frac = p.age / p.life;
            Vec3 col = ps.hasColorChange ? lerp3(p.color, ps.colorEnd, frac) : p.color;

            instData.push_back(p.pos.x + px);
            instData.push_back(p.pos.y + py);
            instData.push_back(p.pos.z);
            instData.push_back(p.rot);

            instData.push_back(p.size);
            instData.push_back(0.0f);
            instData.push_back(0.0f);
            instData.push_back(0.0f);

            instData.push_back(col.x);
            instData.push_back(col.y);
            instData.push_back(col.z);
            instData.push_back(p.alpha);

            instData.push_back(u);
            instData.push_back(v);
            instData.push_back(uw);
            instData.push_back(vh);
        }

        if (!instData.empty()) {
            glBindBuffer(GL_ARRAY_BUFFER, m_partInstVbo);
            glBufferData(GL_ARRAY_BUFFER, instData.size() * sizeof(float), instData.data(), GL_STREAM_DRAW);
            glDrawArraysInstanced(GL_TRIANGLES, 0, 6, static_cast<GLsizei>(instData.size() / 16));
        }
    }
    glBindVertexArray(0);
    glDepthMask(GL_TRUE);
}

void SceneRenderer::render2D() {
    glBindFramebuffer(GL_FRAMEBUFFER, m_sceneFbo.fbo);
    glViewport(0, 0, m_renderW, m_renderH);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glClearColor(m_clearColor.x, m_clearColor.y, m_clearColor.z, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);

    Mat4 proj = Mat4::ortho(0.0f, m_orthoW, 0.0f, m_orthoH, -1000.0f, 1000.0f);
    static float zeros16[16] = {};

    auto bindCommonUniforms = [&](ShaderProgram &sp, const MaterialPass &mp,
                                  const Mat4 &mvp, int fboW, int fboH,
                                  const ImageObject &img, GLuint prevTexId,
                                  int prevW, int prevH,
                                  const std::unordered_map<std::string, std::unique_ptr<FBO>> &namedFbos) {
        sp.setMat4("g_ModelViewProjectionMatrix", mvp.m);
        sp.setMat4("g_ViewProjectionMatrix", proj.m);
        sp.setFloat("g_Time", m_time);
        sp.setFloat("g_Daytime", 0.5f);
        sp.setVec2("g_PointerPosition", 0.5f, 0.5f);
        sp.setVec2("g_PointerPositionLast", 0.5f, 0.5f);
        sp.setVec3("g_Screen", float(fboW), float(fboH), float(fboW) / std::max(1.0f, float(fboH)));
        sp.setFloat("g_UserAlpha", img.alpha);
        sp.setFloat("g_Brightness", img.brightness);
        sp.setVec4("g_Color4", img.color.x, img.color.y, img.color.z, img.alpha);
        sp.setVec3("g_Color", img.color.x, img.color.y, img.color.z);
        sp.setVec4("g_Texture0Rotation", 1.0f, 0.0f, 0.0f, 1.0f);
        sp.setVec2("g_Texture0Translation", 0.0f, 0.0f);

        GLint aL = sp.loc("g_AudioSpectrum16Left");
        if (aL >= 0) glUniform1fv(aL, 16, zeros16);
        GLint aR = sp.loc("g_AudioSpectrum16Right");
        if (aR >= 0) glUniform1fv(aR, 16, zeros16);

        // Apply shader declared defaults first
        for (const auto &u : sp.uniforms) {
            if (!u.hasDefault) continue;
            if (u.glslType == "float") sp.setFloat(u.glslName, u.defaultVal[0]);
            else if (u.glslType == "int") sp.setInt(u.glslName, static_cast<int>(u.defaultVal[0]));
            else if (u.glslType == "vec2") sp.setVec2(u.glslName, u.defaultVal[0], u.defaultVal[1]);
            else if (u.glslType == "vec3") sp.setVec3(u.glslName, u.defaultVal[0], u.defaultVal[1], u.defaultVal[2]);
            else if (u.glslType == "vec4") sp.setVec4(u.glslName, u.defaultVal[0], u.defaultVal[1], u.defaultVal[2], u.defaultVal[3]);
        }

        // Apply material / effect constantshadervalues overrides
        for (const auto &c : mp.constants) {
            auto it = sp.materialToGlsl.find(c.name);
            std::string gname = (it != sp.materialToGlsl.end()) ? it->second : c.name;
            GLint l = sp.loc(gname);
            if (l < 0) continue;
            // Find glsl type
            std::string gtype;
            for (const auto &u : sp.uniforms) {
                if (u.glslName == gname) { gtype = u.glslType; break; }
            }
            if (gtype == "float" || (gtype.empty() && c.comps == 1))
                glUniform1f(l, c.val[0]);
            else if (gtype == "int")
                glUniform1i(l, static_cast<int>(c.val[0]));
            else if (gtype == "vec2" || (gtype.empty() && c.comps == 2))
                glUniform2f(l, c.val[0], c.val[1]);
            else if (gtype == "vec3" || (gtype.empty() && c.comps == 3))
                glUniform3f(l, c.val[0], c.val[1], c.val[2]);
            else
                glUniform4f(l, c.val[0], c.val[1], c.val[2], c.val[3]);
        }

        // Bind textures slots 0..7 and g_TextureNResolution
        for (int s = 0; s < 8; ++s) {
            std::string sname = "g_Texture" + std::to_string(s);
            std::string rname = sname + "Resolution";
            GLint sloc = sp.loc(sname);
            GLint rloc = sp.loc(rname);
            if (sloc < 0 && rloc < 0) continue;

            GLuint tid = m_texMgr->white()->id;
            float tw = 1, th = 1, iw = 1, ih = 1;

            // Check explicit FBO bind
            std::string bindName;
            for (const auto &b : mp.binds) {
                if (b.first == s) { bindName = b.second; break; }
            }
            if (bindName == "previous" || (bindName.empty() && s == 0 && prevTexId != 0)) {
                tid = prevTexId;
                tw = iw = float(prevW);
                th = ih = float(prevH);
            } else if (!bindName.empty() && namedFbos.count(bindName)) {
                const auto &fb = namedFbos.at(bindName);
                tid = fb->colorTex;
                tw = iw = float(fb->width);
                th = ih = float(fb->height);
            } else if (s < static_cast<int>(mp.textureNames.size()) &&
                       mp.textureNames[s] == "_rt_FullFrameBuffer") {
                tid = m_copyFbo.colorTex;
                tw = iw = float(m_copyFbo.width);
                th = ih = float(m_copyFbo.height);
            } else if (s < static_cast<int>(mp.textures.size()) && mp.textures[s]) {
                const auto &t = mp.textures[s];
                tid = t->id;
                tw = float(t->texWidth); th = float(t->texHeight);
                iw = float(t->imgWidth); ih = float(t->imgHeight);
            }

            if (sloc >= 0) {
                glActiveTexture(GL_TEXTURE0 + s);
                glBindTexture(GL_TEXTURE_2D, tid);
                glUniform1i(sloc, s);
            }
            if (rloc >= 0) {
                glUniform4f(rloc, tw, th, iw, ih);
            }
        }
    };

    // Draw objects in exact scene order
    for (const auto &item : m_drawOrder) {
        if (item.kind == DrawKind::Particle) {
            // Render just this single particle system (batching if contiguous would be even faster,
            // but keeping order exact is critical for foreground/background particles)
            auto &ps = *m_particles[item.idx];
            if (!ps.visible || ps.particles.empty()) continue;
            // Temporarily swap single system render
            auto prog = m_shMgr->particleProgram();
            if (!prog) continue;
            glBindFramebuffer(GL_FRAMEBUFFER, m_sceneFbo.fbo);
            glViewport(0, 0, m_renderW, m_renderH);
            glUseProgram(prog->program);
            prog->setMat4("uViewProj", proj.m);
            prog->setVec3("uCamRight", 1, 0, 0);
            prog->setVec3("uCamUp", 0, 1, 0);
            setBlendState(ps.blend);
            glActiveTexture(GL_TEXTURE0);
            if (ps.texture && ps.texture->id) {
                glBindTexture(GL_TEXTURE_2D, ps.texture->id);
                prog->setInt("uHasTex", 1);
                prog->setInt("uTexFormat", ps.texture->format);
            } else {
                glBindTexture(GL_TEXTURE_2D, m_texMgr->white()->id);
                prog->setInt("uHasTex", 0);
                prog->setInt("uTexFormat", 0);
            }
            prog->setInt("uTex", 0);
            prog->setFloat("uOverbright", ps.overbright);

            std::vector<float> inst;
            inst.reserve(ps.particles.size() * 16);
            float px = m_camOffset.x * ps.parallaxDepth.x;
            float py = m_camOffset.y * ps.parallaxDepth.y;
            for (const auto &p : ps.particles) {
                if (p.alpha <= 0.004f || p.size <= 0.5f) continue;
                float u = 0, v = 0, uw = 1, vh = 1;
                if (ps.texture && ps.texture->isSprite && !ps.texture->frames.empty()) {
                    size_t fi = static_cast<size_t>(std::floor(p.frame)) % ps.texture->frames.size();
                    const auto &fr = ps.texture->frames[fi];
                    float tw = float(std::max(1u, ps.texture->texWidth));
                    float th = float(std::max(1u, ps.texture->texHeight));
                    u = fr.x / tw; v = fr.y / th;
                    uw = (fr.wx != 0 ? std::fabs(fr.wx) : std::fabs(fr.wy)) / tw;
                    vh = (fr.hy != 0 ? std::fabs(fr.hy) : std::fabs(fr.hx)) / th;
                }
                float frac = p.age / p.life;
                Vec3 col = ps.hasColorChange ? lerp3(p.color, ps.colorEnd, frac) : p.color;
                inst.insert(inst.end(), {
                    p.pos.x + px, p.pos.y + py, p.pos.z, p.rot,
                    p.size, 0, 0, 0,
                    col.x, col.y, col.z, p.alpha,
                    u, v, uw, vh
                });
            }
            if (!inst.empty()) {
                glBindVertexArray(m_partVao);
                glBindBuffer(GL_ARRAY_BUFFER, m_partInstVbo);
                glBufferData(GL_ARRAY_BUFFER, inst.size() * sizeof(float), inst.data(), GL_STREAM_DRAW);
                glDrawArraysInstanced(GL_TRIANGLES, 0, 6, static_cast<GLsizei>(inst.size() / 16));
                glBindVertexArray(0);
            }
            continue;
        }

        // --- Image Object ---
        auto &img = *m_images[item.idx];
        if (!img.visible) continue;

        if (img.copyBackground) {
            glBindFramebuffer(GL_READ_FRAMEBUFFER, m_sceneFbo.fbo);
            glBindFramebuffer(GL_DRAW_FRAMEBUFFER, m_copyFbo.fbo);
            glBlitFramebuffer(0, 0, m_renderW, m_renderH, 0, 0, m_renderW, m_renderH,
                              GL_COLOR_BUFFER_BIT, GL_NEAREST);
        }

        Vec3 drawPos = {
            img.origin.x + m_camOffset.x * img.parallaxDepth.x,
            img.origin.y + m_camOffset.y * img.parallaxDepth.y,
            0.0f
        };
        Vec3 drawScale = {img.size.x * img.scale.x, img.size.y * img.scale.y, 1.0f};
        Mat4 model = Mat4::trs(drawPos, img.angles, drawScale);
        Mat4 mvp = Mat4::mul(proj, model);

        // Compute spritesheet transform if base texture is a spritesheet
        auto applySpriteUniforms = [&](ShaderProgram &sp) {
            if (!img.basePass.textures.empty() && img.basePass.textures[0]) {
                const auto &t0 = *img.basePass.textures[0];
                float tw = float(std::max(1u, t0.texWidth));
                float th = float(std::max(1u, t0.texHeight));
                if (t0.isSprite && !t0.frames.empty()) {
                    float total = 0.0f;
                    for (const auto &fr : t0.frames) total += std::max(0.016f, fr.frametime);
                    float tt = std::fmod(m_time, std::max(0.016f, total));
                    const SpriteFrame *cur = &t0.frames[0];
                    for (const auto &fr : t0.frames) {
                        float ft = std::max(0.016f, fr.frametime);
                        if (tt <= ft) { cur = &fr; break; }
                        tt -= ft;
                    }
                    sp.setVec2("g_Texture0Translation", cur->x / tw, cur->y / th);
                    sp.setVec4("g_Texture0Rotation", cur->wx / tw, cur->wy / th, cur->hx / tw, cur->hy / th);
                    sp.setInt("uSprite", 1);
                    return;
                } else if (t0.imgWidth > 0 && t0.imgHeight > 0 && (t0.imgWidth < t0.texWidth || t0.imgHeight < t0.texHeight)) {
                    sp.setVec2("g_Texture0Translation", 0.0f, 0.0f);
                    sp.setVec4("g_Texture0Rotation", float(t0.imgWidth) / tw, 0.0f, 0.0f, float(t0.imgHeight) / th);
                    sp.setInt("uSprite", 1);
                    return;
                }
            }
            sp.setInt("uSprite", 0);
        };

        if (img.effects.empty() || !img.ping || !img.pong) {
            // Fast path: draw directly onto sceneFbo
            glBindFramebuffer(GL_FRAMEBUFFER, m_sceneFbo.fbo);
            glViewport(0, 0, m_renderW, m_renderH);
            auto prog = img.basePass.program ? img.basePass.program : m_shMgr->fallbackLayerProgram();
            glUseProgram(prog->program);
            setBlendState(img.basePass.blend);
            bindCommonUniforms(*prog, img.basePass, mvp, m_renderW, m_renderH, img, 0, 0, 0, img.namedFbos);
            applySpriteUniforms(*prog);
            glBindVertexArray(m_quadVao);
            glDrawArrays(GL_TRIANGLES, 0, 6);
            glBindVertexArray(0);
        } else {
            // Multi-pass official WE effect chain via Ping-Pong FBOs
            FBO *curSrc = img.ping.get();
            FBO *curDst = img.pong.get();

            // Pass 0: Render base layer image into curSrc (flip Y so effect FBOs are upright)
            glBindFramebuffer(GL_FRAMEBUFFER, curSrc->fbo);
            glViewport(0, 0, curSrc->width, curSrc->height);
            glClearColor(0, 0, 0, 0);
            glClear(GL_COLOR_BUFFER_BIT);
            glDisable(GL_BLEND);

            auto baseProg = img.basePass.program ? img.basePass.program : m_shMgr->fallbackLayerProgram();
            glUseProgram(baseProg->program);
            // Flip quad vertically when baking into FBO so FBO texcoord (0,0) = top-left matches WE shaders
            Mat4 flipMvp = Mat4::trs({0, 0, 0}, {0, 0, 0}, {2.0f, -2.0f, 1.0f});
            bindCommonUniforms(*baseProg, img.basePass, flipMvp, curSrc->width, curSrc->height,
                               img, 0, 0, 0, img.namedFbos);
            applySpriteUniforms(*baseProg);
            glBindVertexArray(m_quadVao);
            glDrawArrays(GL_TRIANGLES, 0, 6);

            // Run every effect & every pass sequentially
            Mat4 idMat = Mat4::identity();
            for (const auto &ef : img.effects) {
                for (const auto &ep : ef.passes) {
                    if (!ep.program) continue;
                    FBO *target = curDst;
                    bool isNamedTarget = false;
                    if (!ep.targetFbo.empty() && img.namedFbos.count(ep.targetFbo)) {
                        target = img.namedFbos.at(ep.targetFbo).get();
                        isNamedTarget = true;
                    }

                    glBindFramebuffer(GL_FRAMEBUFFER, target->fbo);
                    glViewport(0, 0, target->width, target->height);
                    glDisable(GL_BLEND);
                    glUseProgram(ep.program->program);
                    bindCommonUniforms(*ep.program, ep, idMat, target->width, target->height,
                                       img, curSrc->colorTex, curSrc->width, curSrc->height, img.namedFbos);
                    glBindVertexArray(m_fsVao);
                    glDrawArrays(GL_TRIANGLES, 0, 6);

                    if (!isNamedTarget) {
                        std::swap(curSrc, curDst);
                    }
                }
            }

            // Composite final processed curSrc texture onto sceneFbo at the object's transform
            glBindFramebuffer(GL_FRAMEBUFFER, m_sceneFbo.fbo);
            glViewport(0, 0, m_renderW, m_renderH);
            auto compProg = m_shMgr->fallbackLayerProgram();
            glUseProgram(compProg->program);
            setBlendState(img.basePass.blend);
            // curSrc has v=0 at top, matching m_quadVao (y=+0.5 -> v=0), so draw upright with mvp!
            compProg->setMat4("g_ModelViewProjectionMatrix", mvp.m);
            compProg->setInt("uSprite", 0);
            compProg->setVec4("g_Color4", 1.0f, 1.0f, 1.0f, 1.0f);
            compProg->setFloat("g_UserAlpha", 1.0f);
            compProg->setFloat("g_Brightness", 1.0f);
            glActiveTexture(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_2D, curSrc->colorTex);
            compProg->setInt("g_Texture0", 0);
            glBindVertexArray(m_quadVao);
            glDrawArrays(GL_TRIANGLES, 0, 6);
            glBindVertexArray(0);
        }
    }
}

void SceneRenderer::render3D() {
    glBindFramebuffer(GL_FRAMEBUFFER, m_sceneFbo.fbo);
    glViewport(0, 0, m_renderW, m_renderH);
    glEnable(GL_DEPTH_TEST);
    glDepthMask(GL_TRUE);
    glDepthFunc(GL_LEQUAL);
    glClearColor(m_clearColor.x, m_clearColor.y, m_clearColor.z, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

    // Evaluate camera path or gentle orbit
    Vec3 eye = m_camEye, center = m_camCenter, up = m_camUp;
    float totalDur = 0.0f;
    for (const auto &p : m_camPaths) totalDur += std::max(4.0f, p.duration);
    if (!m_camPaths.empty() && totalDur > 0.0f) {
        float t = std::fmod(m_time, totalDur);
        for (const auto &p : m_camPaths) {
            float dur = std::max(4.0f, p.duration);
            if (t <= dur) {
                const auto *k0 = &p.keys.front();
                const auto *k1 = &p.keys.back();
                for (size_t i = 0; i + 1 < p.keys.size(); ++i) {
                    if (t >= p.keys[i].t && t <= p.keys[i + 1].t) {
                        k0 = &p.keys[i];
                        k1 = &p.keys[i + 1];
                        break;
                    }
                }
                float span = std::max(0.001f, k1->t - k0->t);
                float u = std::clamp((t - k0->t) / span, 0.0f, 1.0f);
                float s = u * u * (3.0f - 2.0f * u);
                eye = lerp3(k0->eye, k1->eye, s);
                center = lerp3(k0->center, k1->center, s);
                up = lerp3(k0->up, k1->up, s).norm();
                break;
            }
            t -= dur;
        }
    } else {
        float sway = std::sin(m_time * 0.35f) * 0.09f;
        float bob = std::cos(m_time * 0.25f) * 0.04f;
        float dx = eye.x - center.x, dz = eye.z - center.z;
        eye.x = center.x + dx * std::cos(sway) - dz * std::sin(sway);
        eye.z = center.z + dx * std::sin(sway) + dz * std::cos(sway);
        eye.y += bob;
    }

    float aspect = float(m_renderW) / std::max(1.0f, float(m_renderH));
    Mat4 proj = Mat4::perspective(m_camFov * 3.14159265f / 180.0f, aspect, 0.05f, 500.0f);
    Mat4 view = Mat4::lookAt(eye, center, up);
    Mat4 vp = Mat4::mul(proj, view);

    auto prog = m_shMgr->mesh3dProgram();
    if (!prog) return;
    glUseProgram(prog->program);
    prog->setMat4("uViewProj", vp.m);
    prog->setVec3("uCamPos", eye.x, eye.y, eye.z);
    prog->setVec3("uAmbient", m_ambientColor.x, m_ambientColor.y, m_ambientColor.z);
    prog->setVec3("uSkyColor", m_skyColor.x, m_skyColor.y, m_skyColor.z);
    prog->setFloat("uTime", m_time);

    std::vector<Light3D> lights = m_lights;
    if (lights.empty()) {
        lights.push_back({{4, 6, 5}, {1.1f, 1.05f, 1.0f}, 35.0f});
        lights.push_back({{-5, 3, -4}, {0.55f, 0.72f, 1.0f}, 30.0f});
    }
    int lcnt = std::min<int>(4, static_cast<int>(lights.size()));
    float lpos[12] = {}, lcol[12] = {}, lrad[4] = {};
    for (int i = 0; i < lcnt; ++i) {
        lpos[i*3+0] = lights[i].pos.x; lpos[i*3+1] = lights[i].pos.y; lpos[i*3+2] = lights[i].pos.z;
        lcol[i*3+0] = lights[i].color.x; lcol[i*3+1] = lights[i].color.y; lcol[i*3+2] = lights[i].color.z;
        lrad[i] = lights[i].radius;
    }
    prog->setInt("uLightCount", lcnt);
    if (GLint l = prog->loc("uLightPos"); l >= 0) glUniform3fv(l, 4, lpos);
    if (GLint l = prog->loc("uLightColor"); l >= 0) glUniform3fv(l, 4, lcol);
    if (GLint l = prog->loc("uLightRadius"); l >= 0) glUniform1fv(l, 4, lrad);

    // Draw opaque submeshes first, then blended submeshes
    for (int passIdx = 0; passIdx < 2; ++passIdx) {
        for (const auto &mo : m_meshes3D) {
            Vec3 ang = mo->angles + mo->spin * m_time;
            Mat4 model = Mat4::trs(mo->origin, ang, mo->scale);
            auto nmat = model.normalMat3();
            prog->setMat4("uModel", model.m);
            prog->setMat3("uNormalMat", nmat.data());

            for (const auto &sm : mo->submeshes) {
                bool isBlended = (sm->blend != BlendMode::Normal);
                if ((passIdx == 0 && isBlended) || (passIdx == 1 && !isBlended)) continue;

                if (sm->noCull) glDisable(GL_CULL_FACE);
                else { glEnable(GL_CULL_FACE); glCullFace(GL_BACK); }
                glDepthMask(sm->depthWrite && !isBlended ? GL_TRUE : GL_FALSE);
                setBlendState(sm->blend);

                prog->setInt("uHasTex", sm->hasTex ? 1 : 0);
                prog->setVec3("uTint", sm->tint.x, sm->tint.y, sm->tint.z);
                prog->setFloat("uAlpha", sm->alpha);
                prog->setInt("uUnlit", sm->unlit ? 1 : 0);
                prog->setFloat("uMetal", sm->metal);
                prog->setFloat("uRough", sm->rough);
                prog->setVec2("uScroll", sm->scroll.x, sm->scroll.y);

                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_2D, sm->albedo ? sm->albedo->id : m_texMgr->white()->id);
                prog->setInt("uAlbedo", 0);

                glBindVertexArray(sm->vao);
                glDrawElements(GL_TRIANGLES, sm->indexCount, GL_UNSIGNED_SHORT, nullptr);
            }
        }
    }
    glBindVertexArray(0);
    glDepthMask(GL_TRUE);
}

void SceneRenderer::applyBloom() {
    if (!m_bloom || !m_bloomA.fbo || !m_bloomB.fbo || !m_finalFbo.fbo) return;
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_BLEND);
    glBindVertexArray(m_fsVao);

    // 1. Bright extract
    auto bp = m_shMgr->bloomBrightProgram();
    glBindFramebuffer(GL_FRAMEBUFFER, m_bloomA.fbo);
    glViewport(0, 0, m_bloomA.width, m_bloomA.height);
    glUseProgram(bp->program);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, m_sceneFbo.colorTex);
    bp->setInt("uTex", 0);
    bp->setFloat("uThreshold", m_bloomThreshold);
    glDrawArrays(GL_TRIANGLES, 0, 6);

    // 2. Separable Gaussian blur (2 iterations)
    auto blur = m_shMgr->bloomBlurProgram();
    glUseProgram(blur->program);
    blur->setInt("uTex", 0);
    for (int i = 0; i < 2; ++i) {
        glBindFramebuffer(GL_FRAMEBUFFER, m_bloomB.fbo);
        glBindTexture(GL_TEXTURE_2D, m_bloomA.colorTex);
        blur->setVec2("uStep", 1.5f / float(m_bloomA.width), 0.0f);
        glDrawArrays(GL_TRIANGLES, 0, 6);

        glBindFramebuffer(GL_FRAMEBUFFER, m_bloomA.fbo);
        glBindTexture(GL_TEXTURE_2D, m_bloomB.colorTex);
        blur->setVec2("uStep", 0.0f, 1.5f / float(m_bloomA.height));
        glDrawArrays(GL_TRIANGLES, 0, 6);
    }

    // 3. Combine
    auto comb = m_shMgr->bloomCombineProgram();
    glBindFramebuffer(GL_FRAMEBUFFER, m_finalFbo.fbo);
    glViewport(0, 0, m_finalFbo.width, m_finalFbo.height);
    glUseProgram(comb->program);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, m_sceneFbo.colorTex);
    comb->setInt("uScene", 0);
    glActiveTexture(GL_TEXTURE1);
    glBindTexture(GL_TEXTURE_2D, m_bloomA.colorTex);
    comb->setInt("uBloom", 1);
    comb->setFloat("uStrength", m_bloomStrength * 0.45f);
    glDrawArrays(GL_TRIANGLES, 0, 6);
    glBindVertexArray(0);
}

void SceneRenderer::render() {
    if (!m_loaded) return;
    if (m_is3D) render3D();
    else render2D();
    if (m_bloom) applyBloom();
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
}

GLuint SceneRenderer::outputTexture() const {
    return (m_bloom && m_finalFbo.colorTex) ? m_finalFbo.colorTex : m_sceneFbo.colorTex;
}
