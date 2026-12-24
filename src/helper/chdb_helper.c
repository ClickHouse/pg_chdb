/*
 * Runs one chDB query and exits.
 *
 * This is the only program in the distribution that links libchdb. It holds no
 * Postgres state and the postmaster does not know it exists, so libchdb may
 * abort or segfault on an allocation failure without costing more than the
 * command that provoked it. See src/helper.c.
 *
 * Read setup payload from CHDB_SETUP_FD
 * Read Native blocks from stdin for CHDB_CMD_INSERT, write them to stdout otherwise
 * Write errors to stderr and return nonzero status when backend must raise
 */

#include <assert.h>
#include <errno.h>
#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "chdb.h"

#include "../setup.h"

/* Native is the only format either direction crosses in. */
static const char native_format[] = "Native";

/* Native bytes moved in one read or write. */
#define CHDB_HELPER_IO_BYTES (256 * 1024)

static void fail(const char* what) {
    fprintf(stderr, "%s\n", what);
    exit(1);
}

static void* not_null(void* p) {
    if (!p) {
        fail("chdb: out of memory");
    }

    return p;
}

/* The whole setup payload, which the backend closes once it has written it. */
static char* read_setup(size_t* len) {
    size_t cap = 64 * 1024;
    size_t got = 0;
    char* buf  = not_null(malloc(cap));

    for (;;) {
        if (got == cap) {
            cap *= 2;
            if (cap > CHDB_SETUP_MAX) {
                fail("chdb: setup payload is too large");
            }
            buf = not_null(realloc(buf, cap));
        }
        ssize_t n = read(CHDB_SETUP_FD, buf + got, cap - got);
        if (n > 0) {
            got += (size_t)n;
        } else if (n == 0) {
            break;
        } else if (errno != EINTR) {
            fail("chdb: could not read the setup payload");
        }
    }
    *len = got;

    return buf;
}

typedef struct cursor {
    const char* at;
    const char* end;
} cursor;

static uint8_t take1(cursor* c) {
    if (c->at == c->end) {
        fail("chdb: setup payload is truncated");
    }

    return (uint8_t)*c->at++;
}

static uint16_t take2(cursor* c) {
    if ((size_t)(c->end - c->at) < sizeof(uint16_t)) {
        fail("chdb: setup payload is truncated");
    }
    uint16_t val;
    memcpy(&val, c->at, sizeof(val));
    c->at += sizeof(val);

    return val;
}

/* Borrowed from the setup payload, which the process holds to the end. */
typedef struct str {
    const char* data;
    size_t len;
} str;

static str take_str(cursor* c) {
    if ((size_t)(c->end - c->at) < sizeof(uint32_t)) {
        fail("chdb: setup payload is truncated");
    }
    uint32_t len;
    memcpy(&len, c->at, sizeof(len));
    c->at += sizeof(len);

    if ((size_t)(c->end - c->at) < len) {
        fail("chdb: setup payload is truncated");
    }
    str val = { c->at, len };
    c->at += len;

    return val;
}

/* Parameters as the _n entry points take them; string data is borrowed. */
typedef struct params {
    const char** names;
    const size_t* name_lens;
    const char** values;
    const size_t* value_lens;
    size_t count;
} params;

/*
 * Read a name/value list from the setup payload. The arrays are allocated
 * here, while their strings point into the setup payload.
 */
static params take_params(cursor* cur) {
    uint16_t count      = take2(cur);
    size_t nalloc       = count ? count : 1;
    const char** names  = not_null(calloc(nalloc, sizeof(*names)));
    size_t* name_lens   = not_null(calloc(nalloc, sizeof(*name_lens)));
    const char** values = not_null(calloc(nalloc, sizeof(*values)));
    size_t* value_lens  = not_null(calloc(nalloc, sizeof(*value_lens)));

    for (uint16_t i = 0; i < count; i++) {
        str name  = take_str(cur);
        str value = take_str(cur);

        names[i]      = name.data;
        name_lens[i]  = name.len;
        values[i]     = value.data;
        value_lens[i] = value.len;
    }

    params result = { names, name_lens, values, value_lens, count };
    return result;
}

/* False once the backend has gone, which is not ours to report. */
static bool write_all(const char* at, size_t len) {
    while (len) {
        ssize_t put = write(STDOUT_FILENO, at, len);

        if (put > 0) {
            at += put;
            len -= (size_t)put;
        } else if (errno != EINTR) {
            return false;
        }
    }

    return true;
}

/* COPY FROM: the query's Native blocks, straight out to the backend. */
static int run_select(chdb_connection conn, str query, const params* par) {
    chdb_result* stream = chdb_stream_query_with_params_n(
        conn,
        query.data,
        query.len,
        native_format,
        sizeof(native_format) - 1,
        par->names,
        par->name_lens,
        par->values,
        par->value_lens,
        par->count
    );
    const char* error = chdb_result_error(stream);
    int status        = EXIT_SUCCESS;

    if (error) {
        fprintf(stderr, "%s\n", error);
        chdb_destroy_query_result(stream);

        return EXIT_FAILURE;
    }

    for (;;) {
        chdb_result* chunk      = chdb_stream_fetch_result(conn, stream);
        const char* chunk_error = chdb_result_error(chunk);

        if (chunk_error) {
            fprintf(stderr, "%s\n", chunk_error);
            status = EXIT_FAILURE;
        } else {
            size_t len = chdb_result_length(chunk);

            if (len) {
                if (write_all(chdb_result_buffer(chunk), len)) {
                    chdb_destroy_query_result(chunk);
                    continue;
                }
                status = CHDB_HELPER_LOST_BACKEND;
            }
        }
        chdb_destroy_query_result(chunk);
        break; /* end of stream, or an error either side of it */
    }

    if (status) {
        chdb_stream_cancel_query(conn, stream);
    }
    chdb_destroy_query_result(stream);

    return status;
}

/*
 * Run queries unsupported by streaming API, including DESCRIBE
 * Buffer complete result in memory
 */
static int run_query(chdb_connection conn, str query, const params* par) {
    chdb_result* result = chdb_query_with_params_n(
        conn,
        query.data,
        query.len,
        native_format,
        sizeof(native_format) - 1,
        par->names,
        par->name_lens,
        par->values,
        par->value_lens,
        par->count
    );
    const char* error = chdb_result_error(result);
    int status        = 0;

    if (error) {
        fprintf(stderr, "%s\n", error);
        status = 1;
    } else {
        size_t len = chdb_result_length(result);

        if (len && !write_all(chdb_result_buffer(result), len)) {
            status = CHDB_HELPER_LOST_BACKEND;
        }
    }
    chdb_destroy_query_result(result);

    return status;
}

/* COPY TO: the backend's Native blocks, straight into the insert. */
static int run_insert(chdb_connection conn, str query, const params* par) {
    chdb_insert_stream stream = chdb_stream_insert_with_params_n(
        conn,
        query.data,
        query.len,
        native_format,
        sizeof(native_format) - 1,
        par->names,
        par->name_lens,
        par->values,
        par->value_lens,
        par->count
    );
    const char* error = chdb_stream_insert_error(stream);

    if (error) {
        fprintf(stderr, "%s\n", error);
        chdb_destroy_insert_stream(stream);

        return 1;
    }

    char* buf = not_null(malloc(CHDB_HELPER_IO_BYTES));
    for (;;) {
        ssize_t got = read(STDIN_FILENO, buf, CHDB_HELPER_IO_BYTES);

        if (got == 0) {
            break; /* the backend has sent every block */
        }
        if (got < 0) {
            if (errno == EINTR) {
                continue;
            }
            chdb_stream_cancel_insert(stream);
            chdb_destroy_insert_stream(stream);

            return CHDB_HELPER_LOST_BACKEND;
        }

        /* Appending blocks while the engine is behind, which is the throttle. */
        if (chdb_stream_append(stream, buf, (size_t)got) != CHDBSuccess) {
            error = chdb_stream_insert_error(stream);
            fprintf(stderr, "%s\n", error ? error : "chdb: append failed");
            chdb_stream_cancel_insert(stream);
            chdb_destroy_insert_stream(stream);

            return 1;
        }
    }

    chdb_result* done = chdb_stream_done(stream);
    error             = chdb_result_error(done);
    if (error) {
        fprintf(stderr, "%s\n", error);
    }
    chdb_destroy_query_result(done);
    chdb_destroy_insert_stream(stream);

    return error ? EXIT_FAILURE : EXIT_SUCCESS;
}

chdb_connection* open_connection(
    uint16_t max_mem,
    uint16_t max_threads,
    uint16_t max_parsers,
    str timezone,
    const params* format_settings
) {
    char threads_opt[24];
    snprintf(threads_opt, 24, "--max_threads=%" PRIu16, max_threads);
    char parse_opt[32];
    snprintf(parse_opt, 32, "--max_parsing_threads=%" PRIu16, max_parsers);
    char mem_opt[32];
    snprintf(
        mem_opt,
        32,
        "--max_memory_usage=%" PRIu64,
        (uint64_t)max_mem * 1024 * 1024
    );
    char tz_opt[128];
    snprintf(tz_opt, 128, "--session_timezone=%.*s", (int)timezone.len, timezone.data);

#ifdef CHDB_NO_FILE_ACCESS
    assert(strtod(CHDB_VERSION, NULL) >= 26.12);
#endif

#ifdef CHDB_NO_FILE_ACCESS
    enum { base_argc = 11 };
#else
    enum { base_argc = 10 };
#endif
    char* base_argv[base_argc] = {
        "chdb",
        "--allow_experimental_nullable_tuple_type",
        "--output_format_json_quote_denormals",
        "--output_format_native_write_json_as_string",
        "--output_format_native_encode_types_in_binary_format=0",
        "--date_time_output_format=iso",
#ifdef CHDB_NO_FILE_ACCESS
        "--restrict_local_filesystem_access",
#endif
        threads_opt,
        parse_opt,
        mem_opt,
        tz_opt,
    };
    int argc    = base_argc + (int)format_settings->count;
    char** argv = not_null(calloc((size_t)argc, sizeof(*argv)));
    memcpy(argv, base_argv, sizeof(base_argv));

    for (size_t i = 0; i < format_settings->count; i++) {
        size_t name_len  = format_settings->name_lens[i];
        size_t value_len = format_settings->value_lens[i];
        char* option     = not_null(malloc(2 + name_len + 1 + value_len + 1));
        char* at         = option;

        memcpy(at, "--", 2);
        at += 2;
        memcpy(at, format_settings->names[i], name_len);
        at += name_len;
        *at++ = '=';
        memcpy(at, format_settings->values[i], value_len);
        at += value_len;
        *at                 = '\0';
        argv[base_argc + i] = option;
    }

    chdb_connection* conn = chdb_connect(argc, argv);

    for (size_t i = 0; i < format_settings->count; i++) {
        free(argv[base_argc + i]);
    }
    free(argv);

    if (!conn) {
        fail("chdb: unable to connect to chDB");
    }

    return conn;
}

int main(void) {
    size_t len;
    char* setup            = read_setup(&len);
    cursor cur             = { setup, setup + len };
    chdbCmdType cmd_type   = take1(&cur);
    uint16_t max_mem       = take2(&cur);
    uint16_t max_threads   = take2(&cur);
    uint16_t max_parsers   = take2(&cur);
    str timezone           = take_str(&cur);
    str query              = take_str(&cur);
    params par             = take_params(&cur);
    params format_settings = take_params(&cur);

    /*
     * chDB's own handlers would unwind on a fatal signal, and the unwinder is
     * one of the things that fails when memory runs out. Leave the default
     * disposition so the backend sees a plain signal death.
     */
    chdb_set_signal_handlers_enabled(0);
    chdb_connection* conn =
        open_connection(max_mem, max_threads, max_parsers, timezone, &format_settings);

    int status = EXIT_FAILURE;
    switch (cmd_type) {
    case CHDB_CMD_SELECT:
        status = run_select(*conn, query, &par);
        break;
    case CHDB_CMD_INSERT:
        status = run_insert(*conn, query, &par);
        break;
    case CHDB_CMD_DESCRIBE:
        status = run_query(*conn, query, &par);
        break;
    default:
        fail("chdb: unknown command type");
    }

    fflush(stderr);
    chdb_close_conn(conn);

    return status;
}
