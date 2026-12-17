#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif
#ifdef PARABOLA_HAVE_LAYER_SHELL
#include <gtk-layer-shell.h>
#endif
#include <cstring>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  (void)self;
  const gchar* worker_env = g_getenv("PARABOLA_MEDIA_WORKER");
  const gchar* surface_env = g_getenv("PARABOLA_MEDIA_SURFACE");
  if (g_strcmp0(worker_env, "1") == 0 &&
      g_strcmp0(surface_env, "invisible") == 0) {
    return;
  }
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// ─── Desktop chart widget mode (--parabola-widget[=<id>]) ────────────────────
// A borderless, transparent window on the Wayland layer-shell BOTTOM layer
// when the compositor offers wlr-layer-shell; otherwise an undecorated,
// skip-taskbar, keep-below window. See docs/LIVE_CHART_WIDGET.md.

static GtkWindow* widget_window = nullptr;
static gboolean widget_on_layer = FALSE;
static FlMethodChannel* widget_channel = nullptr;

static gboolean is_widget_mode(char** args) {
  if (args == nullptr) return FALSE;
  for (int i = 0; args[i] != nullptr; i++) {
    if (g_strcmp0(args[i], "--parabola-widget") == 0 ||
        g_str_has_prefix(args[i], "--parabola-widget=")) {
      return TRUE;
    }
  }
  return FALSE;
}

static gboolean display_is_wayland(GdkDisplay* display) {
#ifdef GDK_WINDOWING_WAYLAND
  return display != nullptr && GDK_IS_WAYLAND_DISPLAY(display);
#else
  (void)display;
  return FALSE;
#endif
}

static void setup_widget_window(GtkWindow* window) {
  GdkScreen* screen = gtk_widget_get_screen(GTK_WIDGET(window));
  GdkVisual* visual =
      screen != nullptr ? gdk_screen_get_rgba_visual(screen) : nullptr;
  if (visual != nullptr) {
    gtk_widget_set_visual(GTK_WIDGET(window), visual);
    gtk_widget_set_app_paintable(GTK_WIDGET(window), TRUE);
  }
  gtk_window_set_decorated(window, FALSE);
  gtk_window_set_title(window, "PARABOLA chart widget");
  gtk_window_set_default_size(window, 360, 360);
#ifdef PARABOLA_HAVE_LAYER_SHELL
  if (display_is_wayland(gdk_display_get_default()) &&
      gtk_layer_is_supported()) {
    gtk_layer_init_for_window(window);
    gtk_layer_set_namespace(window, "parabola-chart-widget");
    gtk_layer_set_layer(window, GTK_LAYER_SHELL_LAYER_BOTTOM);
    gtk_layer_set_exclusive_zone(window, 0);
    gtk_layer_set_keyboard_mode(window,
                                GTK_LAYER_SHELL_KEYBOARD_MODE_ON_DEMAND);
    widget_on_layer = TRUE;
  }
#endif
  if (!widget_on_layer) {
    gtk_window_set_skip_taskbar_hint(window, TRUE);
    gtk_window_set_skip_pager_hint(window, TRUE);
    gtk_window_set_keep_below(window, TRUE);
    gtk_window_stick(window);
  }
  widget_window = window;
}

static int widget_arg_int(FlValue* args, const char* key, int fallback) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    return fallback;
  }
  FlValue* v = fl_value_lookup_string(args, key);
  return v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_INT
             ? static_cast<int>(fl_value_get_int(v))
             : fallback;
}

// Sizes and places the widget; answers how it was placed.
static const gchar* widget_configure(FlValue* args) {
  const int w = CLAMP(widget_arg_int(args, "width", 360), 64, 4096);
  const int h = CLAMP(widget_arg_int(args, "height", 360), 64, 4096);
  const int mx = widget_arg_int(args, "marginX", 48);
  const int my = widget_arg_int(args, "marginY", 48);
  const int monitor_idx = widget_arg_int(args, "monitor", -1);
  const gchar* anchor = "top_right";
  if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
    FlValue* a = fl_value_lookup_string(args, "anchor");
    if (a != nullptr && fl_value_get_type(a) == FL_VALUE_TYPE_STRING) {
      anchor = fl_value_get_string(a);
    }
  }
  const bool left = strstr(anchor, "left") != nullptr;
  const bool right = strstr(anchor, "right") != nullptr;
  const bool top = strstr(anchor, "top") != nullptr;
  const bool bottom = strstr(anchor, "bottom") != nullptr;

  gtk_window_resize(widget_window, w, h);
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(widget_window));
  GdkMonitor* mon = monitor_idx >= 0
                        ? gdk_display_get_monitor(display, monitor_idx)
                        : nullptr;
#ifdef PARABOLA_HAVE_LAYER_SHELL
  if (widget_on_layer) {
    gtk_layer_set_monitor(widget_window, mon);  // nullptr: compositor picks
    gtk_layer_set_anchor(widget_window, GTK_LAYER_SHELL_EDGE_LEFT, left);
    gtk_layer_set_anchor(widget_window, GTK_LAYER_SHELL_EDGE_RIGHT, right);
    gtk_layer_set_anchor(widget_window, GTK_LAYER_SHELL_EDGE_TOP, top);
    gtk_layer_set_anchor(widget_window, GTK_LAYER_SHELL_EDGE_BOTTOM, bottom);
    gtk_layer_set_margin(widget_window, GTK_LAYER_SHELL_EDGE_LEFT, mx);
    gtk_layer_set_margin(widget_window, GTK_LAYER_SHELL_EDGE_RIGHT, mx);
    gtk_layer_set_margin(widget_window, GTK_LAYER_SHELL_EDGE_TOP, my);
    gtk_layer_set_margin(widget_window, GTK_LAYER_SHELL_EDGE_BOTTOM, my);
    return "layer_shell";
  }
#endif
  if (mon == nullptr) mon = gdk_display_get_primary_monitor(display);
  if (mon == nullptr) mon = gdk_display_get_monitor(display, 0);
  if (mon != nullptr) {
    GdkRectangle wa;
    gdk_monitor_get_workarea(mon, &wa);
    const int x = left    ? wa.x + mx
                  : right ? wa.x + wa.width - w - mx
                          : wa.x + (wa.width - w) / 2;
    const int y = top      ? wa.y + my
                  : bottom ? wa.y + wa.height - h - my
                           : wa.y + (wa.height - h) / 2;
    gtk_window_move(widget_window, x, y);  // ignored by Wayland compositors
  }
  return display_is_wayland(display) ? "keep_below_unpositioned"
                                     : "keep_below";
}

static void widget_method_cb(FlMethodChannel* channel,
                             FlMethodCall* call,
                             gpointer user_data) {
  (void)channel;
  (void)user_data;
  const gchar* name = fl_method_call_get_name(call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (widget_window != nullptr && g_strcmp0(name, "configure") == 0) {
    g_autoptr(FlValue) mode =
        fl_value_new_string(widget_configure(fl_method_call_get_args(call)));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(mode));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  const gboolean widget_mode = is_widget_mode(self->dart_entrypoint_arguments);
  gboolean use_header_bar = !widget_mode;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  gchar* custom_title = nullptr;
  if (self->dart_entrypoint_arguments != nullptr) {
    for (int i = 0; self->dart_entrypoint_arguments[i] != nullptr; i++) {
      const gchar* arg = self->dart_entrypoint_arguments[i];
      if (g_str_has_prefix(arg, "--window-title=")) {
        const gchar* val = arg + 15;
        if (val[0] != '\0') {
          g_free(custom_title);
          custom_title = g_strdup_printf("PARABOLA — %s", val);
        }
      } else if (g_strcmp0(arg, "--window-title") == 0 &&
                 self->dart_entrypoint_arguments[i + 1] != nullptr) {
        const gchar* val = self->dart_entrypoint_arguments[i + 1];
        if (val[0] != '\0') {
          g_free(custom_title);
          custom_title = g_strdup_printf("PARABOLA — %s", val);
        }
        i++;
      }
    }
  }
  const gchar* resolved_title =
      custom_title != nullptr ? custom_title : "PARABOLA";

  if (widget_mode) {
    setup_widget_window(window);
  } else if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, resolved_title);
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, resolved_title);
  }
  g_free(custom_title);

  if (!widget_mode) gtk_window_set_default_size(window, 1280, 720);

  const bool is_media_worker =
      g_strcmp0(g_getenv("PARABOLA_MEDIA_WORKER"), "1") == 0;
  if (is_media_worker) {
    GdkScreen* rgba_screen = gtk_widget_get_screen(GTK_WIDGET(window));
    GdkVisual* rgba_visual =
        rgba_screen != nullptr ? gdk_screen_get_rgba_visual(rgba_screen)
                               : nullptr;
    if (rgba_visual != nullptr) {
      gtk_widget_set_visual(GTK_WIDGET(window), rgba_visual);
      gtk_widget_set_app_paintable(GTK_WIDGET(window), TRUE);
    }
    gtk_window_set_decorated(window, FALSE);
  }

  if (g_getenv("PARABOLA_VAULT_DIR") == nullptr &&
      !g_file_test("PARABOLA_VAULT", G_FILE_TEST_IS_DIR) &&
      !g_file_test("../PARABOLA_VAULT", G_FILE_TEST_IS_DIR)) {
    const gchar* data_dir = g_get_user_data_dir();
    if (data_dir != nullptr) {
      gchar* vault_dir = g_build_filename(data_dir, "PARABOLA_VAULT", nullptr);
      gchar* cases_dir = g_build_filename(vault_dir, "cases", nullptr);
      g_mkdir_with_parents(cases_dir, 0755);
      g_setenv("PARABOLA_VAULT_DIR", vault_dir, FALSE);
      g_free(cases_dir);
      g_free(vault_dir);
    }
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  // Impeller's GL backend (Flutter 3.50) overflows half floats on shapes wider than
  // 512 px: stroked circles get a grey blocky halo, wide cards a wedge. Skia is fine.
  fl_dart_project_set_enable_impeller(project, FALSE);
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, is_media_worker || widget_mode
                                        ? "#00000000"
                                        : "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders (or immediately if visible worker).
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));
  if (is_media_worker &&
      g_strcmp0(g_getenv("PARABOLA_MEDIA_SURFACE"), "visible") == 0) {
    gtk_widget_show(GTK_WIDGET(window));
  }

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  if (widget_mode) {
    g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
    widget_channel = fl_method_channel_new(
        fl_engine_get_binary_messenger(fl_view_get_engine(view)),
        "parabola/desktop_widget", FL_METHOD_CODEC(codec));
    fl_method_channel_set_method_call_handler(widget_channel, widget_method_cb,
                                              nullptr, nullptr);
  }

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
