#ifndef SNIFLEAF_CORE_H
#define SNIFLEAF_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SnifLeafEngineHandle SnifLeafEngineHandle;
typedef struct SnifLeafStoreHandle SnifLeafStoreHandle;

/* Version and memory management */
char *snifleaf_core_version(void);
void snifleaf_string_free(char *ptr);

/* Category and secret engine */
SnifLeafEngineHandle *snifleaf_engine_new(
    const char *category_rules_json,
    const char *secret_rules_json,
    size_t max_body_scan_bytes
);
void snifleaf_engine_free(SnifLeafEngineHandle *handle);

char *snifleaf_engine_categorize_json(
    const SnifLeafEngineHandle *handle,
    const char *entry_json
);
char *snifleaf_engine_scan_text_json(
    const SnifLeafEngineHandle *handle,
    const char *request_json
);
char *snifleaf_engine_redact_log_json(
    const SnifLeafEngineHandle *handle,
    const char *entry_json,
    bool redact_secrets,
    bool redact_headers
);
char *snifleaf_engine_prepare_log_json(
    const SnifLeafEngineHandle *handle,
    const char *entry_json,
    bool redact_secrets,
    bool redact_headers
);

/* SQLite log store */
SnifLeafStoreHandle *snifleaf_store_open(
    const char *db_path,
    char **out_error
);
void snifleaf_store_free(SnifLeafStoreHandle *handle);

char *snifleaf_store_insert_json(
    const SnifLeafStoreHandle *handle,
    const char *entry_json
);
char *snifleaf_store_insert_batch_json(
    const SnifLeafStoreHandle *handle,
    const char *entries_json
);
char *snifleaf_store_fetch_logs_json(
    const SnifLeafStoreHandle *handle,
    const char *query_json
);
char *snifleaf_store_fetch_log_by_id_json(
    const SnifLeafStoreHandle *handle,
    int64_t id
);
char *snifleaf_store_fetch_logs_by_ids_json(
    const SnifLeafStoreHandle *handle,
    const char *ids_json
);
char *snifleaf_store_count_json(
    const SnifLeafStoreHandle *handle,
    const char *query_json
);
char *snifleaf_store_summary_json(
    const SnifLeafStoreHandle *handle
);
char *snifleaf_store_top_hosts_json(
    const SnifLeafStoreHandle *handle,
    int64_t limit
);
char *snifleaf_store_top_processes_json(
    const SnifLeafStoreHandle *handle,
    int64_t limit
);
char *snifleaf_store_delete_logs_json(
    const SnifLeafStoreHandle *handle,
    const char *ids_json
);
char *snifleaf_store_restore_logs_json(
    const SnifLeafStoreHandle *handle,
    const char *entries_json
);
char *snifleaf_store_delete_all_json(
    const SnifLeafStoreHandle *handle
);
char *snifleaf_store_apply_retention_json(
    const SnifLeafStoreHandle *handle,
    const char *policy_json
);
char *snifleaf_store_stats_json(
    const SnifLeafStoreHandle *handle
);
char *snifleaf_store_save_original_json(
    const SnifLeafStoreHandle *handle,
    const char *original_json
);
char *snifleaf_store_fetch_original_json(
    const SnifLeafStoreHandle *handle,
    int64_t log_entry_id
);
char *snifleaf_store_delete_all_originals_json(
    const SnifLeafStoreHandle *handle
);

#ifdef __cplusplus
}
#endif

#endif /* SNIFLEAF_CORE_H */
