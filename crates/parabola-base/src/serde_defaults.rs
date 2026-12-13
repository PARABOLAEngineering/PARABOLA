//! Shared `#[serde(default = "...")]` helpers so domain modules avoid
//! repeating dozens of identical trivial functions.

#[inline]
pub fn default_true() -> bool {
    true
}

#[inline]
pub fn default_hsys() -> String {
    "W".to_string()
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
