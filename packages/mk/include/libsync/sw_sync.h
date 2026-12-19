#pragma once
#ifdef __cplusplus
extern "C" {
#endif
int sw_sync_timeline_create(void);
int sw_sync_timeline_inc(int fd, unsigned count);
int sw_sync_fence_create(int fd, const char *name, unsigned value);
#ifdef __cplusplus
}
#endif
