// One lock for the whole program. Dart has none that several isolates share.
#include <pthread.h>

#define EXPORT __attribute__((visibility("default")))

static pthread_mutex_t turn = PTHREAD_MUTEX_INITIALIZER;

EXPORT void pdf_text_take_turn(void) { pthread_mutex_lock(&turn); }

EXPORT void pdf_text_end_turn(void) { pthread_mutex_unlock(&turn); }
