#ifndef CHDB_HELPER_H
#define CHDB_HELPER_H

#include "postgres.h"

#include "utils/guc.h"

/*
 * File descriptors for one clickhouse local process.
 *
 *   fd 0   Native blocks from Postgres for COPY TO
 *   fd 1   Native blocks to Postgres for COPY FROM or SELECT
 *   fd 2   error messages
 *   fd 3   query script, closed after writing
 *
 * ClickHouse returns zero on success. Postgres counts rows itself.
 */
typedef struct chdbHelper chdbHelper;

typedef struct chdbHelperContext {
    uint16_t max_memory;  /* max_memory_usage setting in MB, 0 for none */
    uint16_t max_threads; /* max_threads setting, 0 for none */
    uint16_t max_parsers; /* max_parsing_threads setting, 0 for none */
    bool insert;          /* Postgres writes rows to stdin instead of reading stdout */
    /* Allow clickhouse local to use host cloud credentials. */
    bool host_credentials;
    const char* program; /* Search PATH for names without a slash. */
} chdbHelperContext;

extern chdbHelper*
chdb_helper_start(
    chdbHelperContext* ctx,
    const char* query,
    const char* const* names,
    const char* const* values,
    size_t nparams
);

/*
 * True when the current user has the privileges of a role named in `roles`, the
 * value of a host_credentials_roles GUC, and so may use the cloud credentials
 * of the host. A role that has since been dropped allows none.
 */
extern bool
chdb_may_use_host_credentials(const char* roles);

/* GUC check hook for host_credentials_roles: a list of existing roles. */
extern bool
chdb_check_host_credentials_roles(char** newval, void** extra, GucSource source);

/*
 * Reads up to `len` bytes of Native output into `buf`. Returns number of bytes
 * read, or zero at end of stream. Reports helper failures as errors.
 */
extern size_t
chdb_helper_recv(chdbHelper* helper, void* buf, size_t len);

/* Sends one Native block, raising if the helper has gone. */
extern void
chdb_helper_write(chdbHelper* helper, const void* p, size_t len);

/* Ends the stream and waits for the helper, raising unless it exited cleanly. */
extern void
chdb_helper_finish(chdbHelper* helper);

#endif /* CHDB_HELPER_H */
