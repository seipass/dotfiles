#include "texture.hpp"
#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstring>
#include <lz4.h>
#include <png.h>
#include <jpeglib.h>
#include <webp/decode.h>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/imgutils.h>
#include <libswscale/swscale.h>
}

namespace {

struct BufReader {
    const uint8_t *data;
    size_t size;
    size_t pos = 0;

    bool read(void *dst, size_t n) {
        if (pos + n > size) return false;
        if (dst) std::memcpy(dst, data + pos, n);
        pos += n;
        return true;
    }
    bool u32(uint32_t &v) {
        uint8_t b[4];
        if (!read(b, 4)) return false;
        v = uint32_t(b[0]) | (uint32_t(b[1]) << 8) | (uint32_t(b[2]) << 16) | (uint32_t(b[3]) << 24);
        return true;
    }
    bool i32(int32_t &v) {
        uint32_t u = 0;
        if (!u32(u)) return false;
        v = static_cast<int32_t>(u);
        return true;
    }
    bool f32(float &v) {
        uint32_t u = 0;
        if (!u32(u)) return false;
        std::memcpy(&v, &u, 4);
        return true;
    }
    bool cstr(std::string &out) {
        out.clear();
        while (pos < size) {
            char c = static_cast<char>(data[pos++]);
            if (c == '\0') return true;
            out.push_back(c);
            if (out.size() > 256) return false;
        }
        return false;
    }
};

std::string toLower(std::string s) {
    for (char &c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

bool decodePngMem(const uint8_t *buf, size_t len, std::vector<uint8_t> &rgba, uint32_t &w, uint32_t &h) {
    if (len < 8 || png_sig_cmp(buf, 0, 8) != 0) return false;
    png_image img;
    std::memset(&img, 0, sizeof(img));
    img.version = PNG_IMAGE_VERSION;
    if (!png_image_begin_read_from_memory(&img, buf, len)) return false;
    img.format = PNG_FORMAT_RGBA;
    w = img.width;
    h = img.height;
    rgba.resize(PNG_IMAGE_SIZE(img));
    bool ok = png_image_finish_read(&img, nullptr, rgba.data(), 0, nullptr) != 0;
    png_image_free(&img);
    return ok;
}

bool decodeJpegMem(const uint8_t *buf, size_t len, std::vector<uint8_t> &rgba, uint32_t &w, uint32_t &h) {
    if (len < 3 || buf[0] != 0xFF || buf[1] != 0xD8) return false;
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_mem_src(&cinfo, buf, static_cast<unsigned long>(len));
    if (jpeg_read_header(&cinfo, TRUE) != JPEG_HEADER_OK) {
        jpeg_destroy_decompress(&cinfo);
        return false;
    }
    cinfo.out_color_space = JCS_EXT_RGBA;
    jpeg_start_decompress(&cinfo);
    w = cinfo.output_width;
    h = cinfo.output_height;
    rgba.resize(size_t(w) * h * 4);
    while (cinfo.output_scanline < cinfo.output_height) {
        uint8_t *row = rgba.data() + size_t(cinfo.output_scanline) * w * 4;
        jpeg_read_scanlines(&cinfo, &row, 1);
    }
    jpeg_finish_decompress(&cinfo);
    jpeg_destroy_decompress(&cinfo);
    return true;
}

bool decodeWebpMem(const uint8_t *buf, size_t len, std::vector<uint8_t> &rgba, uint32_t &w, uint32_t &h) {
    if (len < 12 || std::memcmp(buf, "RIFF", 4) != 0 || std::memcmp(buf + 8, "WEBP", 4) != 0) return false;
    int iw = 0, ih = 0;
    uint8_t *out = WebPDecodeRGBA(buf, len, &iw, &ih);
    if (!out || iw <= 0 || ih <= 0) return false;
    w = static_cast<uint32_t>(iw);
    h = static_cast<uint32_t>(ih);
    rgba.assign(out, out + size_t(w) * h * 4);
    WebPFree(out);
    return true;
}

struct AvMemCtx {
    const uint8_t *data;
    size_t size;
    size_t pos;
};

int avReadPacket(void *opaque, uint8_t *buf, int buf_size) {
    auto *c = static_cast<AvMemCtx *>(opaque);
    if (c->pos >= c->size) return AVERROR_EOF;
    size_t n = std::min<size_t>(static_cast<size_t>(buf_size), c->size - c->pos);
    std::memcpy(buf, c->data + c->pos, n);
    c->pos += n;
    return static_cast<int>(n);
}

int64_t avSeek(void *opaque, int64_t offset, int whence) {
    auto *c = static_cast<AvMemCtx *>(opaque);
    if (whence == AVSEEK_SIZE) return static_cast<int64_t>(c->size);
    int64_t np = 0;
    if (whence == SEEK_SET) np = offset;
    else if (whence == SEEK_CUR) np = static_cast<int64_t>(c->pos) + offset;
    else if (whence == SEEK_END) np = static_cast<int64_t>(c->size) + offset;
    else return -1;
    if (np < 0 || np > static_cast<int64_t>(c->size)) return -1;
    c->pos = static_cast<size_t>(np);
    return np;
}

// Generic fallback decoder (GIF, BMP, TGA, DDS, EXR, etc.) via libavformat/libavcodec
bool decodeAvMem(const uint8_t *buf, size_t len, std::vector<uint8_t> &rgba, uint32_t &w, uint32_t &h) {
    AVFormatContext *fmt = avformat_alloc_context();
    if (!fmt) return false;
    uint8_t *ioBuf = static_cast<uint8_t *>(av_malloc(32768));
    AvMemCtx ctx{buf, len, 0};
    AVIOContext *avio = avio_alloc_context(ioBuf, 32768, 0, &ctx, avReadPacket, nullptr, avSeek);
    fmt->pb = avio;
    fmt->flags |= AVFMT_FLAG_CUSTOM_IO;

    bool ok = false;
    if (avformat_open_input(&fmt, nullptr, nullptr, nullptr) == 0) {
        if (avformat_find_stream_info(fmt, nullptr) >= 0) {
            int si = av_find_best_stream(fmt, AVMEDIA_TYPE_VIDEO, -1, -1, nullptr, 0);
            if (si >= 0) {
                const AVCodec *codec = avcodec_find_decoder(fmt->streams[si]->codecpar->codec_id);
                if (codec) {
                    AVCodecContext *cc = avcodec_alloc_context3(codec);
                    avcodec_parameters_to_context(cc, fmt->streams[si]->codecpar);
                    if (avcodec_open2(cc, codec, nullptr) == 0) {
                        AVPacket *pkt = av_packet_alloc();
                        AVFrame *frm = av_frame_alloc();
                        while (av_read_frame(fmt, pkt) >= 0) {
                            if (pkt->stream_index == si) {
                                if (avcodec_send_packet(cc, pkt) == 0 && avcodec_receive_frame(cc, frm) == 0) {
                                    w = static_cast<uint32_t>(frm->width);
                                    h = static_cast<uint32_t>(frm->height);
                                    rgba.resize(size_t(w) * h * 4);
                                    SwsContext *sws = sws_getContext(
                                        frm->width, frm->height, static_cast<AVPixelFormat>(frm->format),
                                        frm->width, frm->height, AV_PIX_FMT_RGBA,
                                        SWS_BILINEAR, nullptr, nullptr, nullptr);
                                    if (sws) {
                                        uint8_t *dstData[4] = {rgba.data(), nullptr, nullptr, nullptr};
                                        int dstLinesize[4] = {int(w * 4), 0, 0, 0};
                                        sws_scale(sws, frm->data, frm->linesize, 0, frm->height, dstData, dstLinesize);
                                        sws_freeContext(sws);
                                        ok = true;
                                    }
                                    av_packet_unref(pkt);
                                    break;
                                }
                            }
                            av_packet_unref(pkt);
                        }
                        av_frame_free(&frm);
                        av_packet_free(&pkt);
                    }
                    avcodec_free_context(&cc);
                }
            }
        }
        avformat_close_input(&fmt);
    } else {
        avformat_free_context(fmt);
    }
    if (avio) {
        av_freep(&avio->buffer);
        avio_context_free(&avio);
    }
    return ok;
}

void applyTextureParams(GLuint texId, uint32_t flags, bool hasMips) {
    glBindTexture(GL_TEXTURE_2D, texId);
    GLint wrap = (flags & 2) ? GL_CLAMP_TO_EDGE : GL_REPEAT;
    GLint mag = (flags & 1) ? GL_NEAREST : GL_LINEAR;
    GLint minf = (flags & 1)
        ? (hasMips ? GL_NEAREST_MIPMAP_NEAREST : GL_NEAREST)
        : (hasMips ? GL_LINEAR_MIPMAP_LINEAR : GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wrap);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wrap);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, mag);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, minf);
}

} // namespace

TextureManager::TextureManager(const VFS &vfs) : m_vfs(vfs) {
    m_white = makeSolid(255, 255, 255, 255);
    m_black = makeSolid(0, 0, 0, 255);
    m_normal = makeSolid(128, 128, 255, 255);
}

std::shared_ptr<Texture> TextureManager::makeSolid(uint8_t r, uint8_t g, uint8_t b, uint8_t a) {
    auto t = std::make_shared<Texture>();
    uint8_t px[4] = {r, g, b, a};
    glGenTextures(1, &t->id);
    glBindTexture(GL_TEXTURE_2D, t->id);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, px);
    applyTextureParams(t->id, 0, false);
    return t;
}

std::shared_ptr<Texture> TextureManager::loadImageBytes(const uint8_t *buf, size_t len, uint32_t flags) {
    std::vector<uint8_t> rgba;
    uint32_t w = 0, h = 0;
    bool ok = decodePngMem(buf, len, rgba, w, h) ||
              decodeJpegMem(buf, len, rgba, w, h) ||
              decodeWebpMem(buf, len, rgba, w, h) ||
              decodeAvMem(buf, len, rgba, w, h);
    if (!ok || w == 0 || h == 0) return nullptr;

    auto t = std::make_shared<Texture>();
    t->texWidth = w;
    t->texHeight = h;
    t->imgWidth = w;
    t->imgHeight = h;
    t->format = 0;
    t->flags = flags;
    glGenTextures(1, &t->id);
    glBindTexture(GL_TEXTURE_2D, t->id);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, static_cast<GLsizei>(w), static_cast<GLsizei>(h),
                 0, GL_RGBA, GL_UNSIGNED_BYTE, rgba.data());
    glGenerateMipmap(GL_TEXTURE_2D);
    applyTextureParams(t->id, flags, true);
    return t;
}

std::shared_ptr<Texture> TextureManager::loadTexBytes(const std::vector<uint8_t> &buf) {
    BufReader r{buf.data(), buf.size(), 0};
    std::string magic;
    if (!r.cstr(magic) || magic.rfind("TEXV", 0) != 0) return nullptr;
    if (!r.cstr(magic) || magic.rfind("TEXI", 0) != 0) return nullptr;

    int32_t format = 0;
    uint32_t flags = 0, texW = 0, texH = 0, imgW = 0, imgH = 0, unk0 = 0;
    if (!r.i32(format) || !r.u32(flags) || !r.u32(texW) || !r.u32(texH) ||
        !r.u32(imgW) || !r.u32(imgH) || !r.u32(unk0)) return nullptr;

    if (!r.cstr(magic) || magic.rfind("TEXB", 0) != 0) return nullptr;
    int texbVer = std::atoi(magic.c_str() + 4);

    uint32_t imageCount = 0;
    if (!r.u32(imageCount) || imageCount == 0 || imageCount > 256) return nullptr;

    int32_t freeImgFmt = -1;
    if (texbVer >= 3) {
        if (!r.i32(freeImgFmt)) return nullptr;
    }
    if (texbVer >= 4) {
        uint32_t isVideo = 0;
        if (!r.u32(isVideo)) return nullptr;
        if (freeImgFmt == -1 && isVideo == 1) freeImgFmt = 35; // mp4 container marker
    }

    auto tex = std::make_shared<Texture>();
    tex->format = format;
    tex->flags = flags;
    tex->texWidth = texW;
    tex->texHeight = texH;
    tex->imgWidth = imgW > 0 ? imgW : texW;
    tex->imgHeight = imgH > 0 ? imgH : texH;

    bool uploaded = false;
    uint32_t uploadedMips = 0;

    for (uint32_t imgIdx = 0; imgIdx < imageCount; ++imgIdx) {
        uint32_t mipCount = 0;
        if (!r.u32(mipCount) || mipCount > 32) return nullptr;

        for (uint32_t m = 0; m < mipCount; ++m) {
            uint32_t mw = 0, mh = 0, isLz4 = 0, decompSz = 0, byteSz = 0;
            if (!r.u32(mw) || !r.u32(mh)) return nullptr;
            if (texbVer >= 2) {
                if (!r.u32(isLz4) || !r.u32(decompSz)) return nullptr;
            }
            if (!r.u32(byteSz) || r.pos + byteSz > r.size) return nullptr;
            const uint8_t *raw = r.data + r.pos;
            r.pos += byteSz;

            if (imgIdx != 0) continue;

            std::vector<uint8_t> unpacked;
            const uint8_t *payload = raw;
            size_t payloadSz = byteSz;
            if (isLz4 && decompSz > 0) {
                unpacked.resize(decompSz);
                int dec = LZ4_decompress_safe(reinterpret_cast<const char *>(raw),
                                              reinterpret_cast<char *>(unpacked.data()),
                                              static_cast<int>(byteSz), static_cast<int>(decompSz));
                if (dec < 0) continue;
                payload = unpacked.data();
                payloadSz = static_cast<size_t>(dec);
            }

            if (m == 0 && (freeImgFmt >= 0 ||
                (payloadSz >= 8 && std::memcmp(payload, "\x89PNG\r\n\x1a\n", 8) == 0) ||
                (payloadSz >= 3 && payload[0] == 0xFF && payload[1] == 0xD8) ||
                (payloadSz >= 6 && std::memcmp(payload, "GIF8", 4) == 0) ||
                (payloadSz >= 12 && std::memcmp(payload, "RIFF", 4) == 0 && std::memcmp(payload + 8, "WEBP", 4) == 0))) {
                auto emb = loadImageBytes(payload, payloadSz, flags);
                if (emb) {
                    tex->id = emb->id;
                    emb->id = 0;
                    tex->texWidth = emb->texWidth;
                    tex->texHeight = emb->texHeight;
                    tex->imgWidth = (imgW > 0 && imgW <= emb->texWidth) ? imgW : emb->texWidth;
                    tex->imgHeight = (imgH > 0 && imgH <= emb->texHeight) ? imgH : emb->texHeight;
                    tex->format = 0;
                    uploaded = true;
                    uploadedMips = 2;
                }
                continue;
            }

            if (freeImgFmt >= 0) continue;

            if (m == 0) {
                glGenTextures(1, &tex->id);
                glBindTexture(GL_TEXTURE_2D, tex->id);
                glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
                tex->texWidth = mw;
                tex->texHeight = mh;
            } else if (!tex->id) {
                continue;
            } else {
                glBindTexture(GL_TEXTURE_2D, tex->id);
            }

            if (format == 0) {
                glTexImage2D(GL_TEXTURE_2D, static_cast<GLint>(m), GL_RGBA8, mw, mh, 0, GL_RGBA, GL_UNSIGNED_BYTE, payload);
                uploaded = true; uploadedMips = m + 1;
            } else if (format == 4) {
                glCompressedTexImage2D(GL_TEXTURE_2D, static_cast<GLint>(m), GL_COMPRESSED_RGBA_S3TC_DXT5_EXT, mw, mh, 0, static_cast<GLsizei>(payloadSz), payload);
                uploaded = true; uploadedMips = m + 1;
            } else if (format == 6) {
                glCompressedTexImage2D(GL_TEXTURE_2D, static_cast<GLint>(m), GL_COMPRESSED_RGBA_S3TC_DXT3_EXT, mw, mh, 0, static_cast<GLsizei>(payloadSz), payload);
                uploaded = true; uploadedMips = m + 1;
            } else if (format == 7) {
                glCompressedTexImage2D(GL_TEXTURE_2D, static_cast<GLint>(m), GL_COMPRESSED_RGBA_S3TC_DXT1_EXT, mw, mh, 0, static_cast<GLsizei>(payloadSz), payload);
                uploaded = true; uploadedMips = m + 1;
            } else if (format == 8) {
                // RG88: upload as GL_RG8 (WE shaders use ConvertTextureFormat / TEXnFORMAT=8 or .rg directly)
                glTexImage2D(GL_TEXTURE_2D, static_cast<GLint>(m), GL_RG8, mw, mh, 0, GL_RG, GL_UNSIGNED_BYTE, payload);
                uploaded = true; uploadedMips = m + 1;
            } else if (format == 9) {
                // R8: upload as GL_R8 (opacity masks read .r)
                glTexImage2D(GL_TEXTURE_2D, static_cast<GLint>(m), GL_R8, mw, mh, 0, GL_RED, GL_UNSIGNED_BYTE, payload);
                uploaded = true; uploadedMips = m + 1;
            } else if (format == 12 && epoxy_has_gl_extension("GL_ARB_texture_compression_bptc")) {
                glCompressedTexImage2D(GL_TEXTURE_2D, static_cast<GLint>(m), GL_COMPRESSED_RGBA_BPTC_UNORM_ARB, mw, mh, 0, static_cast<GLsizei>(payloadSz), payload);
                uploaded = true; uploadedMips = m + 1;
            }
        }
    }

    if (!uploaded || !tex->id) return nullptr;

    if (freeImgFmt < 0) {
        glBindTexture(GL_TEXTURE_2D, tex->id);
        if (uploadedMips == 1 && (format == 0 || format == 8 || format == 9)) {
            glGenerateMipmap(GL_TEXTURE_2D);
            uploadedMips = 2;
        } else if (uploadedMips > 1) {
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, static_cast<GLint>(uploadedMips - 1));
        }
        applyTextureParams(tex->id, flags, uploadedMips > 1);
    }

    // Optional TEXS spritesheet metadata
    if (r.pos + 9 <= r.size && std::memcmp(r.data + r.pos, "TEXS", 4) == 0) {
        if (r.cstr(magic) && magic.rfind("TEXS", 0) == 0) {
            int texsVer = std::atoi(magic.c_str() + 4);
            uint32_t fcnt = 0;
            if (r.u32(fcnt) && fcnt > 0 && fcnt < 4096) {
                if (texsVer >= 3) {
                    r.u32(tex->spriteW);
                    r.u32(tex->spriteH);
                }
                tex->isSprite = true;
                tex->frames.reserve(fcnt);
                for (uint32_t i = 0; i < fcnt; ++i) {
                    SpriteFrame fr;
                    if (!r.i32(fr.imageId) || !r.f32(fr.frametime)) break;
                    if (texsVer == 1) {
                        int32_t ix, iy, iwx, iwy, ihx, ihy;
                        if (!r.i32(ix) || !r.i32(iy) || !r.i32(iwx) || !r.i32(iwy) || !r.i32(ihx) || !r.i32(ihy)) break;
                        fr.x = float(ix); fr.y = float(iy);
                        fr.wx = float(iwx); fr.wy = float(iwy);
                        fr.hx = float(ihx); fr.hy = float(ihy);
                    } else {
                        if (!r.f32(fr.x) || !r.f32(fr.y) || !r.f32(fr.wx) || !r.f32(fr.wy) || !r.f32(fr.hx) || !r.f32(fr.hy)) break;
                    }
                    tex->frames.push_back(fr);
                }
            }
        }
    }

    return tex;
}

std::shared_ptr<Texture> TextureManager::get(const std::string &name) {
    if (name.empty()) return m_white;
    std::string norm = VFS::normalize(name);
    std::string low = toLower(norm);
    auto it = m_cache.find(low);
    if (it != m_cache.end()) return it->second;

    if (low == "util/white" || low == "materials/util/white" || low == "white") {
        return m_white;
    }
    if (low == "util/black" || low == "materials/util/black" || low == "black") {
        return m_black;
    }

    std::vector<std::string> cands = {
        "materials/" + norm + ".tex",
        norm + ".tex",
        "materials/" + norm,
        norm,
        "materials/" + norm + ".png",
        "materials/" + norm + ".jpg",
        norm + ".png",
        norm + ".jpg",
    };

    std::shared_ptr<Texture> res;
    std::vector<uint8_t> bytes;
    for (const auto &c : cands) {
        if (!m_vfs.readBytes(c, bytes) || bytes.empty()) continue;
        if (bytes.size() >= 4 && std::memcmp(bytes.data(), "TEXV", 4) == 0) {
            res = loadTexBytes(bytes);
        } else {
            res = loadImageBytes(bytes.data(), bytes.size(), 0);
        }
        if (res) break;
    }

    if (!res) {
        std::fprintf(stderr, "[we-tex] missing texture: %s\n", name.c_str());
        res = m_white;
    }
    m_cache[low] = res;
    return res;
}
