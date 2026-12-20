#pragma once
#include "vfs.hpp"
#include <epoxy/gl.h>
#include <cstdint>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

struct SpriteFrame {
    int imageId = 0;
    float frametime = 0.05f;
    float x = 0, y = 0;
    float wx = 0, wy = 0;
    float hx = 0, hy = 0;
};

struct Texture {
    GLuint id = 0;
    uint32_t texWidth = 1;
    uint32_t texHeight = 1;
    uint32_t imgWidth = 1;
    uint32_t imgHeight = 1;
    int format = 0;       // WE format enum: 0=RGBA8888, 4=DXT5, 6=DXT3, 7=DXT1, 8=RG88, 9=R8
    uint32_t flags = 0;   // bit0=nearest, bit1=clampUVs, bit2=spritesheet
    bool isSprite = false;
    uint32_t spriteW = 0;
    uint32_t spriteH = 0;
    std::vector<SpriteFrame> frames;

    ~Texture() {
        if (id) glDeleteTextures(1, &id);
    }
};

class TextureManager {
public:
    explicit TextureManager(const VFS &vfs);
    ~TextureManager() = default;

    std::shared_ptr<Texture> get(const std::string &name);
    std::shared_ptr<Texture> white() const { return m_white; }
    std::shared_ptr<Texture> black() const { return m_black; }
    std::shared_ptr<Texture> flatNormal() const { return m_normal; }

private:
    std::shared_ptr<Texture> makeSolid(uint8_t r, uint8_t g, uint8_t b, uint8_t a);
    std::shared_ptr<Texture> loadTexBytes(const std::vector<uint8_t> &buf);
    std::shared_ptr<Texture> loadImageBytes(const uint8_t *buf, size_t len, uint32_t flags);

    const VFS &m_vfs;
    std::unordered_map<std::string, std::shared_ptr<Texture>> m_cache;
    std::shared_ptr<Texture> m_white;
    std::shared_ptr<Texture> m_black;
    std::shared_ptr<Texture> m_normal;
};
