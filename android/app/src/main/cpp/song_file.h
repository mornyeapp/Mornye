#pragma once

#include <fcntl.h>
#include <unistd.h>

#include <cstdio>

// Opens a song to read from its start. Android may refuse to open the lease
// of a chosen folder again: that one is read through a duplicate.
inline FILE *openSongFile(const char *path) {
    if (FILE *file = std::fopen(path, "rb")) return file;
    int lease = -1;
    if (std::sscanf(path, "/proc/self/fd/%d", &lease) != 1) return nullptr;
    const int copy = fcntl(lease, F_DUPFD_CLOEXEC, 0);
    if (copy < 0) return nullptr;
    FILE *file = lseek(copy, 0, SEEK_SET) == 0 ? fdopen(copy, "rb") : nullptr;
    if (!file) close(copy);
    return file;
}
