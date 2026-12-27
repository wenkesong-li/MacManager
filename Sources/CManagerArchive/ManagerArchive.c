#include "CManagerArchive.h"
#include <sys/stat.h>

int archive_read_support_filter_gzip(struct archive *);
int archive_read_support_filter_bzip2(struct archive *);
int archive_read_support_filter_xz(struct archive *);
int archive_read_support_format_zip(struct archive *);
int archive_read_support_format_7zip(struct archive *);
int archive_read_support_format_tar(struct archive *);
int archive_read_support_format_rar(struct archive *);
int archive_read_support_format_rar5(struct archive *);
int archive_read_open_fd(struct archive *, int, size_t);
int archive_format(struct archive *);

int mm_archive_is_zip(struct archive *reader) {
    // Public libarchive ARCHIVE_FORMAT_BASE_MASK and ARCHIVE_FORMAT_ZIP.
    return (archive_format(reader) & 0xff0000) == 0x50000;
}
const char *archive_entry_pathname_utf8(struct archive_entry *);
const char *archive_entry_pathname(struct archive_entry *);
mode_t archive_entry_filetype(struct archive_entry *);
const char *archive_entry_hardlink(struct archive_entry *);
const char *archive_entry_symlink(struct archive_entry *);
struct archive_entry *archive_entry_new(void);
void archive_entry_free(struct archive_entry *);
void archive_entry_set_pathname_utf8(struct archive_entry *, const char *);
void archive_entry_set_mode(struct archive_entry *, mode_t);
void archive_entry_set_size(struct archive_entry *, int64_t);
void archive_entry_set_mtime(struct archive_entry *, time_t, long);
int archive_write_header(struct archive *, struct archive_entry *);

int mm_archive_open_reader(struct archive *reader, int fd) {
    // Register just the codecs needed here. No external filter programs or
    // automatic extraction of file attributes, device nodes or links.
    if (archive_read_support_filter_gzip(reader) ||
        archive_read_support_filter_bzip2(reader) ||
        archive_read_support_filter_xz(reader) ||
        archive_read_support_format_zip(reader) ||
        archive_read_support_format_7zip(reader) ||
        archive_read_support_format_tar(reader) ||
        archive_read_support_format_rar(reader) ||
        archive_read_support_format_rar5(reader)) return -1;
    return archive_read_open_fd(reader, fd, 65536);
}

const char *mm_archive_path(struct archive_entry *entry) {
    const char *path = archive_entry_pathname_utf8(entry);
    return path ? path : archive_entry_pathname(entry);
}

int mm_archive_kind(struct archive_entry *entry) {
    if (archive_entry_hardlink(entry) || archive_entry_symlink(entry)) return 0;
    mode_t kind = archive_entry_filetype(entry);
    return kind == S_IFREG ? 1 : kind == S_IFDIR ? 2 : 0;
}

int mm_archive_header(struct archive *writer, const char *path, int directory, int64_t size, time_t modified) {
    struct archive_entry *entry = archive_entry_new();
    if (!entry) return -1;
    archive_entry_set_pathname_utf8(entry, path);
    archive_entry_set_mode(entry, directory ? S_IFDIR | 0755 : S_IFREG | 0644);
    archive_entry_set_size(entry, directory ? 0 : size);
    archive_entry_set_mtime(entry, modified, 0);
    int result = archive_write_header(writer, entry);
    archive_entry_free(entry);
    return result;
}
