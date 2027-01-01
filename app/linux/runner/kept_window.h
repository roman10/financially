#ifndef RUNNER_KEPT_WINDOW_H_
#define RUNNER_KEPT_WINDOW_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// What is in the window when it opens for the first time, and the least that
// can be. `Sizes` in the app has these too.
constexpr int kFirstWidth = 1336, kFirstHeight = 846;
constexpr int kLeastWidth = 1000, kLeastHeight = 680;

// Opens [window] as large as the person left it, and remembers that. Where it
// is on the screen is up to the desktop.
void keep_window(GtkWindow* window);

// How the person arranged what is in the window, as `WindowLayout` gave it.
// Null if there is nothing yet.
FlValue* read_layout();
gboolean write_layout(FlValue* layout, GError** error);

#endif  // RUNNER_KEPT_WINDOW_H_
