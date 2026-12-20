#include "vfs.hpp"
#include <algorithm>
#include <cctype>
#include <cstring>
#include <fstream>

namespace fs = std::filesystem;

static std::string toLower(std::string s) {
    for (char &c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string VFS::normalize(const std::string &p) {
    std::string s = p;
    for (char &c : s) {
        if (c == '\\') c = '/';
    }
    while (!s.empty() && s[0] == '/') s.erase(s.begin());
    while (s.size() >= 2 && s[0] == '.' && s[1] == '/') s.erase(0, 2);
    return s;
}

static bool readFileDisk(const fs::path &p, std::vector<uint8_t> &out) {
    std::ifstream f(p, std::ios::binary | std::ios::ate);
    if (!f) return false;
    auto sz = f.tellg();
    if (sz < 0) return false;
    out.resize(static_cast<size_t>(sz));
    f.seekg(0, std::ios::beg);
    if (sz > 0 && !f.read(reinterpret_cast<char *>(out.data()), sz)) return false;
    return true;
}

bool VFS::mountPkg(const fs::path &pkgPath) {
    std::vector<uint8_t> buf;
    if (!readFileDisk(pkgPath, buf) || buf.size() < 16) return false;

    size_t pos = 0;
    auto readU32 = [&](uint32_t &v) -> bool {
        if (pos + 4 > buf.size()) return false;
        v = uint32_t(buf[pos]) | (uint32_t(buf[pos+1]) << 8) |
            (uint32_t(buf[pos+2]) << 16) | (uint32_t(buf[pos+3]) << 24);
        pos += 4;
        return true;
    };
    auto readStr = [&](std::string &s) -> bool {
        uint32_t len = 0;
        if (!readU32(len) || len > 16384 || pos + len > buf.size()) return false;
        s.assign(reinterpret_cast<const char *>(buf.data() + pos), len);
        pos += len;
        return true;
    };

    std::string magic;
    if (!readStr(magic) || magic.rfind("PKGV", 0) != 0) return false;
    uint32_t count = 0;
    if (!readU32(count) || count > 200000) return false;

    struct RawEntry { std::string name; uint32_t off; uint32_t len; };
    std::vector<RawEntry> entries(count);
    for (uint32_t i = 0; i < count; ++i) {
        if (!readStr(entries[i].name) || !readU32(entries[i].off) || !readU32(entries[i].len))
            return false;
    }
    size_t dataBase = pos;
    size_t pkgIdx = m_pkgBuffers.size();
    m_pkgBuffers.push_back(std::move(buf));
    const size_t totalSz = m_pkgBuffers.back().size();

    for (const auto &e : entries) {
        size_t absOff = dataBase + e.off;
        if (absOff + e.len > totalSz) continue;
        std::string key = toLower(normalize(e.name));
        m_pkgEntries[key] = PkgSlice{pkgIdx, absOff, e.len};
    }
    return true;
}

void VFS::addDir(const fs::path &dir) {
    if (fs::is_directory(dir)) m_dirs.push_back(dir);
}

void VFS::mountAssetsDir(const fs::path &assetsDir) {
    if (!fs::is_directory(assetsDir)) return;
    m_assetsDir = assetsDir;
    m_dirs.push_back(assetsDir);

    // Index assets/effects/<name>/{shaders,materials,models,particles}/... so e.g.
    // "shaders/effects/waterwaves.frag" and "materials/effects/waterwaves.json" resolve immediately.
    std::error_code ec;
    fs::path effRoot = assetsDir / "effects";
    if (fs::is_directory(effRoot, ec)) {
        for (const auto &effDir : fs::directory_iterator(effRoot, ec)) {
            if (!effDir.is_directory(ec)) continue;
            for (const auto &entry : fs::recursive_directory_iterator(effDir.path(), ec)) {
                if (!entry.is_regular_file(ec)) continue;
                fs::path relFromEff = fs::relative(entry.path(), effDir.path(), ec);
                if (!ec) {
                    std::string k = toLower(normalize(relFromEff.string()));
                    if (m_assetsIndex.find(k) == m_assetsIndex.end()) {
                        m_assetsIndex[k] = entry.path();
                    }
                }
            }
        }
    }
    // Also index shaders/materials/particles/models directly under assetsDir (case-insensitive)
    for (const char *sub : {"shaders", "materials", "models", "particles", "effects"}) {
        fs::path p = assetsDir / sub;
        if (!fs::is_directory(p, ec)) continue;
        for (const auto &entry : fs::recursive_directory_iterator(p, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            fs::path rel = fs::relative(entry.path(), assetsDir, ec);
            if (!ec) {
                std::string k = toLower(normalize(rel.string()));
                m_assetsIndex[k] = entry.path();
            }
        }
    }
}

bool VFS::exists(const std::string &relPath) const {
    std::string norm = normalize(relPath);
    std::string low = toLower(norm);
    if (m_pkgEntries.count(low)) return true;
    for (const auto &d : m_dirs) {
        std::error_code ec;
        if (fs::is_regular_file(d / norm, ec)) return true;
    }
    return m_assetsIndex.count(low) > 0;
}

bool VFS::readBytes(const std::string &relPath, std::vector<uint8_t> &out) const {
    std::string norm = normalize(relPath);
    std::string low = toLower(norm);
    auto it = m_pkgEntries.find(low);
    if (it != m_pkgEntries.end()) {
        const auto &sl = it->second;
        const auto &buf = m_pkgBuffers[sl.pkgIdx];
        out.assign(buf.begin() + sl.offset, buf.begin() + sl.offset + sl.length);
        return true;
    }
    for (const auto &d : m_dirs) {
        std::error_code ec;
        fs::path full = d / norm;
        if (fs::is_regular_file(full, ec) && readFileDisk(full, out)) return true;
    }
    auto ait = m_assetsIndex.find(low);
    if (ait != m_assetsIndex.end()) {
        return readFileDisk(ait->second, out);
    }
    return false;
}

bool VFS::readText(const std::string &relPath, std::string &out) const {
    std::vector<uint8_t> bytes;
    if (!readBytes(relPath, bytes)) return false;
    // Strip UTF-8 BOM if present
    size_t start = 0;
    if (bytes.size() >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) start = 3;
    out.assign(reinterpret_cast<const char *>(bytes.data() + start), bytes.size() - start);
    return true;
}

std::string VFS::resolveOnDisk(const std::string &relPath) const {
    std::string norm = normalize(relPath);
    std::string low = toLower(norm);
    for (const auto &d : m_dirs) {
        std::error_code ec;
        fs::path full = d / norm;
        if (fs::is_regular_file(full, ec)) return full.string();
    }
    auto ait = m_assetsIndex.find(low);
    if (ait != m_assetsIndex.end()) return ait->second.string();
    return {};
}
