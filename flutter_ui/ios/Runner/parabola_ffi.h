#ifndef PARABOLA_FFI_H
#define PARABOLA_FFI_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

void free_parabola_string(char *ptr);
char *get_body_name(int32_t body_id);
size_t get_default_body_ids(int32_t *out_ids, size_t max_len);
char *resolve_local_datetime_json(
    int32_t year,
    uint32_t month,
    uint32_t day,
    uint32_t hour,
    uint32_t minute,
    uint32_t second,
    const char *location_name);
bool init_astrology_engine(const char *data_dir);
size_t get_chart_planets_batch(
    const double *jd_uts,
    size_t n_jds,
    double *out_lons,
    double *out_lats,
    double *out_dists,
    const int32_t *body_ids,
    size_t n_bodies);
size_t get_chart_houses_batch(
    const double *jd_uts,
    const double *geolats,
    const double *geolons,
    int32_t hsys,
    size_t n_jds,
    double *out_cusps,
    double *out_ascmc);
int32_t get_city_coordinates(
    const char *city_name,
    double *out_lat,
    double *out_lon);
bool find_planet_ingress(
    double jd_start,
    double jd_end,
    int32_t planet_id,
    double target_lon,
    int32_t forward,
    double *out_jd);
char *get_zr_periods_json(
    double jd_ut,
    double geolat,
    double geolon,
    int32_t hsys,
    double span_years,
    int32_t use_spirit,
    const int32_t *body_ids,
    size_t n_bodies);
char *get_zr_subperiods_json(
    double parent_start_jd,
    double parent_end_jd,
    const char *parent_sign,
    int32_t level);
char *get_acg_lines_json(
    double jd_ut,
    double max_orb_deg,
    const int32_t *body_ids,
    size_t n_bodies);
char *get_lunations_json(
    double jd_center,
    double days_before,
    double days_after);
char *dispatch_intent_json(const char *intent_json);

/// References all 14 exported Rust FFI symbols so Apple's linker keeps them
/// visible in the main executable for Dart `DynamicLibrary.process()`.
static inline uintptr_t parabola_retain_ffi_symbols(void) {
    const void *const symbols[] = {
        (const void *)&free_parabola_string,
        (const void *)&get_body_name,
        (const void *)&get_default_body_ids,
        (const void *)&resolve_local_datetime_json,
        (const void *)&init_astrology_engine,
        (const void *)&get_chart_planets_batch,
        (const void *)&get_chart_houses_batch,
        (const void *)&get_city_coordinates,
        (const void *)&find_planet_ingress,
        (const void *)&get_zr_periods_json,
        (const void *)&get_zr_subperiods_json,
        (const void *)&get_acg_lines_json,
        (const void *)&get_lunations_json,
        (const void *)&dispatch_intent_json,
    };
    uintptr_t acc = 0;
    for (size_t i = 0; i < sizeof(symbols) / sizeof(symbols[0]); ++i) {
        acc ^= (uintptr_t)symbols[i];
    }
    return acc;
}

#ifdef __cplusplus
}
#endif

#endif /* PARABOLA_FFI_H */
