// Signed code for the processes of pages. They have no certificate and never see it: the app signs for them. See processes.h.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
// How a helper gets code that iOS runs: the app signs it and the helper writes it into a file of its own. (From a file of the app iOS
// runs nothing in a helper, also if the app opened the folder for it.) Another way would be another number before SIGN_WAYS.
enum { SIGN_NOT, SIGN_OWN, SIGN_WAYS, SIGN_DIRECT };
typedef struct { uint8_t *file; size_t size; } Signed;  // The signed library, from malloc.
typedef bool (*AskApp)(const void *code, size_t size, bool again, int way, Signed *answer);
// In the helper.
void solen_ask_app(AskApp ask, int way, void (*stopped)(void));
// In the app.
void solen_sign_as(const char *name);  // "": as the app itself.
bool solen_sign_for_helper(const void *code, size_t size, bool again, int way, Signed *answer);
void solen_signing_stopped(void);
// In both.
bool solen_entitled(const char *);
void solen_try_code(void) __attribute__((noreturn));
bool solen_run_directly(void);
bool solen_signing_works(void);
bool solen_sign_code(void *const *places, const void *data, size_t page_size, size_t count);
void solen_forget_code(void);
const char *solen_app_name(void);
const char *solen_team(void);
