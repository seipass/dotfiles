#pragma once
#include <cstdint>
#include <filesystem>
#include <string>
#include <unordered_map>
#include <vector>

class VFS {
public:
    bool mountPkg(const std::filesystem::path &pkgPath);
    void addDir(const std::filesystem::path &dir);
    void mountAssetsDir(const std::filesystem::path &assetsDir);

    bool exists(const std::string &relPath) const;
    bool readBytes(const std::string &relPath, std::vector<uint8_t> &out) const;
    bool readText(const std::string &relPath, std::string &out) const;
    std::string resolveOnDisk(const std::string &relPath) const;

    static std::string normalize(const std::string &p);

private:
    struct PkgSlice {
        size_t pkgIdx;
        size_t offset;
        size_t length;
    };
    std::vector<std::vector<uint8_t>> m_pkgBuffers;
    std::unordered_map<std::string, PkgSlice> m_pkgEntries; // lowercase key -> slice
    std::vector<std::filesystem::path> m_dirs;
    std::filesystem::path m_assetsDir;
    std::unordered_map<std::string, std::filesystem::path> m_assetsIndex; // lowercase rel -> full path
};
