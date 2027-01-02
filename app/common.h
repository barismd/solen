// What the app (launcher.c) and its processes for pages (helper.m) both need.
#pragma once
#include <stddef.h>
#include <stdint.h>
typedef struct { uint32_t magic, cpu, sub, type, ncmds, size, flags, pad; } Header;
typedef void (*Heard)(void *, void *, void *, const void *, void *);
const Header *solen_engine(void);  // Where its code begins. Addresses in the log are relative to it.
void solen_log_exceptions(void);
void solen_log_traps(void);
void solen_hear(const char *constant, Heard heard);
void solen_follow_time_zone(void);
const char *solen_code_home(void);  // Where code is written before it runs.
