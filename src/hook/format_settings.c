/*
 * PostgreSQL option names for ClickHouse format settings.
 */

#include "postgres.h"

#include "format_settings.h"

typedef struct settingMapping {
    const char* option;
    const char* setting;
} settingMapping;

/* User-facing option mappings to ClickHouse format settings. */
static const settingMapping setting_mappings[] = {
    { "delimiter", "format_csv_delimiter" },
};

const char*
chdb_format_setting_name(const char* option) {
    for (size_t i = 0; i < lengthof(setting_mappings); i++) {
        if (strcmp(option, setting_mappings[i].option) == 0) {
            return setting_mappings[i].setting;
        }
    }

    return NULL;
}

/*
 * Validate mapped PostgreSQL option values before passing them to chDB.
 * Validation is option-specific; currently only delimiter is supported.
 * Extend this function when additional mappings need local validation.
 */
void
chdb_validate_format_setting_value(const char* option, const char* value) {
    if (strcmp(option, "delimiter") != 0) {
        return;
    }

    if (strlen(value) != 1) {
        ereport(
            ERROR,
            errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
            errmsg("COPY delimiter must be a single one-byte character")
        );
    }

    if (value[0] == '\r' || value[0] == '\n') {
        ereport(
            ERROR,
            errcode(ERRCODE_INVALID_PARAMETER_VALUE),
            errmsg("COPY delimiter cannot be newline or carriage return")
        );
    }

    if (value[0] == '"') {
        ereport(
            ERROR,
            errcode(ERRCODE_INVALID_PARAMETER_VALUE),
            errmsg("COPY delimiter and quote must be different")
        );
    }
}
