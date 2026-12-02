#ifndef CHDB_HOOK_FORMAT_SETTINGS_H
#define CHDB_HOOK_FORMAT_SETTINGS_H

#include "postgres.h"

/* Return the canonical ClickHouse format setting name, or NULL if unsupported. */
extern const char*
chdb_format_setting_name(const char* option);

/* Validate a supported PostgreSQL option value. */
extern void
chdb_validate_format_setting_value(const char* option, const char* value);

#endif /* CHDB_HOOK_FORMAT_SETTINGS_H */
