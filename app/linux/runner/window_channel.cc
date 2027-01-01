#include "window_channel.h"

#include <glib/gstdio.h>

#include <cerrno>
#include <cstring>

#include "kept_window.h"

static FlMethodResponse* success(FlValue* value) {
  return FL_METHOD_RESPONSE(fl_method_success_response_new(value));
}

static FlMethodResponse* failure(const gchar* message) {
  return FL_METHOD_RESPONSE(
      fl_method_error_response_new("failed", message, nullptr));
}

// The app's own folder, which nobody else can look into.
static FlMethodResponse* support_folder() {
  g_autofree gchar* folder =
      g_build_filename(g_get_user_data_dir(), APPLICATION_ID, nullptr);
  // It can be there already, with other rights.
  if (g_mkdir_with_parents(folder, 0700) != 0 || g_chmod(folder, 0700) != 0) {
    return failure(g_strerror(errno));
  }
  g_autoptr(FlValue) path = fl_value_new_string(folder);
  return success(path);
}

// Makes the folder at [path], and asks backups to leave it out. Linux has no
// such mark for all of them, but Déjà Dup, Borg, restic and tar know this file,
// some only if they are told to. See https://bford.info/cachedir/.
static FlMethodResponse* leave_out_of_backups(const gchar* path) {
  if (g_mkdir_with_parents(path, 0700) != 0) return failure(g_strerror(errno));
  g_autofree gchar* tag = g_build_filename(path, "CACHEDIR.TAG", nullptr);
  if (g_file_test(tag, G_FILE_TEST_EXISTS)) return success(nullptr);
  g_autoptr(GError) error = nullptr;
  if (!g_file_set_contents(
          tag,
          "Signature: 8a477f597d28d172789f06886806bc55\n"
          "# What Pursefolk keeps here belongs to this computer alone.\n"
          "# With a copy of it, another one couldn't sync.\n",
          -1, &error)) {
    return failure(error->message);
  }
  return success(nullptr);
}

static void on_computer_name(GObject* bus, GAsyncResult* result,
                             gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(GVariant) answer = g_dbus_connection_call_finish(
      G_DBUS_CONNECTION(bus), result, nullptr);
  g_autoptr(GVariant) name = nullptr;
  if (answer != nullptr) g_variant_get(answer, "(v)", &name);
  const gchar* pretty =
      name != nullptr && g_variant_is_of_type(name, G_VARIANT_TYPE_STRING)
          ? g_variant_get_string(name, nullptr)
          : "";
  g_autoptr(FlValue) found =
      fl_value_new_string(*pretty != '\0' ? pretty : g_get_host_name());
  g_autoptr(FlMethodResponse) response = success(found);
  fl_method_call_respond(call, response, nullptr);
}

// What the person called this computer in the system's settings, or else its
// name on the network.
static void computer_name(FlMethodCall* call) {
  g_autoptr(GDBusConnection) bus =
      g_bus_get_sync(G_BUS_TYPE_SYSTEM, nullptr, nullptr);
  if (bus == nullptr) {
    g_autoptr(FlValue) name = fl_value_new_string(g_get_host_name());
    g_autoptr(FlMethodResponse) response = success(name);
    fl_method_call_respond(call, response, nullptr);
    return;
  }
  // Otherwise the app would end together with the bus.
  g_dbus_connection_set_exit_on_close(bus, FALSE);
  g_dbus_connection_call(
      bus, "org.freedesktop.hostname1", "/org/freedesktop/hostname1",
      "org.freedesktop.DBus.Properties", "Get",
      g_variant_new("(ss)", "org.freedesktop.hostname1", "PrettyHostname"),
      G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 2000, nullptr,
      on_computer_name, g_object_ref(call));
}

static void on_chosen(GtkNativeDialog* dialog, gint answer, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(FlValue) paths = fl_value_new_list();
  if (answer == GTK_RESPONSE_ACCEPT) {
    GSList* files = gtk_file_chooser_get_filenames(GTK_FILE_CHOOSER(dialog));
    for (GSList* file = files; file != nullptr; file = file->next) {
      const gchar* path = static_cast<const gchar*>(file->data);
      // Dart can't say a name that isn't UTF-8.
      if (g_utf8_validate(path, -1, nullptr)) {
        fl_value_append_take(paths, fl_value_new_string(path));
      }
    }
    g_slist_free_full(files, g_free);
  }
  g_autoptr(FlMethodResponse) response = success(paths);
  fl_method_call_respond(call, response, nullptr);
  g_object_unref(dialog);
}

// Asks for files or for folders to import, because GTK can't take both at once.
// The answer comes when the person has chosen.
static void choose(GtkWindow* window, gboolean folders, FlMethodCall* call) {
  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      folders ? "Choose folders" : "Choose files", window,
      folders ? GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER
              : GTK_FILE_CHOOSER_ACTION_OPEN,
      "_Import", "_Cancel");
  gtk_native_dialog_set_modal(GTK_NATIVE_DIALOG(dialog), TRUE);
  gtk_file_chooser_set_select_multiple(GTK_FILE_CHOOSER(dialog), TRUE);
  // Where files from a bank usually are. GTK would begin with the recent ones,
  // and there a folder can't be chosen by typing where it is.
  const gchar* start = g_get_user_special_dir(G_USER_DIRECTORY_DOWNLOAD);
  if (start == nullptr) start = g_get_home_dir();
  gtk_file_chooser_set_current_folder(GTK_FILE_CHOOSER(dialog), start);
  g_signal_connect(dialog, "response", G_CALLBACK(on_chosen),
                   g_object_ref(call));
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

static void on_call(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  GtkWindow* window = GTK_WINDOW(data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* arguments = fl_method_call_get_args(call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(method, "chooseFiles") == 0) {
    return choose(window, FALSE, call);
  } else if (strcmp(method, "chooseFolders") == 0) {
    return choose(window, TRUE, call);
  } else if (strcmp(method, "computerName") == 0) {
    return computer_name(call);
  } else if (strcmp(method, "stayResponsive") == 0) {
    // Linux doesn't slow down an app whose window is hidden.
    response = success(nullptr);
  } else if (strcmp(method, "leaveOutOfBackups") == 0) {
    response = fl_value_get_type(arguments) == FL_VALUE_TYPE_STRING
                   ? leave_out_of_backups(fl_value_get_string(arguments))
                   : failure("This isn't a path.");
  } else if (strcmp(method, "close") == 0) {
    gtk_window_close(window);
    response = success(nullptr);
  } else if (strcmp(method, "supportFolder") == 0) {
    response = support_folder();
  } else if (strcmp(method, "layout") == 0) {
    g_autoptr(FlValue) layout = read_layout();
    response = success(layout);
  } else if (strcmp(method, "keepLayout") == 0) {
    g_autoptr(GError) error = nullptr;
    if (fl_value_get_type(arguments) != FL_VALUE_TYPE_MAP) {
      response = failure("This isn't a layout.");
    } else if (write_layout(arguments, &error)) {
      response = success(nullptr);
    } else {
      response = failure(error->message);
    }
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

void answer_window_channel(FlView* view, GtkWindow* window) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "pursefolk/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, on_call, window, nullptr);
  // It is there for as long as the window.
  g_object_set_data_full(G_OBJECT(window), "channel", channel, g_object_unref);
}
