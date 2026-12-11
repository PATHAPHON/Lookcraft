#ifndef LOOKCRAFT_CORE_H
#define LOOKCRAFT_CORE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct CoreHandle CoreHandle;

CoreHandle *lookcraft_core_new(void);
void lookcraft_core_free(CoreHandle *handle);
void lookcraft_free_string(char *ptr);

char *lookcraft_core_tick(CoreHandle *handle, uint64_t idle_secs, const char *active_meeting);
char *lookcraft_core_get_state_json(CoreHandle *handle);
char *lookcraft_core_get_config_json(CoreHandle *handle);
bool lookcraft_core_update_config_json(CoreHandle *handle, const char *json_ptr);

char *lookcraft_core_start_break(CoreHandle *handle, bool is_long);
char *lookcraft_core_skip_break(CoreHandle *handle);
char *lookcraft_core_end_break_early(CoreHandle *handle);
char *lookcraft_core_snooze_break(CoreHandle *handle, uint64_t mins);
char *lookcraft_core_register_escape(CoreHandle *handle);

void lookcraft_core_postpone_work(CoreHandle *handle, uint64_t secs);
void lookcraft_core_toggle_pause(CoreHandle *handle);
void lookcraft_core_pause_for_minutes(CoreHandle *handle, uint64_t mins);
void lookcraft_core_reset_timer(CoreHandle *handle);
void lookcraft_core_stop(CoreHandle *handle);
void lookcraft_core_start(CoreHandle *handle);
char *lookcraft_core_get_stats_json(CoreHandle *handle, const char *date_ptr);

#ifdef __cplusplus
}
#endif

#endif /* LOOKCRAFT_CORE_H */
