// The four calls PARABOLA Sky needs from the Rust core (src/ffi.rs).
#pragma once
#include <stdbool.h>
#include <stdint.h>

bool init_astrology_engine(const char *data_dir);
char *dispatch_intent_json(const char *intent_json);
int32_t get_city_coordinates(const char *city_name, double *out_lat, double *out_lon);
void free_parabola_string(char *ptr);
