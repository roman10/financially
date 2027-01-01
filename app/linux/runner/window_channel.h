#ifndef RUNNER_WINDOW_CHANNEL_H_
#define RUNNER_WINDOW_CHANNEL_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// Answers what `DesktopWindow` in the app asks, as `MainFlutterWindow.swift`
// does on the Mac.
void answer_window_channel(FlView* view, GtkWindow* window);

#endif  // RUNNER_WINDOW_CHANNEL_H_
