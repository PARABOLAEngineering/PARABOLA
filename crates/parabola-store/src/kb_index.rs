//! The knowledge base as a topic matrix, and the small on-device recommender
//! behind the suggestion spot (docs/PRIMAL_COMPUTING.md, "Information flows to
//! you", F9).
//!
//! Nodes are strings: `body:venus`, `house:7`, `sign:libra`, `lot:eros_hermetic`,
//! `aspect:trine`, a knowledge slug (`kb://traditions/zodiacal-releasing`), or a
//! topic hub (`kb://topics/love`). `assets/knowledge/kb_matrix.json` holds 15
//! weighted topics and weighted edges between nodes (drafted by DeepSeek, then
//! checked and given canonical joys, rulerships and lot planets by hand).
//!
//! Ranking follows Gemini's study of open-source feeds, scaled down:
//! candidates come from direct edges and shared topics (X's candidate
//! sourcing), interest decays with a 4-hour half-life (Hacker News gravity),
//! feedback applies at once (Monolith), and exploration is epsilon-greedy
//! (bandits): the more often one node is examined, the likelier a "wildcard"
//! to a related topic instead of a direct neighbour. Nothing leaves the device.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

use serde::{Deserialize, Serialize};

use crate::knowledge_model::KnowledgeArticle;

const HALF_LIFE_SECS: f64 = 4.0 * 3600.0;
const EPS_BASE: f64 = 0.1;
const EPS_STEP: f64 = 0.1;
const EPS_MAX: f64 = 0.6;
const IGNORE_MEMORY: usize = 10;
const FOLLOW_BOOST: f64 = 1.5;
const TOPIC_SHARE: f64 = 0.3;
const HUB_SHARE: f64 = 0.7;
const MAX_EVENTS: usize = 300;

#[derive(Deserialize)]
struct RawMatrix {
    topics: Vec<RawTopic>,
    edges: Vec<(String, String, f64)>,
}

#[derive(Deserialize)]
struct RawTopic {
    id: String,
    title: String,
    members: Vec<(String, f64)>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Topic {
    pub id: String,
    pub title: String,
    /// `kb://topics/<id>`: the hub article for this topic.
    pub hub: String,
    pub members: Vec<(String, f64)>,
}

struct Matrix {
    topics: Vec<Topic>,
    neighbors: HashMap<String, Vec<(String, f64)>>,
    topics_of: HashMap<String, Vec<(usize, f64)>>,
}

fn matrix() -> &'static Matrix {
    static M: OnceLock<Matrix> = OnceLock::new();
    M.get_or_init(|| {
        let raw: RawMatrix =
            serde_json::from_str(include_str!("../../../assets/knowledge/kb_matrix.json"))
                .expect("assets/knowledge/kb_matrix.json is valid");
        let mut neighbors: HashMap<String, Vec<(String, f64)>> = HashMap::new();
        for (a, b, w) in raw.edges {
            let (a, b) = (canonical_node(&a), canonical_node(&b));
            neighbors.entry(a.clone()).or_default().push((b.clone(), w));
            neighbors.entry(b).or_default().push((a, w));
        }
        let mut topics_of: HashMap<String, Vec<(usize, f64)>> = HashMap::new();
        let topics: Vec<Topic> = raw
            .topics
            .into_iter()
            .enumerate()
            .map(|(i, mut t)| {
                for m in &mut t.members {
                    m.0 = canonical_node(&m.0);
                }
                for (n, w) in &t.members {
                    topics_of.entry(n.clone()).or_default().push((i, *w));
                }
                let hub = format!("kb://topics/{}", t.id);
                // The hub belongs to its own topic, so a hub in view leads on.
                topics_of.entry(hub.clone()).or_default().push((i, 1.0));
                Topic { hub, id: t.id, title: t.title, members: t.members }
            })
            .collect();
        Matrix { topics, neighbors, topics_of }
    })
}

pub fn topics() -> &'static [Topic] {
    &matrix().topics
}

// ── Lots ────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct LotInfo {
    pub id: String,
    pub name: String,
    pub category: String,
    pub meaning: String,
    pub topics: Vec<String>,
    pub formula_day: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub formula_night: Option<String>,
    /// Its own article, for the seven Hermetic lots.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub kb_slug: Option<String>,
    /// Zodiacal Releasing can start from this lot (0 = Fortune … 6 = Nemesis).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub zr_lot_index: Option<u8>,
}

#[derive(Deserialize)]
struct RawLot {
    meaning: String,
    topics: Vec<String>,
}

fn lot_meanings() -> &'static HashMap<String, RawLot> {
    static M: OnceLock<HashMap<String, RawLot>> = OnceLock::new();
    M.get_or_init(|| {
        serde_json::from_str(include_str!("../../../assets/knowledge/kb_lots.json"))
            .expect("assets/knowledge/kb_lots.json is valid")
    })
}

const HERMETIC: [(&str, &str, u8); 7] = [
    ("fortune", "fortune", 0),
    ("spirit", "spirit", 1),
    ("eros_hermetic", "eros", 2),
    ("victory_hermetic", "victory", 3),
    ("necessity_hermetic", "necessity", 4),
    ("courage_hermetic", "courage", 5),
    ("nemesis_hermetic", "nemesis", 6),
];

fn simple_name(s: &str) -> String {
    let s = s.trim().to_ascii_lowercase();
    let s = s.strip_prefix("lot of ").or_else(|| s.strip_prefix("part of ")).unwrap_or(&s);
    s.replace(" (hermetic)", "").trim().to_string()
}

/// A lot by catalogue id ("eros_hermetic") or by the name a chart shows
/// ("Eros", "Lot of Eros"). Bare Hermetic names resolve to the Hermetic lot.
pub fn lot_info(id_or_name: &str) -> Option<LotInfo> {
    use parabola_astro::arabic_parts::ARABIC_PARTS;
    let key = id_or_name.trim();
    let wanted = simple_name(key);
    let def = ARABIC_PARTS
        .iter()
        .find(|d| d.id.eq_ignore_ascii_case(key))
        .or_else(|| {
            let herm = HERMETIC.iter().find(|h| h.1 == wanted).map(|h| h.0);
            herm.and_then(|id| ARABIC_PARTS.iter().find(|d| d.id == id))
        })
        .or_else(|| ARABIC_PARTS.iter().find(|d| simple_name(d.name) == wanted))?;
    let raw = lot_meanings().get(def.id)?;
    let herm = HERMETIC.iter().find(|h| h.0 == def.id);
    Some(LotInfo {
        id: def.id.to_string(),
        name: def.name.replace(" (Hermetic)", ""),
        category: def.category.to_string(),
        meaning: raw.meaning.clone(),
        topics: raw.topics.clone(),
        formula_day: def.formula_day_text.to_string(),
        formula_night: def.formula_night_text.map(str::to_string),
        kb_slug: herm.map(|h| format!("kb://lots/{}", h.1)),
        zr_lot_index: herm.map(|h| h.2),
    })
}

// ── Extra articles: lots, topic hubs, guides ────────────────────────────────

#[derive(Deserialize)]
struct RawArticle {
    slug: String,
    category: String,
    title: String,
    subtitle: String,
    symbol: String,
    astronomy: String,
    astrology: String,
    preparation_notes: String,
    keywords: Vec<String>,
    related_slugs: Vec<String>,
    sources: Vec<String>,
}

/// The lot, topic-hub and guide articles (`kb://lots/…`, `kb://topics/…`,
/// `kb://guides/…`).
pub fn guide_articles() -> &'static [KnowledgeArticle] {
    static A: OnceLock<Vec<KnowledgeArticle>> = OnceLock::new();
    A.get_or_init(|| {
        let raw: Vec<RawArticle> =
            serde_json::from_str(include_str!("../../../assets/knowledge/kb_guides.json"))
                .expect("assets/knowledge/kb_guides.json is valid");
        raw.into_iter()
            .map(|r| KnowledgeArticle {
                expansion: crate::knowledge::kb_expansions().get(&r.slug).cloned(),
                deep_link_uri: crate::knowledge::make_knowledge_deep_link(&r.slug),
                slug: r.slug,
                category: r.category,
                title: r.title,
                subtitle: r.subtitle,
                symbol: r.symbol,
                astronomy: r.astronomy,
                astrology: r.astrology,
                preparation_notes: r.preparation_notes,
                keywords: r.keywords,
                related_slugs: r.related_slugs,
                preset_query_key: None,
                image_asset: None,
                nasa_id: None,
                nasa_credit: None,
                nasa_url: None,
                science_facts: Vec::new(),
                sources: r.sources,
                traditions: Vec::new(),
                user_tags: Vec::new(),
                factoids: Vec::new(),
                is_user_contributed: false,
                created_utc: None,
                updated_utc: None,
            })
            .collect()
    })
}

pub fn guide_article(slug: &str) -> Option<KnowledgeArticle> {
    guide_articles().iter().find(|a| a.slug.eq_ignore_ascii_case(slug)).cloned()
}

// ── Interest history ────────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum InterestKind {
    /// The person looked at this node (opened its tooltip, article, row…).
    Focus,
    /// They followed a suggestion to this node.
    Follow,
    /// A suggestion for this node was shown and passed over.
    Ignore,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct InterestEvent {
    pub node: String,
    pub kind: InterestKind,
    pub at_unix: i64,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct InterestHistory {
    #[serde(default)]
    pub events: Vec<InterestEvent>,
}

fn history_path(root: &Path) -> PathBuf {
    root.join("prefs").join("suggestion_interest.json")
}

pub fn load_history_in_root(root: &Path) -> InterestHistory {
    std::fs::read(history_path(root))
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

/// Records one event; the history keeps the latest few hundred.
pub fn record_in_root(root: &Path, node: &str, kind: InterestKind, at_unix: i64) -> Result<(), String> {
    let node = canonical_node(node);
    let node = node.as_str();
    if node.is_empty() || node.len() > 160 {
        return Err("A node is 1-160 characters".into());
    }
    let mut h = load_history_in_root(root);
    h.events.push(InterestEvent { node: node.to_string(), kind, at_unix });
    let excess = h.events.len().saturating_sub(MAX_EVENTS);
    h.events.drain(..excess);
    let path = history_path(root);
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    let bytes = serde_json::to_vec(&h).map_err(|e| e.to_string())?;
    crate::fsutil::write_atomic(&path, &bytes)
}

// ── Recommender ─────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Suggestion {
    pub node: String,
    /// What it is called, for display (`Lot of Eros`, `7th house`, an article title).
    pub title: String,
    /// The article that opens when it is followed, if any.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub kb_slug: Option<String>,
    /// True when it reaches into a related topic rather than a direct neighbour.
    pub wildcard: bool,
    /// The shared topic's title (`Love & relationships`), when there is one.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub topic: Option<String>,
    pub score: f64,
}

type Pick<'a> = Option<(&'a str, f64, bool, Option<usize>)>;

/// Keeps the higher score; ties break on the node name so results never
/// depend on hash order.
fn consider<'a>(slot: &mut Pick<'a>, c: &'a str, s: f64, wild: bool, t: Option<usize>) {
    let better = match slot {
        None => true,
        Some((n, bs, ..)) => s > *bs + 1e-12 || ((s - *bs).abs() <= 1e-12 && c < *n),
    };
    if better {
        *slot = Some((c, s, wild, t));
    }
}

fn decay(now: i64, at: i64) -> f64 {
    0.5_f64.powf(((now - at).max(0)) as f64 / HALF_LIFE_SECS)
}

fn splitmix(mut x: u64) -> u64 {
    x = x.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = x;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

fn unit(seed: u64) -> f64 {
    (splitmix(seed) >> 11) as f64 / (1u64 << 53) as f64
}

fn ordinal(n: u32) -> String {
    let suf = match (n % 10, n % 100) {
        (_, 11..=13) => "th",
        (1, _) => "st",
        (2, _) => "nd",
        (3, _) => "rd",
        _ => "th",
    };
    format!("{n}{suf}")
}

fn titled(s: &str) -> String {
    let mut c = s.chars();
    c.next().map(|f| f.to_uppercase().chain(c).collect()).unwrap_or_default()
}

/// The matrix node for what is in view: article addresses of bodies, houses,
/// signs, aspects and lots become their nodes (`kb://signs/taurus` →
/// `sign:taurus`, `kb://lots/eros` → `lot:eros_hermetic`); anything else is
/// kept as it is.
pub fn canonical_node(focus: &str) -> String {
    let f = focus.trim();
    let Some(rest) = f.strip_prefix("kb://") else { return f.to_string() };
    let (kind, name) = rest.split_once('/').unwrap_or((rest, ""));
    match kind {
        "bodies" if name == "lunar-nodes" => "body:nodes".into(),
        "bodies" => format!("body:{name}"),
        "houses" => format!("house:{name}"),
        "signs" => format!("sign:{name}"),
        "aspects" => format!("aspect:{name}"),
        "lots" => lot_info(name).map(|l| format!("lot:{}", l.id)).unwrap_or_else(|| f.to_string()),
        _ => f.to_string(),
    }
}

/// The article a node opens, and its display title.
pub fn node_target(node: &str) -> (String, Option<String>) {
    let (kind, rest) = node.split_once(':').unwrap_or(("", node));
    match kind {
        "body" if rest == "nodes" => ("Lunar nodes".into(), Some("kb://bodies/lunar-nodes".into())),
        "body" => (titled(rest), Some(format!("kb://bodies/{rest}"))),
        "house" => {
            let n: u32 = rest.parse().unwrap_or(1);
            (format!("{} house", ordinal(n)), Some(format!("kb://houses/{n}")))
        }
        "sign" => (titled(rest), Some(format!("kb://signs/{rest}"))),
        "aspect" => (titled(rest), Some(format!("kb://aspects/{rest}"))),
        "lot" => match lot_info(rest) {
            Some(l) => (format!("Lot of {}", l.name), l.kb_slug),
            None => (titled(rest), None),
        },
        _ if node.starts_with("kb://") => {
            let title = guide_article(node)
                .map(|a| a.title)
                .or_else(|| crate::knowledge::get_knowledge_article(node).map(|a| a.title))
                .unwrap_or_else(|| node.rsplit('/').next().unwrap_or(node).replace('-', " "));
            (title, Some(node.to_string()))
        }
        _ => (node.to_string(), None),
    }
}

/// The single best next step from `focus`, or `None` when nothing fits.
/// `seed` makes the exploration draw repeatable; `None` derives one from the
/// focus and how often it was examined, so a refresh does not flicker.
pub fn suggest(focus: &str, history: &InterestHistory, now_unix: i64, seed: Option<u64>) -> Option<Suggestion> {
    let m = matrix();
    let focus_node = canonical_node(focus);
    let focus = focus_node.as_str();

    // Focus fatigue: decayed count of looks at this node.
    let fatigue: f64 = history
        .events
        .iter()
        .filter(|e| e.kind == InterestKind::Focus && e.node == focus)
        .map(|e| decay(now_unix, e.at_unix))
        .sum();
    let eps = (EPS_BASE + EPS_STEP * (fatigue - 1.0).max(0.0)).min(EPS_MAX);

    let ignored: Vec<&str> = history
        .events
        .iter()
        .rev()
        .filter(|e| e.kind == InterestKind::Ignore)
        .take(IGNORE_MEMORY)
        .map(|e| e.node.as_str())
        .collect();

    // Direct edges, with a little credit for sharing topics with the focus.
    let mut direct: HashMap<&str, f64> = HashMap::new();
    for (n, w) in m.neighbors.get(focus).into_iter().flatten() {
        *direct.entry(n.as_str()).or_default() += w;
    }
    let focus_topics: &[(usize, f64)] = m.topics_of.get(focus).map(Vec::as_slice).unwrap_or(&[]);
    let topic_share = |c: &str| -> f64 {
        m.topics_of.get(c).into_iter().flatten().fold(0.0, |acc, &(tc, wc)| {
            acc + focus_topics.iter().filter(|f| f.0 == tc).map(|f| f.1 * wc).sum::<f64>()
        })
    };

    // Follow boost: candidates near what they recently chose to follow.
    let follows: Vec<(&str, f64)> = history
        .events
        .iter()
        .filter(|e| e.kind == InterestKind::Follow)
        .map(|e| (e.node.as_str(), decay(now_unix, e.at_unix)))
        .collect();
    let shares_topic = |a: &str, b: &str| {
        let ta = m.topics_of.get(a);
        let tb = m.topics_of.get(b);
        match (ta, tb) {
            (Some(ta), Some(tb)) => ta.iter().any(|x| tb.iter().any(|y| x.0 == y.0)),
            _ => false,
        }
    };
    let boost = |c: &str| {
        1.0 + FOLLOW_BOOST
            * follows
                .iter()
                .filter(|(f, _)| *f == c || shares_topic(f, c))
                .map(|(_, d)| d)
                .sum::<f64>()
                .min(2.0)
    };

    let allowed = |c: &str| c != focus && !ignored.contains(&c);

    // Exploit: the strongest direct neighbour.
    let mut keys: Vec<&str> = direct.keys().copied().collect();
    keys.sort_unstable();
    let mut best: Pick<'_> = None;
    for c in keys.into_iter().filter(|c| allowed(c)) {
        let s = (direct[c] + TOPIC_SHARE * topic_share(c)) * boost(c);
        consider(&mut best, c, s, false, None);
    }

    // Explore: the focus's main topic (lifted by what they follow), then its
    // strongest member or its hub, never the exploit pick.
    let main_topic = focus_topics
        .iter()
        .map(|&(ti, wf)| (ti, wf * boost(&m.topics[ti].hub)))
        .fold(None::<(usize, f64)>, |acc, (ti, s)| match acc {
            Some((ai, a)) if a > s || (a == s && m.topics[ai].id < m.topics[ti].id) => Some((ai, a)),
            _ => Some((ti, s)),
        })
        .map(|(ti, _)| ti);
    let mut best_wild: Pick<'_> = None;
    if let Some(ti) = main_topic {
        let t = &m.topics[ti];
        let exploit = best.map(|b| b.0);
        let pool = t.members.iter().map(|(n, w)| (n.as_str(), *w)).chain([(t.hub.as_str(), HUB_SHARE)]);
        for (c, wc) in pool {
            if allowed(c) && Some(c) != exploit {
                consider(&mut best_wild, c, wc * boost(c), true, Some(ti));
            }
        }
    }

    let draw = unit(seed.unwrap_or_else(|| {
        let mut h: u64 = 1469598103934665603;
        for byte in focus.bytes() {
            h = (h ^ byte as u64).wrapping_mul(1099511628211);
        }
        h ^ (fatigue.floor() as u64).wrapping_mul(0x9E37_79B9)
    }));
    let pick = if draw < eps { best_wild.or(best) } else { best.or(best_wild) };
    let (node, score, wildcard, ti) = pick?;
    let (title, kb_slug) = node_target(node);
    Some(Suggestion {
        node: node.to_string(),
        title,
        kb_slug,
        wildcard,
        topic: ti.map(|i| m.topics[i].title.clone()),
        score,
    })
}

pub fn suggest_in_root(root: &Path, focus: &str, now_unix: i64, seed: Option<u64>) -> Option<Suggestion> {
    suggest(focus, &load_history_in_root(root), now_unix, seed)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ev(node: &str, kind: InterestKind, at: i64) -> InterestEvent {
        InterestEvent { node: node.into(), kind, at_unix: at }
    }

    #[test]
    fn data_is_complete_and_consistent() {
        assert_eq!(topics().len(), 15);
        for t in topics() {
            assert!(guide_article(&t.hub).is_some(), "hub article for {}", t.id);
        }
        // Every lot in the catalogue has a meaning, and every Hermetic lot an article.
        for d in parabola_astro::arabic_parts::ARABIC_PARTS {
            assert!(lot_info(d.id).is_some(), "{}", d.id);
        }
        for (id, _, zr) in HERMETIC {
            let l = lot_info(id).unwrap();
            assert_eq!(l.zr_lot_index, Some(zr));
            assert!(guide_article(l.kb_slug.as_deref().unwrap()).is_some(), "{id}");
        }
        assert!(guide_article("kb://guides/cases").is_some());
        // Chart names resolve to the Hermetic lots.
        assert_eq!(lot_info("Eros").unwrap().id, "eros_hermetic");
        assert_eq!(lot_info("Lot of Fortune").unwrap().id, "fortune");
        // Every node in the matrix opens something real.
        for (n, _) in matrix().neighbors.iter() {
            let (_, slug) = node_target(n);
            if let Some(s) = slug {
                let found = guide_article(&s).is_some() || crate::knowledge::get_knowledge_article(&s).is_some();
                assert!(found, "{n} -> {s}");
            }
        }
    }

    #[test]
    fn suggests_directly_then_wildcards_when_one_node_is_examined_a_lot() {
        let now = 1_800_000_000;
        let fresh = InterestHistory::default();
        let s = suggest("body:venus", &fresh, now, Some(7)).unwrap();
        assert!(!s.wildcard, "{s:?}");

        // Ten looks at Venus in the last hour: exploration is at its cap, so a
        // draw under 0.6 reaches into a related topic.
        let busy = InterestHistory {
            events: (0..10).map(|i| ev("body:venus", InterestKind::Focus, now - i * 300)).collect(),
        };
        let seed = (0..).find(|&s| unit(s) < EPS_MAX - 0.05).unwrap();
        let w = suggest("body:venus", &busy, now, Some(seed)).unwrap();
        assert!(w.wildcard, "{w:?}");
        assert!(w.topic.is_some());
        assert_eq!(w.topic.as_deref(), Some("Love & relationships"), "{w:?}");
        assert!(m_has_topic_member(&w.node, "love") || w.node == "kb://topics/love", "{w:?}");
        assert_ne!(w.node, s.node, "a wildcard is never the plain suggestion");
    }

    fn m_has_topic_member(node: &str, topic: &str) -> bool {
        topics().iter().any(|t| t.id == topic && t.members.iter().any(|(n, _)| n == node))
    }

    #[test]
    fn an_ignored_suggestion_is_not_offered_again() {
        let now = 1_800_000_000;
        let first = suggest("house:7", &InterestHistory::default(), now, Some(99)).unwrap();
        let h = InterestHistory { events: vec![ev(&first.node, InterestKind::Ignore, now - 10)] };
        let second = suggest("house:7", &h, now, Some(99)).unwrap();
        assert_ne!(first.node, second.node);
    }

    #[test]
    fn same_inputs_same_answer_and_history_round_trips() {
        let now = 1_800_000_000;
        let a = suggest("lot:fortune", &InterestHistory::default(), now, None);
        let b = suggest("lot:fortune", &InterestHistory::default(), now, None);
        assert_eq!(a, b);
        // An article address counts as its node, so following a suggestion
        // into an article leads on instead of going blank.
        assert_eq!(canonical_node("kb://signs/taurus"), "sign:taurus");
        assert_eq!(canonical_node("kb://lots/eros"), "lot:eros_hermetic");
        for (_, slug) in topics().iter().flat_map(|t| t.members.iter()).map(|(n, _)| node_target(n)) {
            if let Some(slug) = slug {
                assert!(suggest(&slug, &InterestHistory::default(), now, None).is_some(), "{slug}");
            }
        }
        assert!(suggest("nothing:here", &InterestHistory::default(), now, None).is_none());

        let root = std::env::temp_dir().join(format!("parabola_kb_index_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        record_in_root(&root, "body:venus", InterestKind::Focus, now).unwrap();
        record_in_root(&root, "house:7", InterestKind::Ignore, now).unwrap();
        let h = load_history_in_root(&root);
        assert_eq!(h.events.len(), 2);
        assert!(record_in_root(&root, "", InterestKind::Focus, now).is_err());
        let _ = std::fs::remove_dir_all(&root);
    }
}
