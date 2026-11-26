//! Shared `#[serde(default = "...")]` helpers so domain modules avoid
//! repeating dozens of identical trivial functions.

#[inline]
pub fn default_true() -> bool {
    true
}

#[inline]
pub fn default_false() -> bool {
    false
}

#[inline]
pub fn default_hsys() -> String {
    "W".to_string()
}

#[inline]
pub fn default_one_u16() -> u16 {
    1
}

#[inline]
pub fn default_one_f64() -> f64 {
    1.0
}

#[inline]
pub fn default_zero_f64() -> f64 {
    0.0
}

#[macro_export]
macro_rules! define_serde_defaults {
    ($( $vis:vis $name:ident : $ty:ty = $expr:expr ; )*) => {
        $(
            $vis fn $name() -> $ty {
                $expr
            }
        )*
    };
}
