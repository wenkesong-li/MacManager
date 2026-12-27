#pragma once
#include <stdint.h>
#include <sys/types.h>

// macOS exports libarchive but does not ship its development headers. Only
// expose the small, streaming subset used by the app. The caller owns the fd.
struct archive;
struct archive_entry;
struct archive *archive_read_new(void);
int archive_read_add_passphrase(struct archive *, const char *);
int mm_archive_is_zip(struct archive *);
int mm_archive_open_reader(struct archive *, int fd);
int archive_read_next_header(struct archive *, struct archive_entry **);
const char *mm_archive_path(struct archive_entry *);
int mm_archive_kind(struct archive_entry *);  // 1 regular, 2 directory, 0 unsupported
int archive_entry_is_encrypted(struct archive_entry *);
int64_t archive_entry_size(struct archive_entry *);
int archive_entry_size_is_set(struct archive_entry *);
ssize_t archive_read_data(struct archive *, void *, size_t);
int archive_read_data_skip(struct archive *);
int archive_read_free(struct archive *);

struct archive *archive_write_new(void);
int archive_write_set_passphrase(struct archive *, const char *);
int archive_write_set_format_zip(struct archive *);
int archive_write_set_format_7zip(struct archive *);
int archive_write_set_format_pax_restricted(struct archive *);
int archive_write_add_filter_gzip(struct archive *);
int archive_write_set_format_option(struct archive *, const char *module, const char *option, const char *value);
int archive_write_set_filter_option(struct archive *, const char *module, const char *option, const char *value);
int archive_write_open_fd(struct archive *, int fd);
int mm_archive_header(struct archive *, const char *, int isDirectory, int64_t size, time_t modified);
ssize_t archive_write_data(struct archive *, const void *, size_t);
int archive_write_finish_entry(struct archive *);
int archive_write_close(struct archive *);
int archive_write_free(struct archive *);
const char *archive_error_string(struct archive *);
