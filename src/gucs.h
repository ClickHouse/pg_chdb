#ifndef CHDB_GUCS_H
#define CHDB_GUCS_H

/* Macro used to construct GUCs consistently for a namespace. */
#define CHDB_GUCS(ns)                                                                  \
    DefineCustomIntVariable(                                                           \
        ns ".max_memory",                                                              \
        "Memory budget for a chDB query.",                                             \
        "Zero leaves chDB to decide. Applied as max_memory_usage.",                    \
        &chdb_max_memory,                                                              \
        4096,                                                                          \
        0,                                                                             \
        INT32_MAX,                                                                     \
        PGC_SUSET,                                                                     \
        GUC_UNIT_MB,                                                                   \
        NULL,                                                                          \
        NULL,                                                                          \
        NULL                                                                           \
    );                                                                                 \
    DefineCustomIntVariable(                                                           \
        ns ".max_threads",                                                             \
        "Thread budget for a chDB query.",                                             \
        "Zero leaves chDB to decide. Applied as max_threads.",                         \
        &chdb_max_threads,                                                             \
        0,                                                                             \
        0,                                                                             \
        UINT16_MAX,                                                                    \
        PGC_SUSET,                                                                     \
        0,                                                                             \
        NULL,                                                                          \
        NULL,                                                                          \
        NULL                                                                           \
    );                                                                                 \
    DefineCustomIntVariable(                                                           \
        ns ".max_parsing_threads",                                                     \
        "Thread budget for parallel data parsing in a chDB query.",                    \
        "Zero leaves chDB to decide. Applied as max_parsing_threads.",                 \
        &chdb_max_parsers,                                                             \
        0,                                                                             \
        0,                                                                             \
        UINT16_MAX,                                                                    \
        PGC_SUSET,                                                                     \
        0,                                                                             \
        NULL,                                                                          \
        NULL,                                                                          \
        NULL                                                                           \
    );                                                                                 \
    DefineCustomStringVariable(                                                        \
        ns ".host_credentials_roles",                                                  \
        "Roles whose members may use the cloud credentials of the host.",              \
        "A comma-separated list. Empty disables the use of host credentials.",         \
        &chdb_host_credentials_roles,                                                  \
        "",                                                                            \
        PGC_SUSET,                                                                     \
        0,                                                                             \
        chdb_check_host_credentials_roles,                                             \
        NULL,                                                                          \
        NULL                                                                           \
    );                                                                                 \
    DefineCustomStringVariable(                                                        \
        ns ".clickhouse_path",                                                         \
        "Program to run as clickhouse local.",                                         \
        "Postgres searches its PATH for names without a slash.",                       \
        &chdb_clickhouse_path,                                                         \
        "clickhouse",                                                                  \
        PGC_SUSET,                                                                     \
        0,                                                                             \
        NULL,                                                                          \
        NULL,                                                                          \
        NULL                                                                           \
    );                                                                                 \
    MarkGUCPrefixReserved(ns);

#endif /* CHDB_GUCS_H */
