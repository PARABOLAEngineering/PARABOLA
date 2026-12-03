//! Plain chart data shared by every astrology module: point IDs, chart
//! types and small pure helpers. Sits at the bottom of the `astro` layer so
//! the modules above can share it without depending on each other.

/// Synthetic body ID representing the opposite Lunar Node (`North Node + 180°`).
pub const SOUTH_NODE_ID: i32 = -101;

pub const ASC_ID: i32 = -201;
pub const MC_ID: i32 = -202;
pub const DSC_ID: i32 = -203;
pub const IC_ID: i32 = -204;
pub const VERTEX_ID: i32 = -205;
pub const ANTI_VERTEX_ID: i32 = -206;
pub const EAST_POINT_ID: i32 = -207;
pub const FORTUNE_ID: i32 = -301;
pub const SPIRIT_ID: i32 = -302;
