#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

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
  gboolean use_header_bar = TRUE;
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

  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, resolved_title);
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, resolved_title);
  }
  g_free(custom_title);

  gtk_window_set_default_size(window, 1280, 720);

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
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, is_media_worker ? "#00000000" : "#000000");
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
