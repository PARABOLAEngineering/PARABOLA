//! PARABOLA Script (`pscript-v1`): High-Speed Multi-Century Astrological Query,
//! Cross-Time Chart Comparison & Custom `.pcalc.json` Calculation Engine.
//!
//! Powered by Laminar One / legacy ephemeris DE441 (`swe_calc_ecl_eq_ut` + Rayon).

use std::collections::{BTreeMap, BTreeSet};
use std::os::raw::c_char;
use std::time::Instant;

use chrono::{Datelike, NaiveDate, NaiveTime, Utc};
use laminar_one::bindings::{
    SE_CERES, SE_CHIRON, SE_GREG_CAL, SE_JUNO, SE_JUPITER, SE_MARS, SE_MEAN_APOG, SE_MEAN_NODE,
    SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PALLAS, SE_PHOLUS, SE_PLUTO, SE_SATURN, SE_SUN,
    SE_TRUE_NODE, SE_URANUS, SE_VENUS, SE_VESTA, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH,
    swe_julday,
};
use laminar_one::sidereal::{
    JulianDate, ScopedStateGuard, SiderealConfig, calculate_planets_sidereal,
};
use laminar_one::{swe_calc_ecl_eq_ut, swe_set_sid_mode_if_changed};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use crate::analysis::{compute_full_chart_analysis_with_sidereal, house_for_longitude, search_cities};
use crate::arabic_parts::compute_arabic_parts;
use crate::fixed_stars::compute_fixed_stars;
use crate::lots::normalize_deg;
use crate::ops::{Ayanamsa, compute_houses_at};
use crate::patterns::format_deep_time_jd;
use crate::zodiac::{Element, Quality, Sign};

pub use crate::script_model::{
    DEFAULT_MAX_HITS, DEFAULT_MAX_STEPS, HARD_MAX_HITS, HARD_MAX_STEPS, SCRIPT_LANGUAGE_VERSION,
    SCRIPT_RESULT_FORMAT, ScriptChartSummary, ScriptConfig, ScriptExecutionResult,
    ScriptOutputSection, ScriptResultRow, script_result_to_csv,
};

// ─────────────────────────────────────────────────────────────────────────────
// Public Data Models
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptDiagnostic {
    pub line: usize,
    pub column: usize,
    pub severity: String, // "error" | "warning"
    pub message: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptValidationReport {
    pub valid: bool,
    #[serde(default)]
    pub diagnostics: Vec<ScriptDiagnostic>,
    #[serde(default)]
    pub referenced_bodies: Vec<String>,
    pub estimated_steps: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptCompletionItem {
    pub label: String,
    pub insert_text: String,
    pub kind: String, // "keyword" | "function" | "body" | "sign" | "aspect" | "snippet"
    pub signature: String,
    pub detail: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptGuideSection {
    pub slug: String,
    pub title: String,
    pub summary: String,
    pub body: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub example: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptFunctionDoc {
    pub name: String,
    pub category: String,
    pub signature: String,
    pub returns: String,
    pub description: String,
    pub example: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptRecipeDoc {
    pub id: String,
    pub title: String,
    pub description: String,
    pub script: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScriptLanguageGuideDoc {
    pub version: String,
    pub title: String,
    pub tagline: String,
    #[serde(default)]
    pub sections: Vec<ScriptGuideSection>,
    #[serde(default)]
    pub functions: Vec<ScriptFunctionDoc>,
    #[serde(default)]
    pub recipes: Vec<ScriptRecipeDoc>,
}

/// Decoupled host hooks so `script.rs` works both in-vault (resolving `CASE` charts
/// and executing `INTENT`) and inside the standalone `laminar-aphelion` SDK.
pub struct ScriptHooks<'a> {
    pub case_chart_resolver: Option<&'a dyn Fn(&str, &str) -> Result<ResolvedExternalChart, String>>,
    pub intent_executor: Option<&'a dyn Fn(&str) -> Result<serde_json::Value, String>>,
}

impl<'a> Default for ScriptHooks<'a> {
    fn default() -> Self {
        Self {
            case_chart_resolver: None,
            intent_executor: None,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ResolvedExternalChart {
    pub label: String,
    pub jd_ut: f64,
    pub lat: f64,
    pub lon: f64,
    pub hsys: Option<String>,
    pub location_name: String,
    pub sidereal_ayanamsa: Option<i32>,
}

// ─────────────────────────────────────────────────────────────────────────────
// Lexer & AST
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq)]
enum TokKind {
    Ident(String),
    Number(f64),
    Str(String),
    LParen,
    RParen,
    Comma,
    Dot,
    Semi,
    At,
    Plus,
    Minus,
    Star,
    Slash,
    EqEq,
    NotEq,
    LtEq,
    GtEq,
    Lt,
    Gt,
    Eq,
    Bang,
    AndAnd,
    OrOr,
}

#[derive(Debug, Clone)]
struct Token {
    kind: TokKind,
    line: usize,
    col: usize,
}

fn tokenize(src: &str) -> Result<Vec<Token>, ScriptDiagnostic> {
    let chars: Vec<char> = src.chars().collect();
    let n = chars.len();
    let mut i = 0usize;
    let mut line = 1usize;
    let mut col = 1usize;
    let mut out = Vec::new();

    while i < n {
        let ch = chars[i];
        if ch == '\n' {
            line += 1;
            col = 1;
            i += 1;
            continue;
        }
        if ch.is_whitespace() {
            col += 1;
            i += 1;
            continue;
        }
        // Line comments: # or //
        if ch == '#' || (ch == '/' && i + 1 < n && chars[i + 1] == '/') {
            while i < n && chars[i] != '\n' {
                i += 1;
            }
            continue;
        }

        let start_col = col;
        // String literals "..." or '...'
        if ch == '"' || ch == '\'' {
            let quote = ch;
            i += 1;
            col += 1;
            let mut s = String::new();
            let mut closed = false;
            while i < n {
                let c = chars[i];
                if c == '\\' && i + 1 < n {
                    let next = chars[i + 1];
                    match next {
                        'n' => s.push('\n'),
                        't' => s.push('\t'),
                        '\\' => s.push('\\'),
                        '"' => s.push('"'),
                        '\'' => s.push('\''),
                        other => {
                            s.push('\\');
                            s.push(other);
                        }
                    }
                    i += 2;
                    col += 2;
                    continue;
                }
                if c == quote {
                    closed = true;
                    i += 1;
                    col += 1;
                    break;
                }
                if c == '\n' {
                    line += 1;
                    col = 1;
                } else {
                    col += 1;
                }
                s.push(c);
                i += 1;
            }
            if !closed {
                return Err(ScriptDiagnostic {
                    line,
                    column: start_col,
                    severity: "error".to_string(),
                    message: "Unterminated string literal".to_string(),
                });
            }
            out.push(Token {
                kind: TokKind::Str(s),
                line,
                col: start_col,
            });
            continue;
        }

        // Iso-like unquoted dates e.g. 2020-01-12 or 2026-04-02T12:30:00Z!
        // Detect YYYY-MM-DD (4 digits followed by '-' digit digit '-' digit digit) cleanly so
        // users can write `SCAN FROM 1900-01-01 TO 2100-12-31` without mandatory quotes!
        if ch.is_ascii_digit() {
            let rest: String = chars[i..n.min(i + 25)].iter().collect();
            if let Some(date_tok) = try_match_unquoted_date(&rest) {
                let len_chars = date_tok.chars().count();
                i += len_chars;
                col += len_chars;
                out.push(Token {
                    kind: TokKind::Str(date_tok),
                    line,
                    col: start_col,
                });
                continue;
            }
            // Also handle step durations like `2d`, `6h`, `1w`, `1m`, `1y`, `1mo`, `30min` as single string or keep number + unit?
            // Keeping number separate from unit lets both `STEP 2d` and arithmetic work! Wait: `2d` as Ident/Str? Wait:
            // Let's check: numeric literal followed immediately by alpha unit ONLY makes sense in `STEP 2d`, or we parse `Number` + optional trailing `Ident`!
            // That's SO clean: parse pure number here, and in `STEP` check either `Str("2d")` or `Number + Ident` (adjacent or space-separated)!
            let mut num_str = String::new();
            let mut has_dot = false;
            while i < n && (chars[i].is_ascii_digit() || (chars[i] == '.' && !has_dot && i + 1 < n && chars[i + 1].is_ascii_digit())) {
                if chars[i] == '.' {
                    has_dot = true;
                }
                num_str.push(chars[i]);
                i += 1;
                col += 1;
            }
            let val: f64 = num_str.parse().map_err(|_| ScriptDiagnostic {
                line,
                column: start_col,
                severity: "error".to_string(),
                message: format!("Invalid numeric literal '{num_str}'"),
            })?;
            out.push(Token {
                kind: TokKind::Number(val),
                line,
                col: start_col,
            });
            continue;
        }

        // Identifiers
        if ch.is_ascii_alphabetic() || ch == '_' {
            let mut ident = String::new();
            while i < n && (chars[i].is_ascii_alphanumeric() || chars[i] == '_') {
                ident.push(chars[i]);
                i += 1;
                col += 1;
            }
            out.push(Token {
                kind: TokKind::Ident(ident),
                line,
                col: start_col,
            });
            continue;
        }

        // Two-char operators
        let next = chars.get(i + 1).copied();
        let two = match (ch, next) {
            ('=', Some('=')) => Some(TokKind::EqEq),
            ('!', Some('=')) => Some(TokKind::NotEq),
            ('<', Some('=')) => Some(TokKind::LtEq),
            ('>', Some('=')) => Some(TokKind::GtEq),
            ('&', Some('&')) => Some(TokKind::AndAnd),
            ('|', Some('|')) => Some(TokKind::OrOr),
            _ => None,
        };
        if let Some(tk) = two {
            i += 2;
            col += 2;
            out.push(Token {
                kind: tk,
                line,
                col: start_col,
            });
            continue;
        }

        // Single-char tokens
        let single = match ch {
            '(' => Some(TokKind::LParen),
            ')' => Some(TokKind::RParen),
            ',' => Some(TokKind::Comma),
            '.' => Some(TokKind::Dot),
            ';' => Some(TokKind::Semi),
            '@' => Some(TokKind::At),
            '+' => Some(TokKind::Plus),
            '-' => Some(TokKind::Minus),
            '*' => Some(TokKind::Star),
            '/' => Some(TokKind::Slash),
            '<' => Some(TokKind::Lt),
            '>' => Some(TokKind::Gt),
            '=' => Some(TokKind::Eq),
            '!' => Some(TokKind::Bang),
            _ => None,
        };
        if let Some(tk) = single {
            i += 1;
            col += 1;
            out.push(Token {
                kind: tk,
                line,
                col: start_col,
            });
            continue;
        }

        return Err(ScriptDiagnostic {
            line,
            column: start_col,
            severity: "error".to_string(),
            message: format!("Unexpected character '{ch}'"),
        });
    }

    Ok(out)
}

fn try_match_unquoted_date(s: &str) -> Option<String> {
    let bytes = s.as_bytes();
    // Require YYYY-MM-DD (at least 10 chars)
    if bytes.len() < 10 {
        return None;
    }
    if !(bytes[0..4].iter().all(u8::is_ascii_digit)
        && bytes[4] == b'-'
        && bytes[5..7].iter().all(u8::is_ascii_digit)
        && bytes[7] == b'-'
        && bytes[8..10].iter().all(u8::is_ascii_digit))
    {
        return None;
    }
    let mut end = 10;
    if bytes.len() >= 19
        && (bytes[10] == b'T' || bytes[10] == b't')
        && bytes[11..13].iter().all(u8::is_ascii_digit)
        && bytes[13] == b':'
        && bytes[14..16].iter().all(u8::is_ascii_digit)
        && bytes[16] == b':'
        && bytes[17..19].iter().all(u8::is_ascii_digit)
    {
        end = 19;
        if bytes.get(19) == Some(&b'Z') || bytes.get(19) == Some(&b'z') {
            end = 20;
        }
    }
    Some(s[..end].to_string())
}

#[derive(Debug, Clone)]
enum Expr {
    Number(f64),
    Str(String),
    Bool(bool),
    Ident(String),
    Member {
        chart: String,
        field: String,
    },
    UnaryOp {
        op: UnaryOp,
        expr: Box<Expr>,
    },
    BinaryOp {
        op: BinOp,
        left: Box<Expr>,
        right: Box<Expr>,
    },
    Call {
        name: String,
        args: Vec<Expr>,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum UnaryOp {
    Neg,
    Not,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum BinOp {
    Add,
    Sub,
    Mul,
    Div,
    Eq,
    Ne,
    Lt,
    Le,
    Gt,
    Ge,
    And,
    Or,
}

#[derive(Debug, Clone)]
enum DateSpec {
    Calendar(String),
    Year(i32),
    Jd(f64),
    Now,
}

#[derive(Debug, Clone)]
enum LocationSpec {
    City(String),
    Coords(f64, f64),
}

#[derive(Debug, Clone)]
enum ChartSourceSpec {
    DateAt {
        date: DateSpec,
        loc: Option<LocationSpec>,
    },
    JdAt {
        jd: f64,
        loc: Option<LocationSpec>,
    },
    CaseChart {
        case_id: String,
        chart_id: String,
    },
}

#[derive(Debug, Clone)]
enum Statement {
    Title(String),
    Config(Vec<(String, ConfigValue)>),
    Chart {
        alias: String,
        source: ChartSourceSpec,
    },
    Let {
        name: String,
        expr: Expr,
    },
    Scan {
        from: DateSpec,
        to: DateSpec,
        step_days: f64,
        limit: Option<usize>,
        where_expr: Expr,
        select_cols: Vec<(String, Expr)>,
    },
    Sample {
        from: DateSpec,
        to: DateSpec,
        step_days: f64,
        limit: Option<usize>,
        where_expr: Option<Expr>,
        select_cols: Vec<(String, Expr)>,
    },
    ComparePairwise {
        charts: Vec<String>,
        where_expr: Option<Expr>,
        select_cols: Vec<(String, Expr)>,
    },
    CompareAcross {
        chart: String,
        from: DateSpec,
        to: DateSpec,
        step_days: f64,
        limit: Option<usize>,
        where_expr: Expr,
        select_cols: Vec<(String, Expr)>,
    },
    Intent {
        raw_intent: String,
    },
}

#[derive(Debug, Clone)]
enum ConfigValue {
    Str(String),
    Num(f64),
    Coords(f64, f64),
}

struct Parser {
    tokens: Vec<Token>,
    pos: usize,
}

impl Parser {
    fn new(tokens: Vec<Token>) -> Self {
        Self { tokens, pos: 0 }
    }

    fn peek(&self) -> Option<&Token> {
        self.tokens.get(self.pos)
    }

    fn at_end(&self) -> bool {
        self.pos >= self.tokens.len()
    }

    fn last_pos(&self) -> (usize, usize) {
        if let Some(t) = self.tokens.get(self.pos) {
            (t.line, t.col)
        } else if let Some(t) = self.tokens.last() {
            (t.line, t.col + 1)
        } else {
            (1, 1)
        }
    }

    fn err(&self, msg: impl Into<String>) -> ScriptDiagnostic {
        let (line, column) = self.last_pos();
        ScriptDiagnostic {
            line,
            column,
            severity: "error".to_string(),
            message: msg.into(),
        }
    }

    fn next(&mut self) -> Option<Token> {
        let tok = self.tokens.get(self.pos).cloned();
        if tok.is_some() {
            self.pos += 1;
        }
        tok
    }

    fn peek_ident_eq(&self, kw: &str) -> bool {
        matches!(
            self.peek().map(|t| &t.kind),
            Some(TokKind::Ident(s)) if s.eq_ignore_ascii_case(kw)
        )
    }

    fn eat_ident_eq(&mut self, kw: &str) -> bool {
        if self.peek_ident_eq(kw) {
            self.pos += 1;
            true
        } else {
            false
        }
    }

    fn at_stmt_boundary(&self) -> bool {
        if self.at_end() {
            return true;
        }
        if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Semi)) {
            return true;
        }
        if let Some(TokKind::Ident(s)) = self.peek().map(|t| &t.kind) {
            matches!(
                s.to_ascii_uppercase().as_str(),
                "TITLE" | "CONFIG" | "CHART" | "LET" | "SCAN" | "SAMPLE" | "COMPARE" | "INTENT"
            )
        } else {
            false
        }
    }

    fn expect_ident(&mut self, label: &str) -> Result<String, ScriptDiagnostic> {
        match self.next() {
            Some(Token {
                kind: TokKind::Ident(s),
                ..
            }) => Ok(s),
            _ => Err(self.err(format!("Expected {label}"))),
        }
    }

    fn expect_str_or_ident(&mut self, label: &str) -> Result<String, ScriptDiagnostic> {
        match self.next() {
            Some(Token {
                kind: TokKind::Str(s),
                ..
            })
            | Some(Token {
                kind: TokKind::Ident(s),
                ..
            }) => Ok(s),
            _ => Err(self.err(format!("Expected {label}"))),
        }
    }

    fn expect_kind(&mut self, kind: &TokKind, desc: &str) -> Result<(), ScriptDiagnostic> {
        if self.peek().map(|t| &t.kind) == Some(kind) {
            self.pos += 1;
            Ok(())
        } else {
            Err(self.err(format!("Expected {desc}")))
        }
    }

    fn parse_signed_number(&mut self, desc: &str) -> Result<f64, ScriptDiagnostic> {
        let neg = if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Minus)) {
            self.pos += 1;
            true
        } else {
            false
        };
        match self.next() {
            Some(Token {
                kind: TokKind::Number(n),
                ..
            }) => Ok(if neg { -n } else { n }),
            _ => Err(self.err(format!("Expected number for {desc}"))),
        }
    }

    fn parse_program(&mut self) -> Result<Vec<Statement>, ScriptDiagnostic> {
        let mut stmts = Vec::new();
        while !self.at_end() {
            while matches!(self.peek().map(|t| &t.kind), Some(TokKind::Semi)) {
                self.pos += 1;
            }
            if self.at_end() {
                break;
            }
            stmts.push(self.parse_statement()?);
            while matches!(self.peek().map(|t| &t.kind), Some(TokKind::Semi)) {
                self.pos += 1;
            }
        }
        if stmts.is_empty() {
            return Err(ScriptDiagnostic {
                line: 1,
                column: 1,
                severity: "error".to_string(),
                message: "Script is empty. Add a SCAN, SAMPLE, COMPARE, or INTENT statement."
                    .to_string(),
            });
        }
        Ok(stmts)
    }

    fn parse_statement(&mut self) -> Result<Statement, ScriptDiagnostic> {
        let kw = self.expect_ident("statement keyword (TITLE, CONFIG, CHART, LET, SCAN, SAMPLE, COMPARE, INTENT)")?;
        match kw.to_ascii_uppercase().as_str() {
            "TITLE" => {
                let s = self.expect_str_or_ident("script title string")?;
                Ok(Statement::Title(s))
            }
            "CONFIG" => self.parse_config(),
            "CHART" => self.parse_chart(),
            "LET" => self.parse_let(),
            "SCAN" => self.parse_scan(),
            "SAMPLE" => self.parse_sample(),
            "COMPARE" => self.parse_compare(),
            "INTENT" => {
                let raw = self.expect_str_or_ident("intent command string")?;
                Ok(Statement::Intent { raw_intent: raw })
            }
            other => Err(self.err(format!(
                "Unknown statement '{other}'. Expected TITLE, CONFIG, CHART, LET, SCAN, SAMPLE, COMPARE, or INTENT."
            ))),
        }
    }

    fn parse_config(&mut self) -> Result<Statement, ScriptDiagnostic> {
        let mut pairs = Vec::new();
        loop {
            let key = self.expect_ident("CONFIG key (zodiac, houses, location, max_steps, max_hits)")?;
            self.expect_kind(&TokKind::Eq, "'='")?;
            let val = if matches!(self.peek().map(|t| &t.kind), Some(TokKind::LParen)) {
                self.pos += 1;
                let lat = self.parse_signed_number("latitude")?;
                self.expect_kind(&TokKind::Comma, "','")?;
                let lon = self.parse_signed_number("longitude")?;
                self.expect_kind(&TokKind::RParen, "')'")?;
                ConfigValue::Coords(lat, lon)
            } else if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Number(_)) | Some(TokKind::Minus)) {
                ConfigValue::Num(self.parse_signed_number("config number")?)
            } else {
                ConfigValue::Str(self.expect_str_or_ident("config string value")?)
            };
            pairs.push((key, val));
            if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Comma)) {
                self.pos += 1;
            } else {
                break;
            }
        }
        Ok(Statement::Config(pairs))
    }

    fn parse_location_spec(&mut self) -> Result<LocationSpec, ScriptDiagnostic> {
        if matches!(self.peek().map(|t| &t.kind), Some(TokKind::LParen)) {
            self.pos += 1;
            let lat = self.parse_signed_number("latitude")?;
            self.expect_kind(&TokKind::Comma, "','")?;
            let lon = self.parse_signed_number("longitude")?;
            self.expect_kind(&TokKind::RParen, "')'")?;
            Ok(LocationSpec::Coords(lat, lon))
        } else {
            let city = self.expect_str_or_ident("city name")?;
            Ok(LocationSpec::City(city))
        }
    }

    fn parse_date_spec(&mut self) -> Result<DateSpec, ScriptDiagnostic> {
        if self.eat_ident_eq("JD") {
            let jd = self.parse_signed_number("Julian Date")?;
            return Ok(DateSpec::Jd(jd));
        }
        if self.eat_ident_eq("NOW") {
            return Ok(DateSpec::Now);
        }
        if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Minus) | Some(TokKind::Number(_))) {
            let yr = self.parse_signed_number("year")?.round() as i32;
            return Ok(DateSpec::Year(yr));
        }
        let s = self.expect_str_or_ident("date string (e.g. \"1990-05-12 05:15\" or 2020-01-12)")?;
        let up = s.trim().to_ascii_uppercase();
        if up == "NOW" || up == "TODAY" {
            return Ok(DateSpec::Now);
        }
        if let Some(rest) = up.strip_prefix("JD ") {
            let jd: f64 = rest.trim().parse().map_err(|_| self.err("Invalid JD value"))?;
            return Ok(DateSpec::Jd(jd));
        }
        Ok(DateSpec::Calendar(s))
    }

    fn parse_chart(&mut self) -> Result<Statement, ScriptDiagnostic> {
        let alias = self.expect_ident("chart alias")?;
        self.expect_kind(&TokKind::Eq, "'='")?;
        if self.eat_ident_eq("CASE") {
            let case_id = self.expect_str_or_ident("case ID")?;
            let chart_id = if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Slash) | Some(TokKind::Comma)) {
                self.pos += 1;
                self.expect_str_or_ident("chart ID")?
            } else {
                String::new()
            };
            return Ok(Statement::Chart {
                alias,
                source: ChartSourceSpec::CaseChart { case_id, chart_id },
            });
        }
        if self.eat_ident_eq("JD") {
            let jd = self.parse_signed_number("Julian Date")?;
            let loc = if matches!(self.peek().map(|t| &t.kind), Some(TokKind::At)) {
                self.pos += 1;
                Some(self.parse_location_spec()?)
            } else {
                None
            };
            return Ok(Statement::Chart {
                alias,
                source: ChartSourceSpec::JdAt { jd, loc },
            });
        }
        let date = self.parse_date_spec()?;
        let loc = if matches!(self.peek().map(|t| &t.kind), Some(TokKind::At)) {
            self.pos += 1;
            Some(self.parse_location_spec()?)
        } else {
            None
        };
        Ok(Statement::Chart {
            alias,
            source: ChartSourceSpec::DateAt { date, loc },
        })
    }

    fn parse_let(&mut self) -> Result<Statement, ScriptDiagnostic> {
        let name = self.expect_ident("variable name")?;
        self.expect_kind(&TokKind::Eq, "'='")?;
        let expr = self.parse_expr()?;
        Ok(Statement::Let { name, expr })
    }

    fn parse_step_days(&mut self) -> Result<f64, ScriptDiagnostic> {
        if let Some(Token {
            kind: TokKind::Str(s),
            ..
        }) = self.peek().cloned()
        {
            self.pos += 1;
            return parse_step_string(&s).map_err(|m| self.err(m));
        }
        let n = self.parse_signed_number("STEP count")?;
        if n <= 0.0 || !n.is_finite() {
            return Err(self.err("STEP interval must be > 0"));
        }
        let unit = if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Ident(_))) {
            self.expect_ident("step unit")?
        } else {
            "d".to_string()
        };
        let days = unit_multiplier_days(&unit)
            .map(|m| n * m)
            .map_err(|e| self.err(e))?;
        if days <= 0.0 || !days.is_finite() {
            return Err(self.err("STEP interval must be positive and finite"));
        }
        Ok(days)
    }

    fn parse_select_list(&mut self) -> Result<Vec<(String, Expr)>, ScriptDiagnostic> {
        let mut cols = Vec::new();
        loop {
            let start = self.pos;
            let expr = self.parse_expr()?;
            let label = if self.eat_ident_eq("AS") {
                self.expect_str_or_ident("column alias")?
            } else {
                format_expr_label(&self.tokens[start..self.pos])
            };
            cols.push((label, expr));
            if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Comma)) {
                self.pos += 1;
            } else {
                break;
            }
        }
        Ok(cols)
    }

    #[allow(clippy::type_complexity)]
    fn parse_range_clause(
        &mut self,
        ctx: &str,
        default_step: f64,
        where_required: bool,
        select_required: bool,
    ) -> Result<(DateSpec, DateSpec, f64, Option<usize>, Option<Expr>, Vec<(String, Expr)>), ScriptDiagnostic> {
        if !self.eat_ident_eq("FROM") {
            return Err(self.err(format!("{ctx} expects FROM <start>")));
        }
        let from = self.parse_date_spec()?;
        if !self.eat_ident_eq("TO") {
            return Err(self.err(format!("{ctx} expects TO <end>")));
        }
        let to = self.parse_date_spec()?;
        let step_days = if self.eat_ident_eq("STEP") {
            self.parse_step_days()?
        } else {
            default_step
        };
        let limit = if self.eat_ident_eq("LIMIT") {
            Some(self.parse_signed_number("LIMIT")?.max(1.0) as usize)
        } else {
            None
        };
        let where_expr = if self.eat_ident_eq("WHERE") {
            Some(self.parse_expr()?)
        } else if where_required {
            return Err(self.err(format!("{ctx} expects WHERE <boolean condition>")));
        } else {
            None
        };
        let select_cols = if self.eat_ident_eq("SELECT") {
            self.parse_select_list()?
        } else if select_required {
            return Err(self.err(format!("{ctx} expects SELECT <col1>, <col2>, ...")));
        } else {
            Vec::new()
        };
        Ok((from, to, step_days, limit, where_expr, select_cols))
    }

    fn parse_scan(&mut self) -> Result<Statement, ScriptDiagnostic> {
        let (from, to, step_days, limit, where_expr, select_cols) =
            self.parse_range_clause("SCAN", 1.0, true, false)?;
        Ok(Statement::Scan {
            from,
            to,
            step_days,
            limit,
            where_expr: where_expr.expect("WHERE required"),
            select_cols,
        })
    }

    fn parse_sample(&mut self) -> Result<Statement, ScriptDiagnostic> {
        let (from, to, step_days, limit, where_expr, select_cols) =
            self.parse_range_clause("SAMPLE", 7.0, false, true)?;
        Ok(Statement::Sample {
            from,
            to,
            step_days,
            limit,
            where_expr,
            select_cols,
        })
    }

    fn parse_compare(&mut self) -> Result<Statement, ScriptDiagnostic> {
        let first = self.expect_ident("chart alias")?;
        if self.eat_ident_eq("ACROSS") {
            let (from, to, step_days, limit, where_expr, select_cols) =
                self.parse_range_clause("COMPARE ... ACROSS", 1.0, true, false)?;
            return Ok(Statement::CompareAcross {
                chart: first,
                from,
                to,
                step_days,
                limit,
                where_expr: where_expr.expect("WHERE required"),
                select_cols,
            });
        }

        if !self.eat_ident_eq("WITH") {
            return Err(self.err(
                "COMPARE expects either 'WITH <chart2>' or 'ACROSS FROM <start> TO <end>'",
            ));
        }
        let mut charts = vec![first, self.expect_ident("second chart alias")?];
        while self.eat_ident_eq("AND") || matches!(self.peek().map(|t| &t.kind), Some(TokKind::Comma)) {
            if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Comma)) {
                self.pos += 1;
            }
            charts.push(self.expect_ident("additional chart alias")?);
        }
        let where_expr = if self.eat_ident_eq("WHERE") {
            Some(self.parse_expr()?)
        } else {
            None
        };
        let select_cols = if !self.at_stmt_boundary() && self.eat_ident_eq("SELECT") {
            self.parse_select_list()?
        } else {
            Vec::new()
        };
        Ok(Statement::ComparePairwise {
            charts,
            where_expr,
            select_cols,
        })
    }

    // ── Expression precedence climbing ────────────────────────────────────

    fn parse_left_assoc<N, M>(
        &mut self,
        mut next: N,
        mut match_op: M,
    ) -> Result<Expr, ScriptDiagnostic>
    where
        N: FnMut(&mut Self) -> Result<Expr, ScriptDiagnostic>,
        M: FnMut(&mut Self) -> Option<BinOp>,
    {
        let mut left = next(self)?;
        while let Some(op) = match_op(self) {
            let right = next(self)?;
            left = Expr::BinaryOp {
                op,
                left: Box::new(left),
                right: Box::new(right),
            };
        }
        Ok(left)
    }

    fn parse_expr(&mut self) -> Result<Expr, ScriptDiagnostic> {
        self.parse_or()
    }

    fn parse_or(&mut self) -> Result<Expr, ScriptDiagnostic> {
        self.parse_left_assoc(Self::parse_and, |p| {
            if p.eat_ident_eq("OR") {
                Some(BinOp::Or)
            } else if matches!(p.peek().map(|t| &t.kind), Some(TokKind::OrOr)) {
                p.pos += 1;
                Some(BinOp::Or)
            } else {
                None
            }
        })
    }

    fn parse_and(&mut self) -> Result<Expr, ScriptDiagnostic> {
        self.parse_left_assoc(Self::parse_cmp, |p| {
            if p.eat_ident_eq("AND") {
                Some(BinOp::And)
            } else if matches!(p.peek().map(|t| &t.kind), Some(TokKind::AndAnd)) {
                p.pos += 1;
                Some(BinOp::And)
            } else {
                None
            }
        })
    }

    fn parse_cmp(&mut self) -> Result<Expr, ScriptDiagnostic> {
        self.parse_left_assoc(Self::parse_add, |p| {
            let op = match p.peek().map(|t| &t.kind) {
                Some(TokKind::EqEq) => BinOp::Eq,
                Some(TokKind::NotEq) => BinOp::Ne,
                Some(TokKind::Lt) => BinOp::Lt,
                Some(TokKind::LtEq) => BinOp::Le,
                Some(TokKind::Gt) => BinOp::Gt,
                Some(TokKind::GtEq) => BinOp::Ge,
                _ => return None,
            };
            p.pos += 1;
            Some(op)
        })
    }

    fn parse_add(&mut self) -> Result<Expr, ScriptDiagnostic> {
        self.parse_left_assoc(Self::parse_mul, |p| {
            let op = match p.peek().map(|t| &t.kind) {
                Some(TokKind::Plus) => BinOp::Add,
                Some(TokKind::Minus) => BinOp::Sub,
                _ => return None,
            };
            p.pos += 1;
            Some(op)
        })
    }

    fn parse_mul(&mut self) -> Result<Expr, ScriptDiagnostic> {
        self.parse_left_assoc(Self::parse_unary, |p| {
            let op = match p.peek().map(|t| &t.kind) {
                Some(TokKind::Star) => BinOp::Mul,
                Some(TokKind::Slash) => BinOp::Div,
                _ => return None,
            };
            p.pos += 1;
            Some(op)
        })
    }

    fn parse_unary(&mut self) -> Result<Expr, ScriptDiagnostic> {
        if self.eat_ident_eq("NOT") || matches!(self.peek().map(|t| &t.kind), Some(TokKind::Bang)) {
            if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Bang)) {
                self.pos += 1;
            }
            let inner = self.parse_unary()?;
            return Ok(Expr::UnaryOp {
                op: UnaryOp::Not,
                expr: Box::new(inner),
            });
        }
        if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Minus)) {
            self.pos += 1;
            let inner = self.parse_unary()?;
            return Ok(Expr::UnaryOp {
                op: UnaryOp::Neg,
                expr: Box::new(inner),
            });
        }
        self.parse_primary()
    }

    fn parse_primary(&mut self) -> Result<Expr, ScriptDiagnostic> {
        match self.next() {
            Some(Token {
                kind: TokKind::Number(n),
                ..
            }) => Ok(Expr::Number(n)),
            Some(Token {
                kind: TokKind::Str(s),
                ..
            }) => Ok(Expr::Str(s)),
            Some(Token {
                kind: TokKind::LParen,
                ..
            }) => {
                let inner = self.parse_expr()?;
                self.expect_kind(&TokKind::RParen, "')'")?;
                Ok(inner)
            }
            Some(Token {
                kind: TokKind::Ident(name),
                ..
            }) => {
                if name.eq_ignore_ascii_case("true") {
                    return Ok(Expr::Bool(true));
                }
                if name.eq_ignore_ascii_case("false") {
                    return Ok(Expr::Bool(false));
                }
                if matches!(self.peek().map(|t| &t.kind), Some(TokKind::LParen)) {
                    self.pos += 1;
                    let mut args = Vec::new();
                    if !matches!(self.peek().map(|t| &t.kind), Some(TokKind::RParen)) {
                        loop {
                            args.push(self.parse_expr()?);
                            if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Comma)) {
                                self.pos += 1;
                            } else {
                                break;
                            }
                        }
                    }
                    self.expect_kind(&TokKind::RParen, "')'")?;
                    return Ok(Expr::Call { name, args });
                }
                if matches!(self.peek().map(|t| &t.kind), Some(TokKind::Dot)) {
                    self.pos += 1;
                    let field = self.expect_ident("body/angle name after '.'")?;
                    return Ok(Expr::Member { chart: name, field });
                }
                Ok(Expr::Ident(name))
            }
            other => {
                let msg = match other {
                    Some(t) => format!("Unexpected token {:?} inside expression", t.kind),
                    None => "Unexpected end of expression".to_string(),
                };
                Err(self.err(msg))
            }
        }
    }
}

fn format_expr_label(slice: &[Token]) -> String {
    let mut s = String::new();
    for tok in slice {
        match &tok.kind {
            TokKind::Ident(id) => s.push_str(id),
            TokKind::Number(n) => {
                if n.fract().abs() < 1e-9 {
                    s.push_str(&format!("{}", *n as i64));
                } else {
                    s.push_str(&format!("{n}"));
                }
            }
            TokKind::Str(v) => {
                s.push('"');
                s.push_str(v);
                s.push('"');
            }
            TokKind::LParen => s.push('('),
            TokKind::RParen => s.push(')'),
            TokKind::Comma => s.push_str(", "),
            TokKind::Dot => s.push('.'),
            TokKind::Plus => s.push_str(" + "),
            TokKind::Minus => s.push('-'),
            TokKind::Star => s.push_str(" * "),
            TokKind::Slash => s.push_str(" / "),
            _ => {}
        }
    }
    if s.is_empty() {
        "value".to_string()
    } else {
        s
    }
}

fn parse_step_string(raw: &str) -> Result<f64, String> {
    let s = raw.trim().to_ascii_lowercase();
    let split_idx = s
        .find(|c: char| !c.is_ascii_digit() && c != '.')
        .unwrap_or(s.len());
    let num_part = &s[..split_idx];
    let unit_part = s[split_idx..].trim();
    let n: f64 = num_part
        .parse()
        .map_err(|_| format!("Invalid STEP value '{raw}' (expected e.g. 6h, 2d, 1w, 1m, 1y)"))?;
    if n <= 0.0 || !n.is_finite() {
        return Err(format!("STEP value must be positive: '{raw}'"));
    }
    let unit = if unit_part.is_empty() { "d" } else { unit_part };
    let days = n * unit_multiplier_days(unit)?;
    if days <= 0.0 || !days.is_finite() {
        return Err(format!("STEP value must be positive and finite: '{raw}'"));
    }
    Ok(days)
}

fn unit_multiplier_days(unit: &str) -> Result<f64, String> {
    match unit.trim().to_ascii_lowercase().as_str() {
        "min" | "mins" | "minute" | "minutes" => Ok(1.0 / 1440.0),
        "h" | "hr" | "hrs" | "hour" | "hours" => Ok(1.0 / 24.0),
        "d" | "day" | "days" => Ok(1.0),
        "w" | "wk" | "wks" | "week" | "weeks" => Ok(7.0),
        "m" | "mo" | "mos" | "month" | "months" => Ok(30.4375),
        "y" | "yr" | "yrs" | "year" | "years" => Ok(365.25),
        other => Err(format!(
            "Unknown STEP unit '{other}'. Supported: min, h, d, w, m/mo, y."
        )),
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Ephemeris, Coordinate & Expression Evaluation Runtime
// ─────────────────────────────────────────────────────────────────────────────

const ALL_BODY_IDS_FOR_AGGREGATES: &[i32] = &[
    SE_SUN as i32,
    SE_MOON as i32,
    SE_MERCURY as i32,
    SE_VENUS as i32,
    SE_MARS as i32,
    SE_JUPITER as i32,
    SE_SATURN as i32,
    SE_URANUS as i32,
    SE_NEPTUNE as i32,
    SE_PLUTO as i32,
];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
enum PointKind {
    Body(i32),
    SouthNode,
    Asc,
    Mc,
    Dsc,
    Ic,
    Fortune,
    Spirit,
}

fn resolve_point_kind(raw: &str) -> Option<PointKind> {
    let norm = raw.trim().to_ascii_lowercase().replace(['_', '-', ' '], "");
    match norm.as_str() {
        "sun" | "sol" => Some(PointKind::Body(SE_SUN as i32)),
        "moon" | "luna" => Some(PointKind::Body(SE_MOON as i32)),
        "mercury" | "merc" => Some(PointKind::Body(SE_MERCURY as i32)),
        "venus" => Some(PointKind::Body(SE_VENUS as i32)),
        "mars" => Some(PointKind::Body(SE_MARS as i32)),
        "jupiter" | "jup" => Some(PointKind::Body(SE_JUPITER as i32)),
        "saturn" | "sat" => Some(PointKind::Body(SE_SATURN as i32)),
        "uranus" | "ura" => Some(PointKind::Body(SE_URANUS as i32)),
        "neptune" | "nep" => Some(PointKind::Body(SE_NEPTUNE as i32)),
        "pluto" | "plu" => Some(PointKind::Body(SE_PLUTO as i32)),
        "northnode" | "truenode" | "node" | "nn" | "rahu" => {
            Some(PointKind::Body(SE_TRUE_NODE as i32))
        }
        "southnode" | "sn" | "ketu" => Some(PointKind::SouthNode),
        "meannode" => Some(PointKind::Body(SE_MEAN_NODE as i32)),
        "lilith" | "meanapog" | "blackmoonlilith" | "apogee" => {
            Some(PointKind::Body(SE_MEAN_APOG as i32))
        }
        "chiron" => Some(PointKind::Body(SE_CHIRON as i32)),
        "ceres" => Some(PointKind::Body(SE_CERES as i32)),
        "pallas" => Some(PointKind::Body(SE_PALLAS as i32)),
        "juno" => Some(PointKind::Body(SE_JUNO as i32)),
        "vesta" => Some(PointKind::Body(SE_VESTA as i32)),
        "pholus" => Some(PointKind::Body(SE_PHOLUS as i32)),
        "asc" | "ascendant" => Some(PointKind::Asc),
        "mc" | "midheaven" => Some(PointKind::Mc),
        "dsc" | "desc" | "descendant" => Some(PointKind::Dsc),
        "ic" | "imumcoeli" => Some(PointKind::Ic),
        "fortune" | "partoffortune" | "lotoffortune" => Some(PointKind::Fortune),
        "spirit" | "partofspirit" | "lotofspirit" => Some(PointKind::Spirit),
        _ => None,
    }
}

fn point_kind_display_name(pk: PointKind) -> &'static str {
    match pk {
        PointKind::Body(id) if id == SE_SUN as i32 => "Sun",
        PointKind::Body(id) if id == SE_MOON as i32 => "Moon",
        PointKind::Body(id) if id == SE_MERCURY as i32 => "Mercury",
        PointKind::Body(id) if id == SE_VENUS as i32 => "Venus",
        PointKind::Body(id) if id == SE_MARS as i32 => "Mars",
        PointKind::Body(id) if id == SE_JUPITER as i32 => "Jupiter",
        PointKind::Body(id) if id == SE_SATURN as i32 => "Saturn",
        PointKind::Body(id) if id == SE_URANUS as i32 => "Uranus",
        PointKind::Body(id) if id == SE_NEPTUNE as i32 => "Neptune",
        PointKind::Body(id) if id == SE_PLUTO as i32 => "Pluto",
        PointKind::Body(id) if id == SE_TRUE_NODE as i32 => "North Node",
        PointKind::Body(id) if id == SE_MEAN_NODE as i32 => "Mean Node",
        PointKind::Body(id) if id == SE_MEAN_APOG as i32 => "Black Moon Lilith",
        PointKind::Body(id) if id == SE_CHIRON as i32 => "Chiron",
        PointKind::Body(id) if id == SE_CERES as i32 => "Ceres",
        PointKind::Body(id) if id == SE_PALLAS as i32 => "Pallas",
        PointKind::Body(id) if id == SE_JUNO as i32 => "Juno",
        PointKind::Body(id) if id == SE_VESTA as i32 => "Vesta",
        PointKind::Body(id) if id == SE_PHOLUS as i32 => "Pholus",
        PointKind::Body(_) => "Planet",
        PointKind::SouthNode => "South Node",
        PointKind::Asc => "Ascendant",
        PointKind::Mc => "MC",
        PointKind::Dsc => "Descendant",
        PointKind::Ic => "IC",
        PointKind::Fortune => "Lot of Fortune",
        PointKind::Spirit => "Lot of Spirit",
    }
}

#[derive(Debug, Clone, Default)]
struct SkyRequirements {
    body_ids: BTreeSet<i32>,
    needs_houses: bool,
    needs_stars: bool,
    needs_parts: bool,
}

impl SkyRequirements {
    fn collect_from_expr(&mut self, expr: &Expr) {
        match expr {
            Expr::Ident(name) => {
                if let Some(pk) = resolve_point_kind(name) {
                    self.add_point(pk);
                }
            }
            Expr::Member { .. } => {} // resolved from static chart snapshots
            Expr::UnaryOp { expr, .. } => self.collect_from_expr(expr),
            Expr::BinaryOp { left, right, .. } => {
                self.collect_from_expr(left);
                self.collect_from_expr(right);
            }
            Expr::Call { name, args } => {
                let fn_low = name.to_ascii_lowercase();
                match fn_low.as_str() {
                    "house" | "in_house" | "is_day_chart" => {
                        self.needs_houses = true;
                        self.body_ids.insert(SE_SUN as i32);
                    }
                    "moon_phase" => {
                        self.body_ids.insert(SE_SUN as i32);
                        self.body_ids.insert(SE_MOON as i32);
                    }
                    "count_in_sign" | "count_in_element" | "count_retrograde" => {
                        self.body_ids.extend(ALL_BODY_IDS_FOR_AGGREGATES.iter().copied());
                    }
                    "part" => {
                        self.needs_houses = true;
                        self.needs_parts = true;
                        self.body_ids.extend(ALL_BODY_IDS_FOR_AGGREGATES.iter().copied());
                    }
                    "star_conj" => {
                        self.needs_stars = true;
                    }
                    _ => {}
                }
                for a in args {
                    self.collect_from_expr(a);
                }
            }
            Expr::Number(_) | Expr::Str(_) | Expr::Bool(_) => {}
        }
    }

    fn add_point(&mut self, pk: PointKind) {
        match pk {
            PointKind::Body(id) => {
                self.body_ids.insert(id);
            }
            PointKind::SouthNode => {
                self.body_ids.insert(SE_TRUE_NODE as i32);
            }
            PointKind::Asc | PointKind::Mc | PointKind::Dsc | PointKind::Ic => {
                self.needs_houses = true;
            }
            PointKind::Fortune | PointKind::Spirit => {
                self.needs_houses = true;
                self.body_ids.insert(SE_SUN as i32);
                self.body_ids.insert(SE_MOON as i32);
            }
        }
    }

    fn bodies_vec(&self) -> Vec<i32> {
        let mut set = self.body_ids.clone();
        if set.is_empty() {
            set.insert(SE_SUN as i32);
            set.insert(SE_MOON as i32);
        }
        set.into_iter().collect()
    }
}

#[derive(Debug, Clone, Copy, Default)]
struct BodyVecState {
    lon: f64,
    lat: f64,
    dist: f64,
    speed: f64,
    dec: f64,
}

#[derive(Debug, Clone)]
struct SkySnapshot {
    jd_ut: f64,
    hsys: String,
    bodies: BTreeMap<i32, BodyVecState>,
    asc: Option<f64>,
    mc: Option<f64>,
    cusps13: [f64; 13],
    stars_by_name: BTreeMap<String, f64>,
    parts_by_name: BTreeMap<String, f64>,
}

impl SkySnapshot {
    fn compute(
        jd_ut: f64,
        lat: f64,
        lon: f64,
        cfg: &ScriptConfig,
        req: &SkyRequirements,
        static_stars: Option<&BTreeMap<String, f64>>,
    ) -> Self {
        let mut bodies = BTreeMap::new();
        let req_ids = req.bodies_vec();

        if let Some(sc) = cfg.sidereal_config.as_ref() {
            let mut iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
            if let Ok(map) = calculate_planets_sidereal(JulianDate::from_f64(jd_ut), &req_ids, sc) {
                let _guard = ScopedStateGuard::reset_on_drop();
                let mut ecl = [0.0f64; 6];
                let mut eq = [0.0f64; 6];
                let mut serr = [0 as c_char; 256];
                for (id, st) in map {
                    let deg = st.to_degrees();
                    let _ = iflag;
                    iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
                    let dec = unsafe {
                        let rc = swe_calc_ecl_eq_ut(
                            jd_ut,
                            id,
                            iflag,
                            ecl.as_mut_ptr(),
                            eq.as_mut_ptr(),
                            serr.as_mut_ptr(),
                        );
                        if rc >= 0 { eq[1] } else { 0.0 }
                    };
                    bodies.insert(
                        id,
                        BodyVecState {
                            lon: normalize_deg(deg[0]),
                            lat: deg[1],
                            dist: deg[2],
                            speed: deg[3],
                            dec,
                        },
                    );
                }
            }
        } else {
            let _guard = ScopedStateGuard::reset_on_drop();
            let mut iflag = (SEFLG_SWIEPH | SEFLG_SPEED) as i32;
            if let Some(aya) = cfg.sidereal_ayanamsa {
                unsafe {
                    swe_set_sid_mode_if_changed(aya, 0.0, 0.0);
                }
                iflag |= SEFLG_SIDEREAL as i32;
            }
            let mut ecl = [0.0f64; 6];
            let mut eq = [0.0f64; 6];
            let mut serr = [0 as c_char; 256];
            for id in req_ids {
                let rc = unsafe {
                    swe_calc_ecl_eq_ut(
                        jd_ut,
                        id,
                        iflag,
                        ecl.as_mut_ptr(),
                        eq.as_mut_ptr(),
                        serr.as_mut_ptr(),
                    )
                };
                if rc >= 0 {
                    bodies.insert(
                        id,
                        BodyVecState {
                            lon: normalize_deg(ecl[0]),
                            lat: ecl[1],
                            dist: ecl[2],
                            speed: ecl[3],
                            dec: eq[1],
                        },
                    );
                }
            }
        }

        let (asc, mc, cusps13) = if req.needs_houses {
            let hchar = cfg.houses.chars().next().unwrap_or('W') as i32;
            let _guard = ScopedStateGuard::reset_on_drop();
            if let Some(hr) = compute_houses_at(jd_ut, lat, lon, hchar) {
                let ay_offset = if cfg.sidereal_config.is_some() || cfg.sidereal_ayanamsa.is_some() {
                    compute_full_chart_analysis_with_sidereal(
                        jd_ut,
                        lat,
                        lon,
                        &cfg.houses,
                        cfg.sidereal_ayanamsa,
                        cfg.sidereal_config.as_ref(),
                        &[SE_SUN as i32],
                    )
                    .map(|a| (a.asc, a.mc, a.cusps))
                    .ok()
                } else {
                    None
                };
                if let Some((a_sid, m_sid, cusps_vec)) = ay_offset {
                    let mut c13 = [0.0f64; 13];
                    for (idx, v) in cusps_vec.iter().enumerate().take(13) {
                        c13[idx] = *v;
                    }
                    (Some(a_sid), Some(m_sid), c13)
                } else {
                    let mut c13 = [0.0f64; 13];
                    c13.copy_from_slice(&hr.cusps[..13.min(hr.cusps.len())]);
                    (
                        hr.ascmc.first().copied(),
                        hr.ascmc.get(1).copied(),
                        c13,
                    )
                }
            } else {
                (None, None, [0.0f64; 13])
            }
        } else {
            (None, None, [0.0f64; 13])
        };

        let stars_by_name = if let Some(cached) = static_stars {
            cached.clone()
        } else if req.needs_stars {
            compute_star_lon_map(jd_ut, lat, lon, cfg)
        } else {
            BTreeMap::new()
        };

        let parts_by_name = if req.needs_parts {
            compute_parts_lon_map(jd_ut, lat, lon, cfg)
        } else {
            BTreeMap::new()
        };

        Self {
            jd_ut,
            hsys: cfg.houses.clone(),
            bodies,
            asc,
            mc,
            cusps13,
            stars_by_name,
            parts_by_name,
        }
    }

    fn point_state(&self, pk: PointKind) -> Option<BodyVecState> {
        match pk {
            PointKind::Body(id) => self.bodies.get(&id).copied(),
            PointKind::SouthNode => {
                let nn = self.bodies.get(&(SE_TRUE_NODE as i32)).copied()?;
                Some(BodyVecState {
                    lon: normalize_deg(nn.lon + 180.0),
                    lat: -nn.lat,
                    dist: nn.dist,
                    speed: nn.speed,
                    dec: -nn.dec,
                })
            }
            PointKind::Asc => self.asc.map(|l| BodyVecState {
                lon: normalize_deg(l),
                ..Default::default()
            }),
            PointKind::Mc => self.mc.map(|l| BodyVecState {
                lon: normalize_deg(l),
                ..Default::default()
            }),
            PointKind::Dsc => self.asc.map(|l| BodyVecState {
                lon: normalize_deg(l + 180.0),
                ..Default::default()
            }),
            PointKind::Ic => self.mc.map(|l| BodyVecState {
                lon: normalize_deg(l + 180.0),
                ..Default::default()
            }),
            PointKind::Fortune | PointKind::Spirit => {
                let asc = self.asc?;
                let sun = self.bodies.get(&(SE_SUN as i32))?.lon;
                let moon = self.bodies.get(&(SE_MOON as i32))?.lon;
                let is_day = (sun - asc).rem_euclid(360.0) >= 180.0;
                let lot = if matches!(pk, PointKind::Fortune) == is_day {
                    normalize_deg(asc + moon - sun)
                } else {
                    normalize_deg(asc + sun - moon)
                };
                Some(BodyVecState {
                    lon: lot,
                    ..Default::default()
                })
            }
        }
    }

    fn is_day_chart(&self) -> bool {
        if let (Some(asc), Some(sun)) = (self.asc, self.bodies.get(&(SE_SUN as i32))) {
            (sun.lon - asc).rem_euclid(360.0) >= 180.0
        } else {
            true
        }
    }

    fn house_of_lon(&self, target_lon: f64) -> Option<u8> {
        let asc = self.asc?;
        let hc = self.hsys.chars().next().unwrap_or('W');
        Some(house_for_longitude(target_lon, hc, asc, &self.cusps13))
    }
}

fn compute_star_lon_map(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    cfg: &ScriptConfig,
) -> BTreeMap<String, f64> {
    let mut map = BTreeMap::new();
    if let Ok(res) = compute_fixed_stars(
        jd_ut,
        lat,
        lon,
        &cfg.houses,
        cfg.sidereal_ayanamsa,
        cfg.sidereal_config.as_ref(),
        None,
        &[SE_SUN as i32],
        Some("all"),
        Some(1.5),
        Some(false),
        None,
        &[],
    ) {
        for s in res.stars {
            let norm_name = s.name.trim().to_ascii_lowercase();
            map.insert(norm_name, s.lon);
            map.insert(s.id.trim().to_ascii_lowercase(), s.lon);
        }
    }
    map
}

fn compute_parts_lon_map(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    cfg: &ScriptConfig,
) -> BTreeMap<String, f64> {
    let mut map = BTreeMap::new();
    if let Ok(res) = compute_arabic_parts(
        jd_ut,
        lat,
        lon,
        &cfg.houses,
        cfg.sidereal_ayanamsa,
        cfg.sidereal_config.as_ref(),
        None,
        None,
        None,
        false,
        None,
        &[],
    ) {
        for p in res.parts {
            map.insert(p.id.trim().to_ascii_lowercase(), p.lon);
            map.insert(p.name.trim().to_ascii_lowercase(), p.lon);
        }
    }
    map
}

#[derive(Debug, Clone)]
enum Val {
    Num(f64),
    Bool(bool),
    Str(String),
    Point {
        chart: Option<String>,
        kind: PointKind,
        state: BodyVecState,
    },
}

impl Val {
    fn as_f64(&self) -> Result<f64, String> {
        match self {
            Val::Num(n) => Ok(*n),
            Val::Bool(b) => Ok(if *b { 1.0 } else { 0.0 }),
            Val::Point { state, .. } => Ok(state.lon),
            Val::Str(s) => s
                .trim()
                .parse::<f64>()
                .map_err(|_| format!("Expected number, got string '{s}'")),
        }
    }

    fn as_bool(&self) -> Result<bool, String> {
        match self {
            Val::Bool(b) => Ok(*b),
            Val::Num(n) => Ok(*n != 0.0),
            Val::Str(s) => Ok(!s.is_empty()),
            Val::Point { .. } => Ok(true),
        }
    }

    fn as_state(&self) -> Result<(Option<String>, BodyVecState), String> {
        match self {
            Val::Point { chart, state, .. } => Ok((chart.clone(), *state)),
            Val::Num(n) => Ok((
                None,
                BodyVecState {
                    lon: normalize_deg(*n),
                    ..Default::default()
                },
            )),
            other => Err(format!("Expected celestial body/point, got {other:?}")),
        }
    }

    fn to_json(&self) -> serde_json::Value {
        match self {
            Val::Num(n) => {
                if n.is_finite() {
                    serde_json::json!((n * 10_000.0).round() / 10_000.0)
                } else {
                    serde_json::Value::Null
                }
            }
            Val::Bool(b) => serde_json::Value::Bool(*b),
            Val::Str(s) => serde_json::Value::String(s.clone()),
            Val::Point { state, .. } => {
                serde_json::json!((state.lon * 10_000.0).round() / 10_000.0)
            }
        }
    }
}

struct EvalCtx<'a> {
    primary: &'a SkySnapshot,
    charts: &'a BTreeMap<String, SkySnapshot>,
    vars: &'a BTreeMap<String, Val>,
    best_orb_deg: Option<f64>,
}

impl<'a> EvalCtx<'a> {
    fn note_orb(&mut self, orb: f64) {
        if orb.is_finite() {
            self.best_orb_deg = Some(match self.best_orb_deg {
                Some(prev) => prev.min(orb),
                None => orb,
            });
        }
    }

    fn eval(&mut self, expr: &Expr) -> Result<Val, String> {
        match expr {
            Expr::Number(n) => Ok(Val::Num(*n)),
            Expr::Bool(b) => Ok(Val::Bool(*b)),
            Expr::Str(s) => Ok(Val::Str(s.clone())),
            Expr::Ident(name) => {
                let key_low = name.to_ascii_lowercase();
                if let Some(v) = self.vars.get(&key_low) {
                    return Ok(v.clone());
                }
                if let Some(pk) = resolve_point_kind(name) {
                    let st = self.primary.point_state(pk).ok_or_else(|| {
                        format!(
                            "Point '{}' is unavailable (ensure location/houses are set if using angles/lots)",
                            name
                        )
                    })?;
                    return Ok(Val::Point {
                        chart: None,
                        kind: pk,
                        state: st,
                    });
                }
                Ok(Val::Str(name.clone()))
            }
            Expr::Member { chart, field } => {
                let ckey = chart.to_ascii_lowercase();
                let snap = self
                    .charts
                    .get(&ckey)
                    .ok_or_else(|| format!("Unknown chart alias '{chart}'"))?;
                let pk = resolve_point_kind(field)
                    .ok_or_else(|| format!("Unknown body or angle '{field}' on chart '{chart}'"))?;
                let st = snap
                    .point_state(pk)
                    .ok_or_else(|| format!("Point '{field}' unavailable on chart '{chart}'"))?;
                Ok(Val::Point {
                    chart: Some(ckey),
                    kind: pk,
                    state: st,
                })
            }
            Expr::UnaryOp { op, expr } => {
                let v = self.eval(expr)?;
                match op {
                    UnaryOp::Neg => Ok(Val::Num(-v.as_f64()?)),
                    UnaryOp::Not => Ok(Val::Bool(!v.as_bool()?)),
                }
            }
            Expr::BinaryOp { op, left, right } => match op {
                BinOp::And => {
                    if !self.eval(left)?.as_bool()? {
                        return Ok(Val::Bool(false));
                    }
                    Ok(Val::Bool(self.eval(right)?.as_bool()?))
                }
                BinOp::Or => {
                    if self.eval(left)?.as_bool()? {
                        return Ok(Val::Bool(true));
                    }
                    Ok(Val::Bool(self.eval(right)?.as_bool()?))
                }
                BinOp::Eq | BinOp::Ne => {
                    let lv = self.eval(left)?;
                    let rv = self.eval(right)?;
                    let eq = values_equal(&lv, &rv)?;
                    Ok(Val::Bool(if *op == BinOp::Eq { eq } else { !eq }))
                }
                BinOp::Lt | BinOp::Le | BinOp::Gt | BinOp::Ge => {
                    let l = self.eval(left)?.as_f64()?;
                    let r = self.eval(right)?.as_f64()?;
                    Ok(Val::Bool(match op {
                        BinOp::Lt => l < r,
                        BinOp::Le => l <= r,
                        BinOp::Gt => l > r,
                        BinOp::Ge => l >= r,
                        _ => unreachable!(),
                    }))
                }
                BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div => {
                    let l = self.eval(left)?.as_f64()?;
                    let r = self.eval(right)?.as_f64()?;
                    let res = match op {
                        BinOp::Add => l + r,
                        BinOp::Sub => l - r,
                        BinOp::Mul => l * r,
                        BinOp::Div => {
                            if r.abs() < 1e-12 {
                                return Err("Division by zero".to_string());
                            }
                            l / r
                        }
                        _ => unreachable!(),
                    };
                    Ok(Val::Num(res))
                }
            },
            Expr::Call { name, args } => self.eval_call(name, args),
        }
    }

    fn eval_state(&mut self, expr: &Expr) -> Result<BodyVecState, String> {
        Ok(self.eval(expr)?.as_state()?.1)
    }

    fn eval_pair_states(&mut self, a: &Expr, b: &Expr) -> Result<(BodyVecState, BodyVecState), String> {
        Ok((self.eval_state(a)?, self.eval_state(b)?))
    }

    fn eval_str(&mut self, expr: &Expr, err_prefix: &str) -> Result<String, String> {
        match self.eval(expr)? {
            Val::Str(s) => Ok(s),
            other => Err(format!("{err_prefix}, got {other:?}")),
        }
    }

    fn opt_abs_f64(&mut self, arg: Option<&Expr>, default: f64) -> Result<f64, String> {
        match arg {
            Some(expr) => Ok(self.eval(expr)?.as_f64()?.abs()),
            None => Ok(default),
        }
    }

    fn resolve_chart_arg(&mut self, arg: Option<&Expr>, fn_name: &str) -> Result<&'a SkySnapshot, String> {
        let Some(c_arg) = arg else {
            return Ok(self.primary);
        };
        let cname = match c_arg {
            Expr::Ident(s) | Expr::Str(s) => s.to_ascii_lowercase(),
            _ => match self.eval(c_arg)? {
                Val::Str(s) => s.to_ascii_lowercase(),
                _ => return Err(format!("{fn_name}() argument must be a chart alias")),
            },
        };
        self.charts
            .get(&cname)
            .ok_or_else(|| format!("Unknown chart alias '{cname}' in {fn_name}()"))
    }

    fn note_orb_if_within(&mut self, orb: f64, max_orb: f64) -> Val {
        if orb <= max_orb {
            self.note_orb(orb);
        }
        Val::Bool(orb <= max_orb)
    }

    fn eval_call(&mut self, name: &str, args: &[Expr]) -> Result<Val, String> {
        let fn_low = name.to_ascii_lowercase();
        let require_arg = |idx: usize| -> Result<&Expr, String> {
            args.get(idx)
                .ok_or_else(|| format!("{name}() missing required argument #{}", idx + 1))
        };

        match fn_low.as_str() {
            "lon" => Ok(Val::Num(normalize_deg(self.eval_state(require_arg(0)?)?.lon))),
            "lat" => Ok(Val::Num(self.eval_state(require_arg(0)?)?.lat)),
            "speed" => Ok(Val::Num(self.eval_state(require_arg(0)?)?.speed)),
            "decl" => Ok(Val::Num(self.eval_state(require_arg(0)?)?.dec)),
            "dist" => Ok(Val::Num(self.eval_state(require_arg(0)?)?.dist)),
            "sign" => {
                let st = self.eval_state(require_arg(0)?)?;
                let s = Sign::from_index((normalize_deg(st.lon) / 30.0).floor() as usize);
                Ok(Val::Str(sign_name_str(s).to_string()))
            }
            "sign_deg" => Ok(Val::Num(normalize_deg(self.eval_state(require_arg(0)?)?.lon) % 30.0)),
            "element" => {
                let st = self.eval_state(require_arg(0)?)?;
                let s = Sign::from_index((normalize_deg(st.lon) / 30.0).floor() as usize);
                Ok(Val::Str(element_str(s.element()).to_string()))
            }
            "modality" => {
                let st = self.eval_state(require_arg(0)?)?;
                let s = Sign::from_index((normalize_deg(st.lon) / 30.0).floor() as usize);
                Ok(Val::Str(quality_str(s.quality()).to_string()))
            }
            "decan" => {
                let st = self.eval_state(require_arg(0)?)?;
                let d = ((normalize_deg(st.lon) % 30.0) / 10.0).floor() as u8 + 1;
                Ok(Val::Num(d.clamp(1, 3) as f64))
            }
            "house" => {
                let st = self.eval_state(require_arg(0)?)?;
                let target_snap = self.resolve_chart_arg(args.get(1), "house")?;
                let h = target_snap
                    .house_of_lon(st.lon)
                    .ok_or_else(|| "House cusps unavailable for chart".to_string())?;
                Ok(Val::Num(h as f64))
            }
            "retrograde" | "rx" => Ok(Val::Bool(self.eval_state(require_arg(0)?)?.speed < 0.0)),
            "direct" => Ok(Val::Bool(self.eval_state(require_arg(0)?)?.speed > 0.0)),
            "stationary" => {
                let st = self.eval_state(require_arg(0)?)?;
                let thr = self.opt_abs_f64(args.get(1), 0.05)?;
                Ok(Val::Bool(st.speed.abs() <= thr))
            }
            "oob" => Ok(Val::Bool(self.eval_state(require_arg(0)?)?.dec.abs() > 23.4393)),
            "dignity" => {
                let val = self.eval(require_arg(0)?)?;
                let (_, st) = val.as_state()?;
                let pk = match val {
                    Val::Point { kind, .. } => kind,
                    _ => return Err("dignity() requires a celestial body".to_string()),
                };
                let sign = Sign::from_index((normalize_deg(st.lon) / 30.0).floor() as usize);
                Ok(Val::Str(traditional_dignity_str(pk, sign).to_string()))
            }
            "in_sign" => {
                let st = self.eval_state(require_arg(0)?)?;
                let target = self.eval_str(require_arg(1)?, "in_sign() expects sign name")?;
                let target_sign = parse_sign_loose(&target)
                    .ok_or_else(|| format!("Unknown zodiac sign '{target}'"))?;
                let actual = Sign::from_index((normalize_deg(st.lon) / 30.0).floor() as usize);
                Ok(Val::Bool(actual == target_sign))
            }
            "in_element" => {
                let st = self.eval_state(require_arg(0)?)?;
                let target = self.eval_str(require_arg(1)?, "in_element() expects element name")?;
                let actual = Sign::from_index((normalize_deg(st.lon) / 30.0).floor() as usize)
                    .element();
                let tgt_elem = parse_element_loose(&target)
                    .ok_or_else(|| format!("Unknown element '{target}' (Fire/Earth/Air/Water)"))?;
                Ok(Val::Bool(actual == tgt_elem))
            }
            "in_house" => {
                let st = self.eval_state(require_arg(0)?)?;
                let h_req = self.eval(require_arg(1)?)?.as_f64()?.round() as u8;
                let target_snap = self.resolve_chart_arg(args.get(2), "in_house")?;
                let actual = target_snap
                    .house_of_lon(st.lon)
                    .ok_or_else(|| "House cusps unavailable for chart".to_string())?;
                Ok(Val::Bool(actual == h_req))
            }
            "between_deg" => {
                let st = self.eval_state(require_arg(0)?)?;
                let lo = normalize_deg(self.eval(require_arg(1)?)?.as_f64()?);
                let hi = normalize_deg(self.eval(require_arg(2)?)?.as_f64()?);
                let l = normalize_deg(st.lon);
                let ok = if lo <= hi {
                    l >= lo && l <= hi
                } else {
                    l >= lo || l <= hi
                };
                Ok(Val::Bool(ok))
            }
            "sep" => {
                let (a, b) = self.eval_pair_states(require_arg(0)?, require_arg(1)?)?;
                let d = shortest_arc(a.lon, b.lon);
                self.note_orb(d);
                Ok(Val::Num(d))
            }
            "diff" | "phase" => {
                let (a, b) = self.eval_pair_states(require_arg(0)?, require_arg(1)?)?;
                Ok(Val::Num(normalize_deg(a.lon - b.lon)))
            }
            "orb" => {
                let (a, b) = self.eval_pair_states(require_arg(0)?, require_arg(1)?)?;
                let ang_val = self.eval(require_arg(2)?)?;
                let target_ang = parse_aspect_angle_val(&ang_val)?;
                let orb = (shortest_arc(a.lon, b.lon) - target_ang).abs();
                self.note_orb(orb);
                Ok(Val::Num(orb))
            }
            "aspect" => {
                let (a, b) = self.eval_pair_states(require_arg(0)?, require_arg(1)?)?;
                let ang_val = self.eval(require_arg(2)?)?;
                let target_ang = parse_aspect_angle_val(&ang_val)?;
                let max_orb = self.opt_abs_f64(args.get(3), 3.0)?;
                let orb = (shortest_arc(a.lon, b.lon) - target_ang).abs();
                Ok(self.note_orb_if_within(orb, max_orb))
            }
            "applying" => {
                let (a, b) = self.eval_pair_states(require_arg(0)?, require_arg(1)?)?;
                let ang_val = self.eval(require_arg(2)?)?;
                let target_ang = parse_aspect_angle_val(&ang_val)?;
                let orb_now = (shortest_arc(a.lon, b.lon) - target_ang).abs();
                let dt = 0.01;
                let a_next = normalize_deg(a.lon + a.speed * dt);
                let b_next = normalize_deg(b.lon + b.speed * dt);
                let orb_next = (shortest_arc(a_next, b_next) - target_ang).abs();
                Ok(Val::Bool(orb_next < orb_now))
            }
            "midpoint" => {
                let (a, b) = self.eval_pair_states(require_arg(0)?, require_arg(1)?)?;
                let mut diff = normalize_deg(b.lon - a.lon);
                if diff > 180.0 {
                    diff -= 360.0;
                }
                Ok(Val::Num(normalize_deg(a.lon + 0.5 * diff)))
            }
            "parallel" => {
                let (a, b) = self.eval_pair_states(require_arg(0)?, require_arg(1)?)?;
                let max_orb = self.opt_abs_f64(args.get(2), 1.0)?;
                Ok(self.note_orb_if_within((a.dec - b.dec).abs(), max_orb))
            }
            "contraparallel" => {
                let (a, b) = self.eval_pair_states(require_arg(0)?, require_arg(1)?)?;
                let max_orb = self.opt_abs_f64(args.get(2), 1.0)?;
                Ok(self.note_orb_if_within((a.dec + b.dec).abs(), max_orb))
            }
            "moon_phase" => {
                let sun = self
                    .primary
                    .bodies
                    .get(&(SE_SUN as i32))
                    .ok_or("Sun position missing for moon_phase()")?;
                let moon = self
                    .primary
                    .bodies
                    .get(&(SE_MOON as i32))
                    .ok_or("Moon position missing for moon_phase()")?;
                let target_str = self.eval_str(require_arg(0)?, "moon_phase() expects phase name string")?;
                let max_orb = self.opt_abs_f64(args.get(1), 6.0)?;
                let phase_ang = normalize_deg(moon.lon - sun.lon);
                let norm = target_str.trim().to_ascii_lowercase().replace(['_', '-'], " ");
                let orb = match norm.as_str() {
                    "new" | "new moon" => shortest_arc(phase_ang, 0.0),
                    "waxing crescent" => shortest_arc(phase_ang, 45.0),
                    "first quarter" => shortest_arc(phase_ang, 90.0),
                    "waxing gibbous" => shortest_arc(phase_ang, 135.0),
                    "full" | "full moon" => shortest_arc(phase_ang, 180.0),
                    "waning gibbous" => shortest_arc(phase_ang, 225.0),
                    "last quarter" | "third quarter" => shortest_arc(phase_ang, 270.0),
                    "waning crescent" => shortest_arc(phase_ang, 315.0),
                    "quarter" => shortest_arc(phase_ang, 90.0).min(shortest_arc(phase_ang, 270.0)),
                    other => {
                        return Err(format!(
                            "Unknown moon phase '{other}'. Try 'New Moon', 'Full Moon', 'First Quarter', 'Last Quarter'."
                        ))
                    }
                };
                Ok(self.note_orb_if_within(orb, max_orb))
            }
            "is_day_chart" => Ok(Val::Bool(
                self.resolve_chart_arg(args.first(), "is_day_chart")?.is_day_chart(),
            )),
            "part" => {
                let p_name = match self.eval(require_arg(0)?)? {
                    Val::Str(s) => s.trim().to_ascii_lowercase(),
                    Val::Point { kind, .. } => point_kind_display_name(kind).to_ascii_lowercase(),
                    other => return Err(format!("part() expects part name, got {other:?}")),
                };
                if p_name == "fortune" || p_name == "lot of fortune" {
                    let st = self
                        .primary
                        .point_state(PointKind::Fortune)
                        .ok_or("Fortune requires houses/Sun/Moon")?;
                    return Ok(Val::Num(st.lon));
                }
                if p_name == "spirit" || p_name == "lot of spirit" {
                    let st = self
                        .primary
                        .point_state(PointKind::Spirit)
                        .ok_or("Spirit requires houses/Sun/Moon")?;
                    return Ok(Val::Num(st.lon));
                }
                if let Some(lon) = self.primary.parts_by_name.get(&p_name) {
                    return Ok(Val::Num(*lon));
                }
                if let Some((_, lon)) = self
                    .primary
                    .parts_by_name
                    .iter()
                    .find(|(k, _)| k.contains(&p_name))
                {
                    return Ok(Val::Num(*lon));
                }
                Err(format!("Arabic Part '{p_name}' not found"))
            }
            "star_conj" => {
                let b_state = self.eval_state(require_arg(0)?)?;
                let star_query = self
                    .eval_str(require_arg(1)?, "star_conj() expects star name string")?
                    .trim()
                    .to_ascii_lowercase();
                let max_orb = self.opt_abs_f64(args.get(2), 1.5)?;
                let star_lon = self
                    .primary
                    .stars_by_name
                    .get(&star_query)
                    .copied()
                    .or_else(|| {
                        self.primary
                            .stars_by_name
                            .iter()
                            .find(|(k, _)| k.contains(&star_query))
                            .map(|(_, v)| *v)
                    })
                    .ok_or_else(|| format!("Fixed star '{star_query}' not found in catalog"))?;
                let orb = shortest_arc(b_state.lon, star_lon);
                Ok(self.note_orb_if_within(orb, max_orb))
            }
            "count_in_sign" => {
                let target = self.eval_str(require_arg(0)?, "count_in_sign() expects sign name")?;
                let tgt = parse_sign_loose(&target)
                    .ok_or_else(|| format!("Unknown zodiac sign '{target}'"))?;
                let count = ALL_BODY_IDS_FOR_AGGREGATES
                    .iter()
                    .filter(|id| {
                        self.primary.bodies.get(id).is_some_and(|st| {
                            Sign::from_index((normalize_deg(st.lon) / 30.0).floor() as usize) == tgt
                        })
                    })
                    .count();
                Ok(Val::Num(count as f64))
            }
            "count_in_element" => {
                let target = self.eval_str(require_arg(0)?, "count_in_element() expects element name")?;
                let tgt = parse_element_loose(&target)
                    .ok_or_else(|| format!("Unknown element '{target}'"))?;
                let count = ALL_BODY_IDS_FOR_AGGREGATES
                    .iter()
                    .filter(|id| {
                        self.primary.bodies.get(id).is_some_and(|st| {
                            Sign::from_index((normalize_deg(st.lon) / 30.0).floor() as usize)
                                .element()
                                == tgt
                        })
                    })
                    .count();
                Ok(Val::Num(count as f64))
            }
            "count_retrograde" => {
                let count = ALL_BODY_IDS_FOR_AGGREGATES
                    .iter()
                    .filter(|id| {
                        self.primary
                            .bodies
                            .get(id)
                            .is_some_and(|st| st.speed < 0.0)
                    })
                    .count();
                Ok(Val::Num(count as f64))
            }
            "abs" => Ok(Val::Num(self.eval(require_arg(0)?)?.as_f64()?.abs())),
            "min" => {
                let a = self.eval(require_arg(0)?)?.as_f64()?;
                let b = self.eval(require_arg(1)?)?.as_f64()?;
                Ok(Val::Num(a.min(b)))
            }
            "max" => {
                let a = self.eval(require_arg(0)?)?.as_f64()?;
                let b = self.eval(require_arg(1)?)?.as_f64()?;
                Ok(Val::Num(a.max(b)))
            }
            "round" => {
                let a = self.eval(require_arg(0)?)?.as_f64()?;
                let dec = if let Some(d_arg) = args.get(1) {
                    self.eval(d_arg)?.as_f64()?.clamp(0.0, 6.0) as i32
                } else {
                    0
                };
                let factor = 10f64.powi(dec);
                Ok(Val::Num((a * factor).round() / factor))
            }
            other => Err(format!("Unknown built-in function '{other}()'")),
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Helpers (Strings, Dates, Zodiac, Angles)
// ─────────────────────────────────────────────────────────────────────────────

fn shortest_arc(a: f64, b: f64) -> f64 {
    let mut d = (normalize_deg(a) - normalize_deg(b)).abs();
    if d > 180.0 {
        d = 360.0 - d;
    }
    d
}

fn values_equal(l: &Val, r: &Val) -> Result<bool, String> {
    match (l, r) {
        (Val::Str(a), Val::Str(b)) => Ok(a.trim().eq_ignore_ascii_case(b.trim())),
        (Val::Bool(a), Val::Bool(b)) => Ok(a == b),
        (Val::Num(a), Val::Num(b)) => Ok((a - b).abs() < 1e-6),
        (Val::Point { state, .. }, Val::Num(n)) | (Val::Num(n), Val::Point { state, .. }) => {
            Ok((state.lon - n).abs() < 1e-6)
        }
        _ => Ok(false),
    }
}

fn parse_aspect_angle_val(v: &Val) -> Result<f64, String> {
    match v {
        Val::Num(n) => Ok(n.abs().rem_euclid(360.0)),
        Val::Str(s) => match s.trim().to_ascii_lowercase().replace(['_', '-', ' '], "").as_str() {
            "conjunction" | "conj" => Ok(0.0),
            "semisextile" => Ok(30.0),
            "semisquare" | "octile" => Ok(45.0),
            "sextile" | "sext" => Ok(60.0),
            "quintile" => Ok(72.0),
            "square" | "sq" => Ok(90.0),
            "trine" | "tri" => Ok(120.0),
            "sesquiquadrate" | "trioctile" | "sesquare" => Ok(135.0),
            "biquintile" => Ok(144.0),
            "quincunx" | "inconjunct" => Ok(150.0),
            "opposition" | "opp" => Ok(180.0),
            other => other
                .parse::<f64>()
                .map_err(|_| format!("Unknown aspect '{s}'")),
        },
        other => Err(format!("aspect angle must be number or name, got {other:?}")),
    }
}

fn sign_name_str(s: Sign) -> &'static str {
    match s {
        Sign::Aries => "Aries",
        Sign::Taurus => "Taurus",
        Sign::Gemini => "Gemini",
        Sign::Cancer => "Cancer",
        Sign::Leo => "Leo",
        Sign::Virgo => "Virgo",
        Sign::Libra => "Libra",
        Sign::Scorpio => "Scorpio",
        Sign::Sagittarius => "Sagittarius",
        Sign::Capricorn => "Capricorn",
        Sign::Aquarius => "Aquarius",
        Sign::Pisces => "Pisces",
    }
}

fn element_str(e: Element) -> &'static str {
    match e {
        Element::Fire => "Fire",
        Element::Earth => "Earth",
        Element::Air => "Air",
        Element::Water => "Water",
    }
}

fn quality_str(q: Quality) -> &'static str {
    match q {
        Quality::Cardinal => "Cardinal",
        Quality::Fixed => "Fixed",
        Quality::Mutable => "Mutable",
    }
}

fn parse_sign_loose(s: &str) -> Option<Sign> {
    match s.trim().to_ascii_lowercase().as_str() {
        "ari" | "aries" => Some(Sign::Aries),
        "tau" | "taurus" => Some(Sign::Taurus),
        "gem" | "gemini" => Some(Sign::Gemini),
        "can" | "cancer" => Some(Sign::Cancer),
        "leo" => Some(Sign::Leo),
        "vir" | "virgo" => Some(Sign::Virgo),
        "lib" | "libra" => Some(Sign::Libra),
        "sco" | "scorpio" | "scorpius" => Some(Sign::Scorpio),
        "sag" | "sagittarius" => Some(Sign::Sagittarius),
        "cap" | "capricorn" | "capricornus" => Some(Sign::Capricorn),
        "aqu" | "aquarius" => Some(Sign::Aquarius),
        "pis" | "pisces" => Some(Sign::Pisces),
        _ => None,
    }
}

fn parse_element_loose(s: &str) -> Option<Element> {
    match s.trim().to_ascii_lowercase().as_str() {
        "fire" => Some(Element::Fire),
        "earth" => Some(Element::Earth),
        "air" => Some(Element::Air),
        "water" => Some(Element::Water),
        _ => None,
    }
}

fn traditional_dignity_str(pk: PointKind, sign: Sign) -> &'static str {
    let PointKind::Body(id) = pk else {
        return "Peregrine";
    };
    let rows: &[(i32, &[Sign], Sign, &[Sign], Sign)] = &[
        (SE_SUN as i32, &[Sign::Leo], Sign::Aries, &[Sign::Aquarius], Sign::Libra),
        (SE_MOON as i32, &[Sign::Cancer], Sign::Taurus, &[Sign::Capricorn], Sign::Scorpio),
        (SE_MERCURY as i32, &[Sign::Gemini, Sign::Virgo], Sign::Virgo, &[Sign::Sagittarius, Sign::Pisces], Sign::Pisces),
        (SE_VENUS as i32, &[Sign::Taurus, Sign::Libra], Sign::Pisces, &[Sign::Scorpio, Sign::Aries], Sign::Virgo),
        (SE_MARS as i32, &[Sign::Aries, Sign::Scorpio], Sign::Capricorn, &[Sign::Libra, Sign::Taurus], Sign::Cancer),
        (SE_JUPITER as i32, &[Sign::Sagittarius, Sign::Pisces], Sign::Cancer, &[Sign::Gemini, Sign::Virgo], Sign::Capricorn),
        (SE_SATURN as i32, &[Sign::Capricorn, Sign::Aquarius], Sign::Libra, &[Sign::Cancer, Sign::Leo], Sign::Aries),
    ];
    for &(body, dom, ex, det, fall) in rows {
        if id == body {
            let is_dom = dom.contains(&sign);
            let is_ex = sign == ex;
            let is_det = det.contains(&sign);
            let is_fall = sign == fall;
            if is_dom && is_ex {
                return "Domicile & Exaltation";
            }
            if is_det && is_fall {
                return "Detriment & Fall";
            }
            if is_dom {
                return "Domicile";
            }
            if is_ex {
                return "Exaltation";
            }
            if is_det {
                return "Detriment";
            }
            if is_fall {
                return "Fall";
            }
            break;
        }
    }
    "Peregrine"
}

fn resolve_date_spec(spec: &DateSpec, is_end_bound: bool) -> Result<(f64, String), String> {
    match spec {
        DateSpec::Jd(jd) => Ok((*jd, format_deep_time_jd(*jd).display_utc)),
        DateSpec::Now => {
            let now = Utc::now();
            let hf = now.hour() as f64 + now.minute() as f64 / 60.0 + now.second() as f64 / 3600.0;
            let jd = unsafe {
                swe_julday(
                    now.year(),
                    now.month() as i32,
                    now.day() as i32,
                    hf,
                    SE_GREG_CAL as i32,
                )
            };
            Ok((jd, format_deep_time_jd(jd).display_utc))
        }
        DateSpec::Year(y) => {
            let (m, d, h) = if is_end_bound { (12, 31, 23.999) } else { (1, 1, 0.0) };
            let jd = unsafe { swe_julday(*y, m, d, h, SE_GREG_CAL as i32) };
            Ok((jd, format_deep_time_jd(jd).display_utc))
        }
        DateSpec::Calendar(raw) => {
            let clean = raw.trim();
            let up = clean.to_ascii_uppercase();
            if let Some(bce_str) = up.strip_suffix("BCE") {
                let y_bce: i32 = bce_str
                    .trim()
                    .parse()
                    .map_err(|_| format!("Invalid BCE year '{clean}'"))?;
                let astro_year = 1 - y_bce;
                let (m, d, h) = if is_end_bound { (12, 31, 23.999) } else { (1, 1, 0.0) };
                let jd = unsafe { swe_julday(astro_year, m, d, h, SE_GREG_CAL as i32) };
                return Ok((jd, format_deep_time_jd(jd).display_utc));
            }
            if let Ok(yr) = clean.parse::<i32>() {
                let (m, d, h) = if is_end_bound { (12, 31, 23.999) } else { (1, 1, 0.0) };
                let jd = unsafe { swe_julday(yr, m, d, h, SE_GREG_CAL as i32) };
                return Ok((jd, format_deep_time_jd(jd).display_utc));
            }
            let norm = clean.replace('T', " ").trim_end_matches(['Z', 'z']).to_string();
            let mut parts = norm.split_whitespace();
            let date_part = parts
                .next()
                .ok_or_else(|| format!("Invalid date '{raw}'"))?;
            let time_part = parts.next();

            let (y, m, d) = parse_ymd_str(date_part)?;
            let (hh, mm, ss) = if let Some(tp) = time_part {
                let t = NaiveTime::parse_from_str(tp, "%H:%M:%S")
                    .or_else(|_| NaiveTime::parse_from_str(tp, "%H:%M"))
                    .map_err(|_| format!("Invalid time component '{tp}' in '{raw}'"))?;
                (t.hour(), t.minute(), t.second())
            } else if is_end_bound {
                (23, 59, 59)
            } else {
                (0, 0, 0)
            };
            let _ = NaiveDate::from_ymd_opt(y, m, d);
            let h_f = hh as f64 + mm as f64 / 60.0 + ss as f64 / 3600.0;
            let jd = unsafe { swe_julday(y, m as i32, d as i32, h_f, SE_GREG_CAL as i32) };
            Ok((jd, format_deep_time_jd(jd).display_utc))
        }
    }
}

fn parse_ymd_str(s: &str) -> Result<(i32, u32, u32), String> {
    let neg = s.starts_with('-');
    let body = s.strip_prefix('-').unwrap_or(s);
    let segs: Vec<&str> = body.split('-').collect();
    if segs.len() != 3 {
        return Err(format!("Expected YYYY-MM-DD date format, got '{s}'"));
    }
    let y_abs: i32 = segs[0]
        .parse()
        .map_err(|_| format!("Invalid year in '{s}'"))?;
    let m: u32 = segs[1]
        .parse()
        .map_err(|_| format!("Invalid month in '{s}'"))?;
    let d: u32 = segs[2]
        .parse()
        .map_err(|_| format!("Invalid day in '{s}'"))?;
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return Err(format!("Month/day out of range in '{s}'"));
    }
    Ok((if neg { -y_abs } else { y_abs }, m, d))
}

use chrono::Timelike;

fn resolve_location(spec: &LocationSpec) -> Result<(String, f64, f64), String> {
    match spec {
        LocationSpec::Coords(lat, lon) => {
            if !(-90.0..=90.0).contains(lat) || !(-180.0..=180.0).contains(lon) {
                return Err(format!("Invalid coordinates ({lat}, {lon})"));
            }
            Ok((format!("{lat:.4}, {lon:.4}"), *lat, *lon))
        }
        LocationSpec::City(q) => {
            let hits = search_cities(q, 1);
            let c = hits
                .into_iter()
                .next()
                .ok_or_else(|| format!("City '{q}' not found in bundled gazetteer"))?;
            let label = if c.admin1.is_empty() {
                format!("{}, {}", c.name, c.country)
            } else {
                format!("{}, {}, {}", c.name, c.admin1, c.country)
            };
            Ok((label, c.lat, c.lon))
        }
    }
}

fn apply_config_pair(cfg: &mut ScriptConfig, key: &str, val: ConfigValue) -> Result<(), String> {
    match key.trim().to_ascii_lowercase().as_str() {
        "zodiac" => {
            let s = match val {
                ConfigValue::Str(s) => s,
                _ => return Err("CONFIG zodiac expects a string".to_string()),
            };
            let low = s.trim().to_ascii_lowercase();
            if low == "tropical" || low.is_empty() {
                cfg.zodiac = "tropical".to_string();
                cfg.sidereal_ayanamsa = None;
                cfg.sidereal_config = None;
            } else {
                let spec = low.strip_prefix("sidereal:").unwrap_or(&low);
                if let Some(aya) = Ayanamsa::all().iter().copied().find(|a| {
                    a.label()
                        .to_ascii_lowercase()
                        .replace([' ', '-', '/'], "")
                        .contains(&spec.replace([' ', '-', '_'], ""))
                }) {
                    cfg.zodiac = format!("sidereal:{}", spec);
                    cfg.sidereal_ayanamsa = Some(aya.code());
                    cfg.sidereal_config = SiderealConfig::from_short_spec(spec).ok();
                } else {
                    let sc = SiderealConfig::from_short_spec(spec)
                        .map_err(|e| format!("Invalid sidereal zodiac '{s}': {e}"))?;
                    cfg.zodiac = format!("sidereal:{spec}");
                    cfg.sidereal_ayanamsa = None;
                    cfg.sidereal_config = Some(sc);
                }
            }
        }
        "houses" | "house_system" | "hsys" => {
            let s = match val {
                ConfigValue::Str(s) => s,
                _ => return Err("CONFIG houses expects a string code (W, P, K, E, ...)".to_string()),
            };
            cfg.houses = s.trim().to_ascii_uppercase();
            if cfg.houses.is_empty() {
                cfg.houses = "W".to_string();
            }
        }
        "location" | "loc" => match val {
            ConfigValue::Coords(lat, lon) => {
                let (lbl, la, lo) = resolve_location(&LocationSpec::Coords(lat, lon))?;
                cfg.location_name = lbl;
                cfg.lat = la;
                cfg.lon = lo;
            }
            ConfigValue::Str(city) => {
                let (lbl, la, lo) = resolve_location(&LocationSpec::City(city))?;
                cfg.location_name = lbl;
                cfg.lat = la;
                cfg.lon = lo;
            }
            _ => return Err("CONFIG location expects city name or (lat, lon)".to_string()),
        },
        "max_steps" => match val {
            ConfigValue::Num(n) => {
                cfg.max_steps = (n.round() as usize).clamp(1, HARD_MAX_STEPS);
            }
            _ => return Err("CONFIG max_steps expects an integer".to_string()),
        },
        "max_hits" => match val {
            ConfigValue::Num(n) => {
                cfg.max_hits = (n.round() as usize).clamp(1, HARD_MAX_HITS);
            }
            _ => return Err("CONFIG max_hits expects an integer".to_string()),
        },
        other => {
            return Err(format!(
                "Unknown CONFIG key '{other}'. Supported: zodiac, houses, location, max_steps, max_hits"
            ))
        }
    }
    Ok(())
}

// ─────────────────────────────────────────────────────────────────────────────
// Validation, Execution, Autocomplete, Language Guide & CSV
// ─────────────────────────────────────────────────────────────────────────────

pub fn validate_script(src: &str) -> ScriptValidationReport {
    let tokens = match tokenize(src) {
        Ok(t) => t,
        Err(diag) => {
            return ScriptValidationReport {
                valid: false,
                diagnostics: vec![diag],
                referenced_bodies: Vec::new(),
                estimated_steps: 0,
            }
        }
    };

    let stmts = match Parser::new(tokens).parse_program() {
        Ok(s) => s,
        Err(diag) => {
            return ScriptValidationReport {
                valid: false,
                diagnostics: vec![diag],
                referenced_bodies: Vec::new(),
                estimated_steps: 0,
            }
        }
    };

    let mut cfg = ScriptConfig::default();
    let mut diagnostics = Vec::new();
    let mut req = SkyRequirements::default();
    let mut estimated_steps = 0usize;
    let mut chart_aliases = BTreeSet::new();

    for st in &stmts {
        match st {
            Statement::Config(pairs) => {
                for (k, v) in pairs {
                    if let Err(msg) = apply_config_pair(&mut cfg, k, v.clone()) {
                        diagnostics.push(ScriptDiagnostic {
                            line: 1,
                            column: 1,
                            severity: "error".to_string(),
                            message: msg,
                        });
                    }
                }
            }
            Statement::Chart { alias, source } => {
                chart_aliases.insert(alias.to_ascii_lowercase());
                if let ChartSourceSpec::DateAt { date, .. } = source {
                    if let Err(msg) = resolve_date_spec(date, false) {
                        diagnostics.push(ScriptDiagnostic {
                            line: 1,
                            column: 1,
                            severity: "error".to_string(),
                            message: msg,
                        });
                    }
                }
            }
            Statement::Let { expr, .. } => {
                req.collect_from_expr(expr);
            }
            Statement::Scan {
                from,
                to,
                step_days,
                where_expr,
                select_cols,
                ..
            }
            | Statement::CompareAcross {
                from,
                to,
                step_days,
                where_expr,
                select_cols,
                ..
            } => {
                req.collect_from_expr(where_expr);
                for (_, e) in select_cols {
                    req.collect_from_expr(e);
                }
                match (resolve_date_spec(from, false), resolve_date_spec(to, true)) {
                    (Ok((j0, _)), Ok((j1, _))) => {
                        if j1 < j0 {
                            diagnostics.push(ScriptDiagnostic {
                                line: 1,
                                column: 1,
                                severity: "error".to_string(),
                                message: "TO date must be on or after FROM date".to_string(),
                            });
                        } else {
                            match checked_step_count(j0, j1, *step_days, cfg.max_steps, "Estimated") {
                                Ok(steps) => estimated_steps = estimated_steps.saturating_add(steps),
                                Err(message) => diagnostics.push(ScriptDiagnostic {
                                    line: 1,
                                    column: 1,
                                    severity: "error".to_string(),
                                    message,
                                }),
                            }
                        }
                    }
                    (Err(e), _) | (_, Err(e)) => diagnostics.push(ScriptDiagnostic {
                        line: 1,
                        column: 1,
                        severity: "error".to_string(),
                        message: e,
                    }),
                }
                if let Statement::CompareAcross { chart, .. } = st {
                    if !chart_aliases.contains(&chart.to_ascii_lowercase()) {
                        diagnostics.push(ScriptDiagnostic {
                            line: 1,
                            column: 1,
                            severity: "error".to_string(),
                            message: format!("CHART '{chart}' must be declared before COMPARE {chart} ACROSS"),
                        });
                    }
                }
            }
            Statement::Sample {
                from,
                to,
                step_days,
                where_expr,
                select_cols,
                ..
            } => {
                if let Some(we) = where_expr {
                    req.collect_from_expr(we);
                }
                for (_, e) in select_cols {
                    req.collect_from_expr(e);
                }
                if let (Ok((j0, _)), Ok((j1, _))) =
                    (resolve_date_spec(from, false), resolve_date_spec(to, true))
                    && j1 >= j0
                {
                    match checked_step_count(j0, j1, *step_days, cfg.max_steps, "SAMPLE") {
                        Ok(steps) => estimated_steps = estimated_steps.saturating_add(steps),
                        Err(message) => diagnostics.push(ScriptDiagnostic {
                            line: 1,
                            column: 1,
                            severity: "error".to_string(),
                            message,
                        }),
                    }
                }
            }
            Statement::ComparePairwise {
                charts,
                where_expr,
                select_cols,
            } => {
                if let Some(we) = where_expr {
                    req.collect_from_expr(we);
                }
                for (_, e) in select_cols {
                    req.collect_from_expr(e);
                }
                for c in charts {
                    if !chart_aliases.contains(&c.to_ascii_lowercase()) {
                        diagnostics.push(ScriptDiagnostic {
                            line: 1,
                            column: 1,
                            severity: "error".to_string(),
                            message: format!("CHART '{c}' must be declared before COMPARE"),
                        });
                    }
                }
            }
            Statement::Title(_) | Statement::Intent { .. } => {}
        }
    }

    let valid = diagnostics.iter().all(|d| d.severity != "error");
    let referenced_bodies = req
        .body_ids
        .iter()
        .map(|&id| crate::bodies::body_name(id))
        .collect();

    ScriptValidationReport {
        valid,
        diagnostics,
        referenced_bodies,
        estimated_steps,
    }
}

pub fn execute_script(
    src: &str,
    max_steps_override: Option<usize>,
    max_hits_override: Option<usize>,
) -> Result<ScriptExecutionResult, String> {
    execute_script_with_hooks(src, max_steps_override, max_hits_override, &ScriptHooks::default())
}

pub fn execute_script_with_hooks(
    src: &str,
    max_steps_override: Option<usize>,
    max_hits_override: Option<usize>,
    hooks: &ScriptHooks<'_>,
) -> Result<ScriptExecutionResult, String> {
    let t0 = Instant::now();
    let tokens = tokenize(src).map_err(|d| format!("Line {}:{}: {}", d.line, d.column, d.message))?;
    let stmts = Parser::new(tokens)
        .parse_program()
        .map_err(|d| format!("Line {}:{}: {}", d.line, d.column, d.message))?;

    let mut title = "Custom PARABOLA Calculation".to_string();
    let mut cfg = ScriptConfig::default();
    if let Some(ms) = max_steps_override {
        cfg.max_steps = ms.clamp(1, HARD_MAX_STEPS);
    }
    if let Some(mh) = max_hits_override {
        cfg.max_hits = mh.clamp(1, HARD_MAX_HITS);
    }

    // Collect full requirements across script so declared CHARTs compute every needed body & angle upfront
    let mut global_req = SkyRequirements {
        needs_houses: true,
        ..Default::default()
    };
    global_req
        .body_ids
        .extend(ALL_BODY_IDS_FOR_AGGREGATES.iter().copied());
    for st in &stmts {
        match st {
            Statement::Let { expr, .. } => global_req.collect_from_expr(expr),
            Statement::Scan {
                where_expr,
                select_cols,
                ..
            }
            | Statement::CompareAcross {
                where_expr,
                select_cols,
                ..
            } => {
                global_req.collect_from_expr(where_expr);
                for (_, e) in select_cols {
                    global_req.collect_from_expr(e);
                }
            }
            Statement::Sample {
                where_expr,
                select_cols,
                ..
            }
            | Statement::ComparePairwise {
                where_expr,
                select_cols,
                ..
            } => {
                if let Some(w) = where_expr {
                    global_req.collect_from_expr(w);
                }
                for (_, e) in select_cols {
                    global_req.collect_from_expr(e);
                }
            }
            _ => {}
        }
    }

    let mut chart_snapshots: BTreeMap<String, SkySnapshot> = BTreeMap::new();
    let mut chart_summaries: Vec<ScriptChartSummary> = Vec::new();
    let mut vars: BTreeMap<String, Val> = BTreeMap::new();
    let mut sections: Vec<ScriptOutputSection> = Vec::new();
    let mut warnings: Vec<String> = Vec::new();
    let mut total_steps = 0usize;
    let mut total_hits = 0usize;

    for st in stmts {
        match st {
            Statement::Title(t) => {
                let clean = t.trim();
                if !clean.is_empty() {
                    title = clean.to_string();
                }
            }
            Statement::Config(pairs) => {
                for (k, v) in pairs {
                    apply_config_pair(&mut cfg, &k, v)?;
                }
                if let Some(ms) = max_steps_override {
                    cfg.max_steps = ms.clamp(1, HARD_MAX_STEPS);
                }
                if let Some(mh) = max_hits_override {
                    cfg.max_hits = mh.clamp(1, HARD_MAX_HITS);
                }
            }
            Statement::Chart { alias, source } => {
                let a_low = alias.to_ascii_lowercase();
                let (src_lbl, jd, lat, lon, loc_lbl, snap_cfg) = match source {
                    ChartSourceSpec::CaseChart { case_id, chart_id } => {
                        let resolver = hooks.case_chart_resolver.ok_or_else(|| {
                            "CASE chart references require an active PARABOLA Vault context".to_string()
                        })?;
                        let res = resolver(&case_id, &chart_id)?;
                        let mut sc = cfg.clone();
                        if let Some(hs) = res.hsys {
                            sc.houses = hs;
                        }
                        if res.sidereal_ayanamsa.is_some() {
                            sc.sidereal_ayanamsa = res.sidereal_ayanamsa;
                        }
                        (res.label, res.jd_ut, res.lat, res.lon, res.location_name, sc)
                    }
                    ChartSourceSpec::JdAt { jd, loc } => {
                        let (ll, la, lo) = if let Some(l) = loc {
                            resolve_location(&l)?
                        } else {
                            (cfg.location_name.clone(), cfg.lat, cfg.lon)
                        };
                        (format!("JD {jd:.4}"), jd, la, lo, ll, cfg.clone())
                    }
                    ChartSourceSpec::DateAt { date, loc } => {
                        let (ll, la, lo) = if let Some(l) = loc {
                            resolve_location(&l)?
                        } else {
                            (cfg.location_name.clone(), cfg.lat, cfg.lon)
                        };
                        let (jd, utc_lbl) = resolve_date_spec(&date, false)?;
                        (utc_lbl, jd, la, lo, ll, cfg.clone())
                    }
                };
                let snap = SkySnapshot::compute(jd, lat, lon, &snap_cfg, &global_req, None);
                chart_summaries.push(ScriptChartSummary {
                    alias: alias.clone(),
                    source_label: src_lbl,
                    jd_ut: jd,
                    utc_label: format_deep_time_jd(jd).display_utc,
                    location_name: loc_lbl,
                    lat,
                    lon,
                    asc_deg: snap.asc,
                    mc_deg: snap.mc,
                });
                chart_snapshots.insert(a_low, snap);
            }
            Statement::Let { name, expr } => {
                let primary_ref = chart_snapshots
                    .values()
                    .next()
                    .cloned()
                    .unwrap_or_else(|| {
                        SkySnapshot::compute(2451545.0, cfg.lat, cfg.lon, &cfg, &global_req, None)
                    });
                let mut ctx = EvalCtx {
                    primary: &primary_ref,
                    charts: &chart_snapshots,
                    vars: &vars,
                    best_orb_deg: None,
                };
                let val = ctx.eval(&expr)?;
                vars.insert(name.to_ascii_lowercase(), val);
            }
            Statement::Scan {
                from,
                to,
                step_days,
                limit,
                where_expr,
                select_cols,
            } => {
                let (sec, steps, hits, warn) = run_time_scan(
                    None,
                    &from,
                    &to,
                    step_days,
                    limit.unwrap_or(cfg.max_hits).min(HARD_MAX_HITS),
                    &where_expr,
                    &select_cols,
                    &cfg,
                    &chart_snapshots,
                    &vars,
                    "scan_hits",
                    "Pattern Scan Windows",
                )?;
                total_steps += steps;
                total_hits += hits;
                if let Some(w) = warn {
                    warnings.push(w);
                }
                sections.push(sec);
            }
            Statement::CompareAcross {
                chart,
                from,
                to,
                step_days,
                limit,
                where_expr,
                select_cols,
            } => {
                let c_key = chart.to_ascii_lowercase();
                if !chart_snapshots.contains_key(&c_key) {
                    return Err(format!("CHART '{chart}' must be declared before COMPARE {chart} ACROSS"));
                }
                let heading = format!("Cross-Time Comparison vs '{chart}'");
                let (sec, steps, hits, warn) = run_time_scan(
                    Some(&chart),
                    &from,
                    &to,
                    step_days,
                    limit.unwrap_or(cfg.max_hits).min(HARD_MAX_HITS),
                    &where_expr,
                    &select_cols,
                    &cfg,
                    &chart_snapshots,
                    &vars,
                    "scan_hits",
                    &heading,
                )?;
                total_steps += steps;
                total_hits += hits;
                if let Some(w) = warn {
                    warnings.push(w);
                }
                sections.push(sec);
            }
            Statement::Sample {
                from,
                to,
                step_days,
                limit,
                where_expr,
                select_cols,
            } => {
                let (sec, steps, hits, warn) = run_sample_series(
                    &from,
                    &to,
                    step_days,
                    limit.unwrap_or(cfg.max_hits).min(HARD_MAX_HITS),
                    where_expr.as_ref(),
                    &select_cols,
                    &cfg,
                    &chart_snapshots,
                    &vars,
                )?;
                total_steps += steps;
                total_hits += hits;
                if let Some(w) = warn {
                    warnings.push(w);
                }
                sections.push(sec);
            }
            Statement::ComparePairwise {
                charts,
                where_expr,
                select_cols,
            } => {
                let sec = run_pairwise_compare(
                    &charts,
                    where_expr.as_ref(),
                    &select_cols,
                    &chart_snapshots,
                    &vars,
                )?;
                total_steps += 1;
                total_hits += sec.rows.len();
                sections.push(sec);
            }
            Statement::Intent { raw_intent } => {
                let exec = hooks.intent_executor.ok_or_else(|| {
                    "INTENT statements require an intent executor hook".to_string()
                })?;
                let json_out = exec(&raw_intent)?;
                let mut stats = BTreeMap::new();
                stats.insert("command".to_string(), serde_json::json!(raw_intent));
                sections.push(ScriptOutputSection {
                    kind: "intent_output".to_string(),
                    heading: format!("Intent: {raw_intent}"),
                    columns: Vec::new(),
                    rows: Vec::new(),
                    stats,
                    raw_json: Some(json_out),
                });
                total_hits += 1;
            }
        }
    }

    let elapsed_ms = t0.elapsed().as_millis() as u64;
    let summary = format!(
        "{} hit(s) across {} section(s) ({} step(s) evaluated in {} ms)",
        total_hits,
        sections.len(),
        total_steps,
        elapsed_ms
    );

    Ok(ScriptExecutionResult {
        format: SCRIPT_RESULT_FORMAT.to_string(),
        language_version: SCRIPT_LANGUAGE_VERSION.to_string(),
        title,
        script_source: src.to_string(),
        executed_utc: Utc::now().to_rfc3339(),
        duration_ms: elapsed_ms,
        steps_evaluated: total_steps,
        hit_count: total_hits,
        summary,
        config: cfg,
        charts: chart_summaries,
        sections,
        warnings,
    })
}

fn checked_step_count(
    jd_start: f64,
    jd_end: f64,
    step_days: f64,
    max_steps: usize,
    prefix: &str,
) -> Result<usize, String> {
    if step_days <= 0.0 || !step_days.is_finite() {
        return Err("STEP interval must be positive and finite".to_string());
    }
    let raw_steps = ((jd_end - jd_start) / step_days).floor();
    if !raw_steps.is_finite() || raw_steps < 0.0 || raw_steps + 1.0 > max_steps as f64 {
        let disp = if raw_steps.is_finite() && raw_steps >= 0.0 {
            format!("{:.0}", raw_steps + 1.0)
        } else {
            "overflow".to_string()
        };
        return Err(format!(
            "{prefix} requires {disp} steps, exceeding CONFIG max_steps = {max_steps} (use coarser STEP or raise max_steps <= {HARD_MAX_STEPS})"
        ));
    }
    Ok((raw_steps as usize).saturating_add(1))
}

#[allow(clippy::too_many_arguments)]
fn eval_time_range<R: Send, F>(
    from: &DateSpec,
    to: &DateSpec,
    step_days: f64,
    where_expr: Option<&Expr>,
    select_cols: &[(String, Expr)],
    cfg: &ScriptConfig,
    chart_snapshots: &BTreeMap<String, SkySnapshot>,
    vars: &BTreeMap<String, Val>,
    step_err_prefix: &str,
    map_step: F,
) -> Result<(String, String, usize, Vec<Option<R>>), String>
where
    F: Fn(f64, &mut EvalCtx<'_>) -> Result<Option<R>, String> + Sync,
{
    let (jd_start, start_lbl) = resolve_date_spec(from, false)?;
    let (jd_end, end_lbl) = resolve_date_spec(to, true)?;
    if jd_end < jd_start {
        return Err(format!("TO date ({end_lbl}) precedes FROM date ({start_lbl})"));
    }
    let step_cnt = checked_step_count(jd_start, jd_end, step_days, cfg.max_steps, step_err_prefix)?;

    let mut req = SkyRequirements::default();
    if let Some(we) = where_expr {
        req.collect_from_expr(we);
    }
    for (_, e) in select_cols {
        req.collect_from_expr(e);
    }

    // If fixed stars are needed, precompute star positions at midpoint once for sub-arcminute precision at 1000x speed!
    let cached_stars = if req.needs_stars {
        Some(compute_star_lon_map(0.5 * (jd_start + jd_end), cfg.lat, cfg.lon, cfg))
    } else {
        None
    };

    let raw: Vec<Result<Option<R>, String>> = (0..step_cnt)
        .into_par_iter()
        .map(|i| {
            let jd = (jd_start + (i as f64) * step_days).min(jd_end);
            let snap = SkySnapshot::compute(
                jd,
                cfg.lat,
                cfg.lon,
                cfg,
                &req,
                cached_stars.as_ref(),
            );
            let mut ctx = EvalCtx {
                primary: &snap,
                charts: chart_snapshots,
                vars,
                best_orb_deg: None,
            };
            map_step(jd, &mut ctx)
        })
        .collect();

    let mut out = Vec::with_capacity(raw.len());
    for item in raw {
        out.push(item?);
    }
    Ok((start_lbl, end_lbl, step_cnt, out))
}

#[allow(clippy::too_many_arguments)]
fn run_time_scan(
    compare_chart: Option<&str>,
    from: &DateSpec,
    to: &DateSpec,
    step_days: f64,
    max_hits: usize,
    where_expr: &Expr,
    select_cols: &[(String, Expr)],
    cfg: &ScriptConfig,
    chart_snapshots: &BTreeMap<String, SkySnapshot>,
    vars: &BTreeMap<String, Val>,
    section_kind: &str,
    heading: &str,
) -> Result<(ScriptOutputSection, usize, usize, Option<String>), String> {
    #[derive(Clone)]
    struct StepHit {
        jd: f64,
        orb: Option<f64>,
        cells: BTreeMap<String, serde_json::Value>,
    }

    let (start_lbl, end_lbl, step_cnt, step_results) = eval_time_range(
        from,
        to,
        step_days,
        Some(where_expr),
        select_cols,
        cfg,
        chart_snapshots,
        vars,
        "Range",
        |jd, ctx| {
            if !ctx.eval(where_expr)?.as_bool()? {
                return Ok(None);
            }
            let mut cells = BTreeMap::new();
            for (col_name, col_expr) in select_cols {
                cells.insert(col_name.clone(), ctx.eval(col_expr)?.to_json());
            }
            Ok(Some(StepHit {
                jd,
                orb: ctx.best_orb_deg,
                cells,
            }))
        },
    )?;

    // Coalesce contiguous hits whose gap <= 1.6 * step_days into crisp time windows
    let gap_tol = step_days * 1.6 + 1e-6;
    let mut windows: Vec<Vec<StepHit>> = Vec::new();
    for h in step_results.into_iter().flatten() {
        if let Some(last_win) = windows.last_mut() {
            let prev_jd = last_win.last().map(|x| x.jd).unwrap_or(h.jd);
            if h.jd - prev_jd <= gap_tol {
                last_win.push(h);
                continue;
            }
        }
        windows.push(vec![h]);
    }

    let mut warning = None;
    if windows.len() > max_hits {
        warning = Some(format!(
            "{} window(s) matched; truncated to max_hits = {}",
            windows.len(),
            max_hits
        ));
        windows.truncate(max_hits);
    }

    let mut rows = Vec::with_capacity(windows.len());
    for w in &windows {
        let first = &w[0];
        let last = w.last().unwrap_or(first);
        let peak = w
            .iter()
            .min_by(|a, b| match (a.orb, b.orb) {
                (Some(oa), Some(ob)) => oa.partial_cmp(&ob).unwrap_or(std::cmp::Ordering::Equal),
                (Some(_), None) => std::cmp::Ordering::Less,
                (None, Some(_)) => std::cmp::Ordering::Greater,
                (None, None) => std::cmp::Ordering::Equal,
            })
            .unwrap_or(&w[w.len() / 2]);

        rows.push(ScriptResultRow {
            peak_jd_ut: Some(peak.jd),
            peak_utc: Some(format_deep_time_jd(peak.jd).display_utc),
            start_utc: Some(format_deep_time_jd(first.jd).display_utc),
            end_utc: Some(format_deep_time_jd(last.jd).display_utc),
            duration_days: Some(((last.jd - first.jd).max(0.0) * 100.0).round() / 100.0),
            tightest_orb_deg: peak.orb.map(|o| (o * 10_000.0).round() / 10_000.0),
            label: compare_chart.map(|c| format!("vs {c}")),
            cells: peak.cells.clone(),
        });
    }

    let columns: Vec<String> = select_cols.iter().map(|(c, _)| c.clone()).collect();
    let mut stats = BTreeMap::new();
    stats.insert("fromUtc".to_string(), serde_json::json!(start_lbl));
    stats.insert("toUtc".to_string(), serde_json::json!(end_lbl));
    stats.insert("stepDays".to_string(), serde_json::json!(step_days));
    stats.insert("stepsEvaluated".to_string(), serde_json::json!(step_cnt));
    stats.insert("windows".to_string(), serde_json::json!(rows.len()));
    if let Some(cc) = compare_chart {
        stats.insert("referenceChart".to_string(), serde_json::json!(cc));
    }

    let n_rows = rows.len();
    Ok((
        ScriptOutputSection {
            kind: section_kind.to_string(),
            heading: heading.to_string(),
            columns,
            rows,
            stats,
            raw_json: None,
        },
        step_cnt,
        n_rows,
        warning,
    ))
}

#[allow(clippy::too_many_arguments)]
fn run_sample_series(
    from: &DateSpec,
    to: &DateSpec,
    step_days: f64,
    max_rows: usize,
    where_expr: Option<&Expr>,
    select_cols: &[(String, Expr)],
    cfg: &ScriptConfig,
    chart_snapshots: &BTreeMap<String, SkySnapshot>,
    vars: &BTreeMap<String, Val>,
) -> Result<(ScriptOutputSection, usize, usize, Option<String>), String> {
    let (start_lbl, end_lbl, step_cnt, raw_rows) = eval_time_range(
        from,
        to,
        step_days,
        where_expr,
        select_cols,
        cfg,
        chart_snapshots,
        vars,
        "SAMPLE",
        |jd, ctx| {
            if let Some(we) = where_expr {
                if !ctx.eval(we)?.as_bool()? {
                    return Ok(None);
                }
            }
            let mut cells = BTreeMap::new();
            for (c_name, c_expr) in select_cols {
                cells.insert(c_name.clone(), ctx.eval(c_expr)?.to_json());
            }
            Ok(Some(ScriptResultRow {
                peak_jd_ut: Some(jd),
                peak_utc: Some(format_deep_time_jd(jd).display_utc),
                start_utc: None,
                end_utc: None,
                duration_days: None,
                tightest_orb_deg: ctx.best_orb_deg.map(|o| (o * 10_000.0).round() / 10_000.0),
                label: None,
                cells,
            }))
        },
    )?;

    let mut rows = Vec::new();
    let mut warning = None;
    for row in raw_rows.into_iter().flatten() {
        if rows.len() >= max_rows {
            warning = Some(format!("SAMPLE truncated at LIMIT / max_hits = {max_rows}"));
            break;
        }
        rows.push(row);
    }

    let columns: Vec<String> = select_cols.iter().map(|(c, _)| c.clone()).collect();
    let mut stats = BTreeMap::new();
    stats.insert("fromUtc".to_string(), serde_json::json!(start_lbl));
    stats.insert("toUtc".to_string(), serde_json::json!(end_lbl));
    stats.insert("stepDays".to_string(), serde_json::json!(step_days));
    stats.insert("rows".to_string(), serde_json::json!(rows.len()));

    let n_rows = rows.len();
    Ok((
        ScriptOutputSection {
            kind: "sample_series".to_string(),
            heading: format!("Time Series Sample ({start_lbl} → {end_lbl})"),
            columns,
            rows,
            stats,
            raw_json: None,
        },
        step_cnt,
        n_rows,
        warning,
    ))
}

fn run_pairwise_compare(
    chart_names: &[String],
    where_expr: Option<&Expr>,
    select_cols: &[(String, Expr)],
    chart_snapshots: &BTreeMap<String, SkySnapshot>,
    vars: &BTreeMap<String, Val>,
) -> Result<ScriptOutputSection, String> {
    let mut snaps = Vec::with_capacity(chart_names.len());
    for c in chart_names {
        let low = c.to_ascii_lowercase();
        let snap = chart_snapshots
            .get(&low)
            .ok_or_else(|| format!("CHART '{c}' not declared before COMPARE"))?;
        snaps.push((c.as_str(), snap));
    }

    let primary = snaps[0].1;
    let mut ctx = EvalCtx {
        primary,
        charts: chart_snapshots,
        vars,
        best_orb_deg: None,
    };
    if let Some(we) = where_expr {
        if !ctx.eval(we)?.as_bool()? {
            return Ok(ScriptOutputSection {
                kind: "chart_comparison".to_string(),
                heading: format!("Chart Comparison: {}", chart_names.join(" × ")),
                columns: Vec::new(),
                rows: Vec::new(),
                stats: BTreeMap::new(),
                raw_json: None,
            });
        }
    }

    let mut rows = Vec::new();
    if !select_cols.is_empty() {
        let mut cells = BTreeMap::new();
        for (name, expr) in select_cols {
            cells.insert(name.clone(), ctx.eval(expr)?.to_json());
        }
        rows.push(ScriptResultRow {
            peak_jd_ut: Some(primary.jd_ut),
            peak_utc: Some(format_deep_time_jd(primary.jd_ut).display_utc),
            start_utc: None,
            end_utc: None,
            duration_days: None,
            tightest_orb_deg: ctx.best_orb_deg,
            label: Some("Custom Select".to_string()),
            cells,
        });
    }

    let compare_bodies = [
        PointKind::Body(SE_SUN as i32),
        PointKind::Body(SE_MOON as i32),
        PointKind::Body(SE_MERCURY as i32),
        PointKind::Body(SE_VENUS as i32),
        PointKind::Body(SE_MARS as i32),
        PointKind::Body(SE_JUPITER as i32),
        PointKind::Body(SE_SATURN as i32),
        PointKind::Body(SE_URANUS as i32),
        PointKind::Body(SE_NEPTUNE as i32),
        PointKind::Body(SE_PLUTO as i32),
        PointKind::Asc,
        PointKind::Mc,
    ];
    let major_aspects = [
        (0.0, "Conjunction", 6.0),
        (60.0, "Sextile", 4.0),
        (90.0, "Square", 5.5),
        (120.0, "Trine", 5.5),
        (180.0, "Opposition", 6.0),
    ];

    for i in 0..snaps.len() {
        for j in (i + 1)..snaps.len() {
            let (name_a, snap_a) = snaps[i];
            let (name_b, snap_b) = snaps[j];
            for &pk_a in &compare_bodies {
                let Some(st_a) = snap_a.point_state(pk_a) else {
                    continue;
                };
                for &pk_b in &compare_bodies {
                    let Some(st_b) = snap_b.point_state(pk_b) else {
                        continue;
                    };
                    let sep = shortest_arc(st_a.lon, st_b.lon);
                    for &(ang, asp_name, max_orb) in &major_aspects {
                        let orb = (sep - ang).abs();
                        if orb <= max_orb {
                            let mut cells = BTreeMap::new();
                            cells.insert(
                                "pair".to_string(),
                                serde_json::json!(format!("{name_a} × {name_b}")),
                            );
                            cells.insert(
                                "aspect".to_string(),
                                serde_json::json!(format!(
                                    "{} {} {}",
                                    point_kind_display_name(pk_a),
                                    asp_name,
                                    point_kind_display_name(pk_b)
                                )),
                            );
                            if let Some(h_in_a) = snap_a.house_of_lon(st_b.lon) {
                                cells.insert(
                                    format!("houseIn_{name_a}"),
                                    serde_json::json!(h_in_a),
                                );
                            }
                            if let Some(h_in_b) = snap_b.house_of_lon(st_a.lon) {
                                cells.insert(
                                    format!("houseIn_{name_b}"),
                                    serde_json::json!(h_in_b),
                                );
                            }
                            rows.push(ScriptResultRow {
                                peak_jd_ut: None,
                                peak_utc: None,
                                start_utc: None,
                                end_utc: None,
                                duration_days: None,
                                tightest_orb_deg: Some((orb * 100.0).round() / 100.0),
                                label: Some(format!(
                                    "{name_a}.{} {asp_name} {name_b}.{}",
                                    point_kind_display_name(pk_a),
                                    point_kind_display_name(pk_b)
                                )),
                                cells,
                            });
                        }
                    }
                }
            }
        }
    }

    rows.sort_by(|a, b| match (a.tightest_orb_deg, b.tightest_orb_deg) {
        (Some(oa), Some(ob)) => oa.partial_cmp(&ob).unwrap_or(std::cmp::Ordering::Equal),
        (Some(_), None) => std::cmp::Ordering::Greater,
        (None, Some(_)) => std::cmp::Ordering::Less,
        (None, None) => std::cmp::Ordering::Equal,
    });

    let mut columns = Vec::new();
    for (c, _) in select_cols {
        columns.push(c.clone());
    }
    columns.extend(["pair".to_string(), "aspect".to_string()]);

    let mut stats = BTreeMap::new();
    stats.insert("charts".to_string(), serde_json::json!(chart_names));
    stats.insert("matches".to_string(), serde_json::json!(rows.len()));

    Ok(ScriptOutputSection {
        kind: "chart_comparison".to_string(),
        heading: format!("Cross-Chart Comparison: {}", chart_names.join(" × ")),
        columns,
        rows,
        stats,
        raw_json: None,
    })
}

pub fn run_script_and_save_to_case(
    script: &str,
    case_id: Option<&str>,
    case_title: Option<&str>,
    calc_title: Option<&str>,
    notes: Option<&str>,
    max_steps: Option<usize>,
    max_hits: Option<usize>,
) -> Result<(crate::cases::InvestigationCase, crate::cases::SavedCalculationRecord, bool), String> {
    run_script_and_save_to_case_in_dir(
        &crate::cases::resolve_vault_cases_dir(),
        script,
        case_id,
        case_title,
        calc_title,
        notes,
        max_steps,
        max_hits,
    )
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn run_script_and_save_to_case_in_dir(
    cases_root: &std::path::Path,
    script: &str,
    case_id: Option<&str>,
    case_title: Option<&str>,
    calc_title: Option<&str>,
    notes: Option<&str>,
    max_steps: Option<usize>,
    max_hits: Option<usize>,
) -> Result<(crate::cases::InvestigationCase, crate::cases::SavedCalculationRecord, bool), String> {
    let resolver = |cid: &str, chid: &str| -> Result<ResolvedExternalChart, String> {
        let case = crate::cases::get_case_in_dir(cases_root, cid)
            .ok_or_else(|| format!("Case '{cid}' not found for CHART reference"))?;
        if case.is_locked {
            return Err(format!("Case '{cid}' is locked; unlock before referencing in script"));
        }
        let ch = if chid.trim().is_empty() {
            case.primary_chart_id
                .as_deref()
                .and_then(|pid| case.charts.iter().find(|c| c.id == pid))
                .or_else(|| case.charts.first())
        } else {
            case.charts
                .iter()
                .find(|c| c.id == chid || c.label.eq_ignore_ascii_case(chid))
        }
        .ok_or_else(|| format!("Chart '{chid}' not found in case '{cid}'"))?;
        if ch.is_locked {
            return Err(format!("Chart '{}' is locked", ch.label));
        }
        Ok(ResolvedExternalChart {
            label: ch.label.clone(),
            jd_ut: ch.jd_ut,
            lat: ch.lat.unwrap_or(51.4769),
            lon: ch.lon.unwrap_or(0.0),
            hsys: Some(ch.hsys.clone()),
            location_name: ch
                .location_name
                .clone()
                .unwrap_or_else(|| "Chart Location".to_string()),
            sidereal_ayanamsa: ch.sidereal_ayanamsa,
        })
    };
    let intent_exec = |raw: &str| -> Result<serde_json::Value, String> {
        let cmd = crate::intent::parse_intent_string(raw)?;
        let res = crate::intent::execute_command_core(&cmd);
        if let crate::intent::CommandResult::Error { reason } = &res {
            return Err(reason.clone());
        }
        serde_json::to_value(res).map_err(|e| e.to_string())
    };
    let hooks = ScriptHooks {
        case_chart_resolver: Some(&resolver),
        intent_executor: Some(&intent_exec),
    };
    let exec_res = execute_script_with_hooks(script, max_steps, max_hits, &hooks)?;
    crate::cases::save_script_result_to_case_in_dir(cases_root, exec_res, case_id, case_title, calc_title, notes)
}

pub fn get_script_completions(prefix: &str, context: Option<&str>) -> Vec<ScriptCompletionItem> {
    let norm = prefix.trim().to_ascii_lowercase();
    let is_intent = context
        .map(|s| s.trim().eq_ignore_ascii_case("intent"))
        .unwrap_or(false);

    let items: Vec<ScriptCompletionItem> = if is_intent {
        vec![
            ci("Ping", "Ping", "keyword", "Ping", "Health check for Aphelion Intent Bus"),
            ci("GetSdkInfo", "GetSdkInfo", "function", "GetSdkInfo", "Inspect Laminar One SDK & build info"),
            ci("GetCurrentSky", "GetCurrentSky", "function", "GetCurrentSky", "Current UTC planets & Moon phase"),
            ci("GetDiagnostics", "GetDiagnostics", "function", "GetDiagnostics", "Engine telemetry & cache hit counters"),
            ci("GetFlightRecord", "GetFlightRecord", "function", "GetFlightRecord", "Recent traced Intent Bus calls"),
            ci("ClearFlightRecord", "ClearFlightRecord", "function", "ClearFlightRecord", "Reset in-memory Intent Flight Recorder"),
            ci("GetEphemerisStatus", "GetEphemerisStatus", "function", "GetEphemerisStatus", "Active DE441 ephemeris bounds & source"),
            ci("SearchCities", "SearchCities(\"London\", 5)", "function", "SearchCities(query, limit)", "Search bundled world city gazetteer"),
            ci("ResolveLocalDateTime", "ResolveLocalDateTime(1990, 5, 12, 5, 15, 0, \"London, UK\")", "function", "ResolveLocalDateTime(y, m, d, h, min, s, location)", "Convert wall-clock time via IANA timezone to UT Julian Day"),
            ci("GetChartAnalysis", "GetChartAnalysis(2451545.0, 51.5074, -0.1278, \"W\")", "function", "GetChartAnalysis(jd_ut, lat, lon, hsys)", "Full planets, houses, aspects, midpoints & sect"),
            ci("BuildTransitRing", "BuildTransitRing(2449884.0, 2461000.5, true, 51.5074, -0.1278, \"W\")", "function", "BuildTransitRing(base_jd_ut, transit_jd_ut, ...)", "Attach a wound/target epoch as an outer transit ring on a base chart"),
            ci("GetArabicParts", "GetArabicParts(2451545.0, 51.5074, -0.1278, \"W\")", "function", "GetArabicParts(jd_ut, lat, lon, hsys)", "Compute 154 traditional & modern Arabic Parts"),
            ci("GetFixedStars", "GetFixedStars(2451545.0, 51.5074, -0.1278, \"W\")", "function", "GetFixedStars(jd_ut, lat, lon, hsys)", "Compute J2000 proper-motion propagated Fixed Stars"),
            ci("GetSabianSymbol", "GetSabianSymbol(134.5)", "function", "GetSabianSymbol(lon_deg | reference | sign, degree)", "Resolve 360° Sabian Symbol for any ecliptic longitude, sign/degree, or ref"),
            ci("ListSabianSymbols", "ListSabianSymbols(\"Leo\")", "function", "ListSabianSymbols(sign?, query?)", "List or search the 360° Sabian Symbols catalog"),
            ci("GetChartSabianSymbols", "GetChartSabianSymbols(2451545.0, 51.5074, -0.1278, \"W\")", "function", "GetChartSabianSymbols(jd_ut, lat, lon, hsys)", "Compute Sabian Symbols for all chart planets, angles, and Lot of Fortune"),
            ci("GetDashaTimeline", "GetDashaTimeline(2451545.0, \"vimshottari\", 1)", "function", "GetDashaTimeline(jd_ut, system?, ayanamsa?, year_basis?, max_level?)", "Compute Vimshottari (120y) or Yogini (36y) Dasha hierarchy from sidereal longitude"),
            ci("GetDashaSubperiods", "GetDashaSubperiods(\"vimshottari\", 2451545.0, 5, 2451545.0, 2458120.0, \"Rahu\", 3)", "function", "GetDashaSubperiods(system, birth_jd, lord_idx, unclipped_start_jd, end_jd, path, level)", "Expand child Antardasha/Pratyantardasha/Sookshmadasha/Pranadasha periods lazily"),
            ci("SubscribeChartDashaAlerts", "SubscribeChartDashaAlerts(\"case_id\", \"chart_id\", true, \"vimshottari\", 2)", "function", "SubscribeChartDashaAlerts(case_id, chart_id, enabled?, system?, min_level?)", "Subscribe or unsubscribe proactive notifications for Dasha shifts"),
            ci("GetZrPeriods", "GetZrPeriods(2451545.0, 51.5074, -0.1278, \"W\", 84, Fortune)", "function", "GetZrPeriods(jd_ut, lat, lon, hsys, span_years, lot)", "Zodiacal Releasing L1/L2 periods"),
            ci("GetAcgMapData", "GetAcgMapData(2451545.0, 5.0)", "function", "GetAcgMapData(jd_ut, step_deg)", "AstroCartoGraphy planetary curves"),
            ci("RunParabolaScript", "RunParabolaScript(\"SCAN FROM 2020-01-01 TO 2030-12-31 STEP 5d WHERE aspect(Saturn, Pluto, 0, 2.0)\")", "snippet", "RunParabolaScript(script)", "Execute a multi-step PARABOLA Script calculation"),
            ci("ValidateParabolaScript", "ValidateParabolaScript(\"...\")", "function", "ValidateParabolaScript(script)", "Validate script syntax, referenced bodies & step estimate"),
            ci("RunScriptToCase", "RunScriptToCase(\"TITLE \\\"My Scan\\\" SCAN ...\")", "snippet", "RunScriptToCase(script, case_id?)", "Run script and save .pcalc.json into a Vault Case"),
            ci("GetScriptLanguageGuide", "GetScriptLanguageGuide", "function", "GetScriptLanguageGuide", "Return structured PARABOLA Script documentation"),
            ci("EvaluateNotificationBus", "EvaluateNotificationBus", "function", "EvaluateNotificationBus", "Run proactive transits & client check-in evaluation"),
            ci("GetVaultSecurityStatus", "GetVaultSecurityStatus", "function", "GetVaultSecurityStatus", "Check Vault & per-item encryption status"),
            ci("GetSiderealCatalog", "GetSiderealCatalog", "function", "GetSiderealCatalog", "List 26 ayanamshas, precession & nutation models"),
        ]
    } else {
        let mut list = vec![
            ci("TITLE", "TITLE \"My Calculation\"\n", "keyword", "TITLE \"<name>\"", "Name the script output & .pcalc.json card"),
            ci("CONFIG", "CONFIG zodiac = \"tropical\", houses = \"W\", location = \"London, UK\"\n", "keyword", "CONFIG key = val, ...", "Set zodiac, houses, location, max_steps, max_hits"),
            ci("CHART", "CHART natal = \"1990-05-12 05:15\" @ \"London, UK\"\n", "keyword", "CHART <alias> = \"date\" @ \"city\" | (lat, lon)", "Define a named static chart or CASE \"cid\" / \"chid\""),
            ci("LET", "LET orb_tight = 1.5\n", "keyword", "LET <var> = <expr>", "Bind a reusable numeric, boolean, or string constant"),
            ci("SCAN", "SCAN FROM 2000-01-01 TO 2050-12-31 STEP 2d WHERE ", "keyword", "SCAN FROM <start> TO <end> STEP <n><h|d|w|m|y> WHERE <cond> [SELECT ...]", "Parallel time-range sieve coalescing matching windows"),
            ci("SAMPLE", "SAMPLE FROM 2026-01-01 TO 2026-12-31 STEP 7d SELECT lon(Sun), sign(Moon)", "keyword", "SAMPLE FROM <start> TO <end> STEP <n><unit> SELECT <cols>", "Sample raw time-series values at regular steps"),
            ci("COMPARE", "COMPARE natal ACROSS FROM 2026-01-01 TO 2026-12-31 STEP 2d WHERE ", "keyword", "COMPARE <chart> ACROSS FROM ... | COMPARE <a> WITH <b>", "Compare transits across time vs a chart, or synastry across charts"),
            ci("WHERE", "WHERE ", "keyword", "WHERE <boolean_expr>", "Filter epochs or pairs using logical & astrological predicates"),
            ci("SELECT", "SELECT ", "keyword", "SELECT <expr1>, <expr2> [AS alias]", "Include computed columns in hit windows or CSV output"),
            ci("FROM", "FROM 2000-01-01 TO 2030-12-31 ", "keyword", "FROM <date_or_year> TO <date_or_year>", "Specify Julian Day, year, BCE year, ISO date, or NOW"),
            ci("STEP", "STEP 1d ", "keyword", "STEP <num><min|h|d|w|m|y>", "Step interval for SCAN, SAMPLE, or COMPARE ACROSS"),
            ci("LIMIT", "LIMIT 100 ", "keyword", "LIMIT <n>", "Cap maximum returned rows/windows"),
            ci("AND", "AND ", "keyword", "expr AND expr", "Logical conjunction"),
            ci("OR", "OR ", "keyword", "expr OR expr", "Logical disjunction"),
            ci("NOT", "NOT ", "keyword", "NOT expr", "Logical negation"),
            ci("INTENT", "INTENT \"GetCurrentSky\"", "keyword", "INTENT \"<aphelion_intent>\"", "Execute any Aphelion Intent Bus command inside script output"),
        ];
        for f in &get_script_language_guide().functions {
            list.push(ScriptCompletionItem {
                label: f.name.clone(),
                insert_text: if f.signature.ends_with("()") {
                    f.signature.clone()
                } else {
                    format!("{}(", f.name)
                },
                kind: "function".to_string(),
                signature: f.signature.clone(),
                detail: f.description.clone(),
            });
        }
        for b in [
            "Sun", "Moon", "Mercury", "Venus", "Mars", "Jupiter", "Saturn", "Uranus",
            "Neptune", "Pluto", "NorthNode", "SouthNode", "Chiron", "Lilith", "Ceres",
            "Pallas", "Juno", "Vesta", "Asc", "MC", "Dsc", "IC", "Fortune", "Spirit",
        ] {
            list.push(ci(b, b, "body", b, &format!("Celestial body / angle longitude '{b}'")));
        }
        for s in [
            "Aries", "Taurus", "Gemini", "Cancer", "Leo", "Virgo",
            "Libra", "Scorpio", "Sagittarius", "Capricorn", "Aquarius", "Pisces",
        ] {
            list.push(ci(s, &format!("\"{s}\""), "sign", s, &format!("Zodiac sign \"{s}\"")));
        }
        for a in ["conjunction", "sextile", "square", "trine", "opposition", "quincunx"] {
            list.push(ci(a, &format!("\"{a}\""), "aspect", a, &format!("Aspect angle \"{a}\"")));
        }
        for r in &get_script_language_guide().recipes {
            list.push(ci(&r.title, &r.script, "snippet", "Recipe", &r.description));
        }
        list
    };

    if norm.is_empty() {
        return items.into_iter().take(36).collect();
    }
    let mut ranked: Vec<(u8, ScriptCompletionItem)> = items
        .into_iter()
        .filter_map(|it| {
            let l_low = it.label.to_ascii_lowercase();
            let s_low = it.signature.to_ascii_lowercase();
            if l_low == norm {
                Some((0, it))
            } else if l_low.starts_with(&norm) {
                Some((1, it))
            } else if l_low.contains(&norm) || s_low.contains(&norm) {
                Some((2, it))
            } else {
                None
            }
        })
        .collect();
    ranked.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.label.cmp(&b.1.label)));
    ranked.into_iter().take(32).map(|(_, it)| it).collect()
}

fn ci(label: &str, insert: &str, kind: &str, sig: &str, detail: &str) -> ScriptCompletionItem {
    ScriptCompletionItem {
        label: label.to_string(),
        insert_text: insert.to_string(),
        kind: kind.to_string(),
        signature: sig.to_string(),
        detail: detail.to_string(),
    }
}

pub fn get_script_language_guide() -> ScriptLanguageGuideDoc {
    let sections = vec![
        ScriptGuideSection {
            slug: "why-parabola-script".to_string(),
            title: "1. Why PARABOLA Script?".to_string(),
            summary: "Express multi-century celestial queries & cross-time chart comparisons that no point-and-click form can fit.".to_string(),
            body: "Standard GUIs excel at inspecting a single chart or pair of charts. PARABOLA Script lets you combine dozens of astrological conditions at once—sidereal or tropical, houses, declinations, Moon phases, retrograde status, Arabic Parts, Fixed Stars, and synastry across centuries—using Laminar One's Rayon-parallel DE441 ephemeris kernel.".to_string(),
            example: Some("TITLE \"Grand Earth Conjunctions\"\nSCAN FROM 1800 TO 2100 STEP 3d WHERE\n  aspect(Jupiter, Saturn, 0, 1.5) AND in_element(Jupiter, \"Earth\")\nSELECT sign(Jupiter), sign_deg(Jupiter), sep(Jupiter, Saturn)".to_string()),
        },
        ScriptGuideSection {
            slug: "script-anatomy".to_string(),
            title: "2. Script Anatomy & Statements".to_string(),
            summary: "Directives (`TITLE`, `CONFIG`, `CHART`, `LET`) plus execution blocks (`SCAN`, `SAMPLE`, `COMPARE`, `INTENT`).".to_string(),
            body: "Comments start with `#` or `//`. Statements can span multiple lines without semicolons. Declare `TITLE`, `CONFIG`, `CHART`, and `LET` constants first, then run one or more `SCAN` (coalesced matching windows), `SAMPLE` (raw series), `COMPARE <a> WITH <b>` (synastry), `COMPARE <c> ACROSS` (transit windows vs natal), or `INTENT` statements.".to_string(),
            example: Some("CONFIG zodiac = \"sidereal:lahiri\", houses = \"W\", location = \"Athens, GR\"\nLET orb_tight = 1.0".to_string()),
        },
        ScriptGuideSection {
            slug: "cross-time-comparison".to_string(),
            title: "3. Cross-Time & Multi-Chart Comparisons".to_string(),
            summary: "Reference natal planets or angles inside scans using `<alias>.Planet` syntax or Vault `CASE` links.".to_string(),
            body: "Declare one or more static charts with `CHART natal = \"1990-05-12 05:15\" @ \"London, UK\"` (or inside PARABOLA Vault: `CHART natal = CASE \"case_id\" / \"chart_id\"`). Then write `COMPARE natal ACROSS FROM 2020 TO 2035 STEP 2d WHERE aspect(Saturn, natal.Saturn, \"conjunction\", 2.0)` to sweep all Saturn Returns, squares, and oppositions across any era—plus house overlays with `in_house(Mars, 10, natal)`.".to_string(),
            example: Some("CHART natal = \"1997-04-15 12:00\" @ (51.5074, -0.1278)\nCOMPARE natal ACROSS FROM 2026-01-01 TO 2026-12-31 STEP 2d WHERE\n  aspect(Saturn, natal.Saturn, 0, 2.0)\nSELECT sign(Saturn), sign_deg(Saturn), sep(Saturn, natal.Saturn)".to_string()),
        },
        ScriptGuideSection {
            slug: "custom-pcalc-filetype".to_string(),
            title: "4. Custom `.pcalc.json` Case Filetype & Vault Encryption".to_string(),
            summary: "Results auto-open in a Case's Calculations tab and serialize to `parabola-calc-v1` (`.pcalc.json`).".to_string(),
            body: "Running a script via `Run & Open in Case` (or `parabola script run --save-case ...`) stores the script source, active `CONFIG`, referenced charts, timing diagnostics, and all result tables as an independent `.pcalc.json` artifact inside `<case_dir>/calculations/`. Like notes and charts, `.pcalc.json` files support selective `Argon2id` + `XChaCha20-Poly1305` encryption, CSV export, `.parabola-backup` inclusion, and Recovery Bin restore.".to_string(),
            example: None,
        },
        ScriptGuideSection {
            slug: "cli-and-sdk-parity".to_string(),
            title: "5. CLI, Intent Bus & Laminar One SDK Parity".to_string(),
            summary: "Run identical scripts in-app, via `parabola script ...`, over `apheliond` IPC, or embedded in Rust/C/Python/Node.".to_string(),
            body: "CLI usage:\n  parabola script run scan.pscript --new-case \"Saturn Cycles\" --csv out.csv\n  parabola script run --expr 'SCAN FROM 2020 TO 2030 STEP 3d WHERE retrograde(Venus)'\n  parabola script validate scan.pscript\n  parabola script guide\nEmbedded SDK usage: dispatch `RunParabolaScript` through `LaminarSession` (`laminar-aphelion`) or `laminar_dispatch_intent()` (`laminar-capi`).".to_string(),
            example: None,
        },
    ];

    let functions = vec![
        fdoc("lon", "Coordinates", "lon(body)", "f64 (0..360)", "Ecliptic longitude in active zodiac.", "lon(Saturn) > 270"),
        fdoc("lat", "Coordinates", "lat(body)", "f64", "Ecliptic latitude (declination above/below ecliptic).", "abs(lat(Moon)) > 4.8"),
        fdoc("speed", "Motion", "speed(body)", "f64 (°/day)", "Daily longitudinal motion (negative = retrograde).", "speed(Mercury) < -0.5"),
        fdoc("decl", "Equatorial", "decl(body)", "f64 (°)", "Equatorial declination (absolute > 23.4393° is OOB).", "abs(decl(Moon)) > 25"),
        fdoc("dist", "Coordinates", "dist(body)", "f64 (AU)", "Geocentric distance in AU.", "dist(Mars) < 0.6"),
        fdoc("sign", "Zodiac", "sign(body)", "String", "Zodiac sign name (\"Aries\"..\"Pisces\").", "sign(Jupiter)"),
        fdoc("sign_deg", "Zodiac", "sign_deg(body)", "f64 (0..30)", "Degree within current sign.", "sign_deg(Sun) < 1.0"),
        fdoc("element", "Zodiac", "element(body)", "String", "Triplicity: Fire, Earth, Air, or Water.", "element(Moon) == \"Water\""),
        fdoc("modality", "Zodiac", "modality(body)", "String", "Quadruplicity: Cardinal, Fixed, or Mutable.", "modality(Mars)"),
        fdoc("decan", "Zodiac", "decan(body)", "f64 (1|2|3)", "10° decan index within sign.", "decan(Venus) == 3"),
        fdoc("house", "Houses", "house(body [, chart])", "f64 (1..12)", "House occupied by body in current or named chart.", "house(Saturn, natal)"),
        fdoc("retrograde", "Motion", "retrograde(body) / rx(body)", "bool", "True when daily longitudinal speed < 0.", "retrograde(Mars) AND rx(Mercury)"),
        fdoc("direct", "Motion", "direct(body)", "bool", "True when daily longitudinal speed > 0.", "direct(Jupiter)"),
        fdoc("stationary", "Motion", "stationary(body [, max_spd])", "bool", "True when |speed| <= threshold (default 0.05°/day).", "stationary(Saturn, 0.02)"),
        fdoc("oob", "Equatorial", "oob(body)", "bool", "True when Out-Of-Bounds (|declination| > 23.4393°).", "oob(Moon) AND oob(Venus)"),
        fdoc("dignity", "Tradition", "dignity(body)", "String", "Classical essential dignity: Domicile, Exaltation, Detriment, Fall, Peregrine.", "dignity(Saturn) == \"Domicile\""),
        fdoc("in_sign", "Predicates", "in_sign(body, \"Sign\")", "bool", "True if body occupies given sign.", "in_sign(Pluto, \"Aquarius\")"),
        fdoc("in_element", "Predicates", "in_element(body, \"Element\")", "bool", "True if body is in Fire/Earth/Air/Water.", "in_element(Moon, \"Earth\")"),
        fdoc("in_house", "Houses", "in_house(body, h [, chart])", "bool", "True if body falls in house 1..12 of primary or named chart.", "in_house(Jupiter, 10, natal)"),
        fdoc("between_deg", "Predicates", "between_deg(body, lo, hi)", "bool", "True if ecliptic longitude falls in [lo, hi] mod 360.", "between_deg(Sun, 358, 2)"),
        fdoc("sep", "Aspects", "sep(a, b)", "f64 (0..180)", "Shortest angular separation between two points.", "sep(Jupiter, Saturn)"),
        fdoc("diff", "Aspects", "diff(a, b) / phase(a, b)", "f64 (0..360)", "Signed forward arc (a - b) mod 360.", "phase(Moon, Sun)"),
        fdoc("aspect", "Aspects", "aspect(a, b, ang_or_name [, orb])", "bool", "True when |sep(a,b) - target| <= orb (default 3.0°).", "aspect(Saturn, Pluto, \"conjunction\", 2.0)"),
        fdoc("orb", "Aspects", "orb(a, b, ang_or_name)", "f64", "Exact absolute orb to aspect angle.", "orb(Sun, Moon, 180)"),
        fdoc("applying", "Aspects", "applying(a, b, ang_or_name)", "bool", "True if bodies are closing toward exact aspect.", "applying(Venus, Mars, 0)"),
        fdoc("midpoint", "Harmonics", "midpoint(a, b)", "f64 (0..360)", "Direct ecliptic midpoint between two bodies.", "midpoint(Sun, Moon)"),
        fdoc("parallel", "Equatorial", "parallel(a, b [, orb])", "bool", "True when |decl(a) - decl(b)| <= orb (default 1°).", "parallel(Venus, Jupiter, 1.0)"),
        fdoc("contraparallel", "Equatorial", "contraparallel(a, b [, orb])", "bool", "True when |decl(a) + decl(b)| <= orb (default 1°).", "contraparallel(Saturn, Mars, 1.0)"),
        fdoc("moon_phase", "Lunations", "moon_phase(\"Phase\" [, orb])", "bool", "Match New Moon, First Quarter, Full Moon, Last Quarter, etc.", "moon_phase(\"Full Moon\", 6.0)"),
        fdoc("is_day_chart", "Sect", "is_day_chart([chart])", "bool", "True when Sun is above the Ascendant/Descendant horizon.", "is_day_chart(natal)"),
        fdoc("part", "Lots", "part(\"LotName\")", "f64 (0..360)", "Longitude of any of 154 Arabic Parts (e.g. Fortune, Spirit, Eros).", "part(\"Spirit\")"),
        fdoc("star_conj", "Fixed Stars", "star_conj(body, \"StarName\" [, orb])", "bool", "True when body conjuncts propagated star (default 1.5°).", "star_conj(Sun, \"Regulus\", 1.2)"),
        fdoc("count_in_sign", "Aggregates", "count_in_sign(\"Sign\")", "f64", "Count how many of Sun..Pluto share the given sign.", "count_in_sign(\"Capricorn\") >= 4"),
        fdoc("count_in_element", "Aggregates", "count_in_element(\"Element\")", "f64", "Count planets in Fire, Earth, Air, or Water.", "count_in_element(\"Earth\") >= 6"),
        fdoc("count_retrograde", "Aggregates", "count_retrograde()", "f64", "Count how many of Sun..Pluto are currently retrograde.", "count_retrograde() >= 5"),
        fdoc("abs", "Math", "abs(x) / min(a,b) / max(a,b) / round(x [,d])", "f64", "Standard numeric math helpers.", "round(sep(Sun, Jupiter), 2)"),
    ];

    let recipes = vec![
        ScriptRecipeDoc {
            id: "saturn_pluto_capricorn".to_string(),
            title: "Saturn–Pluto in Capricorn (1900–2100)".to_string(),
            description: "Finds every window across two centuries where Saturn conjuncts Pluto inside Capricorn while Jupiter is also present in an Earth sign.".to_string(),
            script: "TITLE \"Saturn-Pluto Conjunctions in Capricorn\"\nCONFIG zodiac = \"tropical\", houses = \"W\", location = \"London, UK\"\n\nSCAN FROM 1900-01-01 TO 2100-12-31 STEP 2d WHERE\n  aspect(Saturn, Pluto, \"conjunction\", 2.0) AND\n  in_sign(Saturn, \"Capricorn\") AND\n  in_element(Jupiter, \"Earth\")\nSELECT sign(Saturn), sign_deg(Saturn), sign(Jupiter), sep(Saturn, Pluto)".to_string(),
        },
        ScriptRecipeDoc {
            id: "grand_stellium_hunt".to_string(),
            title: "Heavy Stelliums + Multi-Retrograde Sky".to_string(),
            description: "Scans 1950–2050 for epochs with >= 4 classical/outer planets packed in the same sign AND >= 4 retrograde planets simultaneously.".to_string(),
            script: "TITLE \"Capricorn/Aquarius Stelliums Under 4+ Retrogrades\"\n\nSCAN FROM 1950-01-01 TO 2050-12-31 STEP 2d WHERE\n  (count_in_sign(\"Capricorn\") >= 4 OR count_in_sign(\"Aquarius\") >= 4) AND\n  count_retrograde() >= 4\nSELECT count_in_sign(\"Capricorn\"), count_in_sign(\"Aquarius\"), count_retrograde()".to_string(),
        },
        ScriptRecipeDoc {
            id: "natal_cross_time_compare".to_string(),
            title: "Cross-Time Natal Transit Audit (2025–2030)".to_string(),
            description: "Defines a natal chart and compares transits across 5 years against natal Saturn, Moon & Sun using qualified aliases (`natal.Saturn`).".to_string(),
            script: "TITLE \"Natal Cross-Time Saturn & Eclipse Audit (2025-2030)\"\nCHART natal = \"1997-04-15 12:00\" @ \"London, UK\"\n\nCOMPARE natal ACROSS FROM 2025-01-01 TO 2030-12-31 STEP 2d WHERE\n  aspect(Saturn, natal.Saturn, 0, 2.0) OR\n  (aspect(Pluto, natal.Sun, \"square\", 1.5) AND moon_phase(\"Full Moon\", 6.0))\nSELECT sign(Saturn), house(Saturn, natal), sep(Saturn, natal.Saturn)".to_string(),
        },
        ScriptRecipeDoc {
            id: "royal_star_retrograde_stations".to_string(),
            title: "Royal Star Conjunctions During Retrograde Stations".to_string(),
            description: "Finds epochs from 2000–2060 where Mars or Jupiter stations within 1.5° of Regulus or Aldebaran.".to_string(),
            script: "TITLE \"Outer Planet Stations Near Regulus / Aldebaran\"\n\nSCAN FROM 2000-01-01 TO 2060-12-31 STEP 2d WHERE\n  (stationary(Jupiter, 0.03) AND star_conj(Jupiter, \"Regulus\", 2.0)) OR\n  (stationary(Mars, 0.05) AND star_conj(Mars, \"Aldebaran\", 2.0))\nSELECT sign(Jupiter), speed(Jupiter), sign(Mars), speed(Mars)".to_string(),
        },
        ScriptRecipeDoc {
            id: "sidereal_lunar_series".to_string(),
            title: "Lahiri Sidereal Full Moon Series (2026)".to_string(),
            description: "Samples every Full Moon across 2026 in Lahiri Sidereal zodiac along with Nakshatra/sign degree & declination OOB status.".to_string(),
            script: "TITLE \"2026 Lahiri Sidereal Full Moons & OOB Check\"\nCONFIG zodiac = \"sidereal:lahiri\", houses = \"W\", location = \"Varanasi, IN\"\n\nSAMPLE FROM 2026-01-01 TO 2026-12-31 STEP 1d WHERE\n  moon_phase(\"Full Moon\", 6.5)\nSELECT sign(Moon), sign_deg(Moon), decl(Moon), oob(Moon)".to_string(),
        },
    ];

    ScriptLanguageGuideDoc {
        version: SCRIPT_LANGUAGE_VERSION.to_string(),
        title: "PARABOLA Script Language Reference".to_string(),
        tagline: "Vectorized multi-century celestial queries, cross-time chart comparisons & `.pcalc.json` case artifacts".to_string(),
        sections,
        functions,
        recipes,
    }
}

fn fdoc(
    name: &str,
    category: &str,
    signature: &str,
    returns: &str,
    description: &str,
    example: &str,
) -> ScriptFunctionDoc {
    ScriptFunctionDoc {
        name: name.to_string(),
        category: category.to_string(),
        signature: signature.to_string(),
        returns: returns.to_string(),
        description: description.to_string(),
        example: example.to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pcalc_calculation_save_encrypt_delete_and_trash_restore_work() {
        use crate::cases::{
            delete_case_calculation_in_dir, export_case_calculation_in_dir, get_case_in_dir,
            import_case_calculation_in_dir, list_trash_in_cases_dir, restore_trash_item_in_cases_dir,
        };
        use std::fs;

        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let tmp = std::env::temp_dir().join(format!("parabola_pcalc_test_{nanos}"));
        let _ = fs::remove_dir_all(&tmp);
        let cases_root = tmp.join("cases");
        fs::create_dir_all(&cases_root).unwrap();

        let script = r#"
            TITLE "Saturn-Pluto 2020 Audit"
            SCAN FROM 2019-11-01 TO 2020-03-01 STEP 2d WHERE
                aspect(Saturn, Pluto, 0, 2.0) AND in_sign(Saturn, "Capricorn")
            SELECT sign(Saturn), sep(Saturn, Pluto)
        "#;

        let (case_rec, calc_rec, created_new) = run_script_and_save_to_case_in_dir(
            &cases_root,
            script,
            None,
            None,
            None,
            Some("Verified historical window"),
            None,
            None,
        )
        .expect("run_script_and_save_to_case succeeds");
        assert!(created_new);
        assert_eq!(case_rec.calculations.len(), 1);
        assert_eq!(calc_rec.format, "parabola-calc-v1");
        assert!(calc_rec.hit_count >= 1);
        assert!(
            cases_root
                .join(&case_rec.id)
                .join("calculations")
                .join(format!("{}.pcalc.json", calc_rec.id))
                .is_file()
        );

        // Selective encryption of calculation item
        crate::vault_crypto::encrypt_vault_item_in_root(
            &tmp,
            "calculation",
            &case_rec.id,
            Some(&calc_rec.id),
            false,
            Some("calc-key-99"),
            None,
            None,
            Some("Saturn-Pluto Audit"),
        )
        .unwrap();
        crate::vault_crypto::lock_vault_item_in_root(
            &tmp,
            "calculation",
            &case_rec.id,
            Some(&calc_rec.id),
        );
        let locked_case = get_case_in_dir(&cases_root, &case_rec.id).unwrap();
        assert!(locked_case.calculations[0].is_locked);
        assert!(locked_case.calculations[0].sections.is_empty());

        crate::vault_crypto::unlock_vault_item_in_root(
            &tmp,
            "calculation",
            &case_rec.id,
            Some(&calc_rec.id),
            Some("calc-key-99"),
            None,
        )
        .unwrap();
        let unlocked_case = get_case_in_dir(&cases_root, &case_rec.id).unwrap();
        assert!(!unlocked_case.calculations[0].is_locked);
        assert!(!unlocked_case.calculations[0].sections.is_empty());

        // Export .pcalc.json to file and re-import as copy
        let pcalc_out = tmp.join("exported.pcalc.json");
        let (_, bytes_written) = export_case_calculation_in_dir(
            &cases_root,
            &case_rec.id,
            &calc_rec.id,
            &pcalc_out.to_string_lossy(),
        )
        .unwrap();
        assert!(bytes_written > 100);
        let with_copy =
            import_case_calculation_in_dir(&cases_root, &case_rec.id, &pcalc_out.to_string_lossy())
                .unwrap();
        assert_eq!(with_copy.calculations.len(), 2);

        // Soft delete to Recovery Bin and restore
        let after_del =
            delete_case_calculation_in_dir(&cases_root, &case_rec.id, &calc_rec.id).unwrap();
        assert_eq!(after_del.calculations.len(), 1);
        let trash = list_trash_in_cases_dir(&cases_root);
        let entry = trash
            .iter()
            .find(|t| t.kind == "calculation" && t.item_id == calc_rec.id)
            .expect("expected trashed calculation");
        restore_trash_item_in_cases_dir(&cases_root, &entry.trash_id).unwrap();
        let restored = get_case_in_dir(&cases_root, &case_rec.id).unwrap();
        assert_eq!(restored.calculations.len(), 2);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn scans_saturn_pluto_capricorn_2020_conjunction() {
        let src = r#"
            TITLE "Saturn-Pluto 2020"
            CONFIG zodiac = "tropical", houses = "W", location = "London, UK"
            SCAN FROM 2018-01-01 TO 2022-12-31 STEP 2d WHERE
                aspect(Saturn, Pluto, "conjunction", 2.0) AND in_sign(Saturn, "Capricorn")
            SELECT sign(Saturn), sign_deg(Saturn), orb(Saturn, Pluto, 0)
        "#;
        let rep = validate_script(src);
        assert!(rep.valid, "diagnostics: {:?}", rep.diagnostics);

        let res = execute_script(src, None, None).expect("scan succeeds");
        assert_eq!(res.title, "Saturn-Pluto 2020");
        assert_eq!(res.format, "parabola-calc-v1");
        assert!(!res.sections.is_empty());
        assert!(res.hit_count >= 1);
        let first_hit = &res.sections[0].rows[0];
        let peak_utc = first_hit.peak_utc.as_deref().unwrap_or("");
        assert!(peak_utc.starts_with("2020-01"), "got peak {peak_utc}");
        let csv = script_result_to_csv(&res);
        assert!(csv.contains("peak_utc"));
        assert!(csv.contains("Capricorn"));
    }

    #[test]
    fn compares_natal_chart_across_time_and_pairwise_charts() {
        let src = r#"
            TITLE "Cross-Time Saturn Return & Synastry"
            CHART morgan = "1997-04-15 12:00" @ (51.5074, -0.1278)
            CHART event = "2026-06-01 12:00" @ (51.5074, -0.1278)

            COMPARE morgan ACROSS FROM 2026-01-01 TO 2026-12-31 STEP 3d WHERE
                aspect(Saturn, morgan.Saturn, 0, 2.0)
            SELECT sign(Saturn), sep(Saturn, morgan.Saturn)

            COMPARE morgan WITH event
            SELECT house(Sun, morgan) AS syn_house
        "#;
        let res = execute_script(src, None, None).expect("compare succeeds");
        assert_eq!(res.sections.len(), 2);
        assert!(
            !res.sections[0].rows.is_empty(),
            "expected Morgan Saturn Return match in 2026"
        );
        assert_eq!(res.sections[1].kind, "chart_comparison");
        assert!(!res.sections[1].rows.is_empty());
    }

    #[test]
    fn sample_aggregates_moon_phase_and_star_conjunction() {
        let src = r#"
            SAMPLE FROM 2020-01-01 TO 2020-04-01 STEP 2d WHERE
                count_in_sign("Capricorn") >= 3 AND moon_phase("Full Moon", 14.0)
            SELECT sign(Moon), count_in_sign("Capricorn"), star_conj(Sun, "Regulus", 2.0)
        "#;
        let res = execute_script(src, None, None).expect("sample succeeds");
        assert_eq!(res.sections[0].kind, "sample_series");
        assert!(!res.sections[0].rows.is_empty());
    }

    #[test]
    fn validation_completions_and_language_guide_work() {
        let bad = validate_script("SCAN FROM 2020-01-01 TO 2010-01-01 WHERE aspect(Saturn, Pluto, 0)");
        assert!(!bad.valid);
        assert!(!bad.diagnostics.is_empty());

        let sc = get_script_completions("aspect", None);
        assert!(sc.iter().any(|c| c.label == "aspect"));
        let ic = get_script_completions("GetChart", Some("intent"));
        assert!(ic.iter().any(|c| c.label == "GetChartAnalysis"));

        let guide = get_script_language_guide();
        assert!(!guide.sections.is_empty());
        assert!(guide.functions.len() >= 25);
        assert!(guide.recipes.len() >= 4);
    }

    #[test]
    fn rejects_subnormal_and_overflow_step_sizes_safely() {
        let subnormal = "SCAN FROM 2020-01-01 TO 2020-01-02 STEP 1e-308 min WHERE aspect(Sun, Moon, 0)";
        assert!(execute_script(subnormal, None, None).is_err());

        let tiny = "SCAN FROM 2020-01-01 TO 2020-01-02 STEP 1e-20 d WHERE aspect(Sun, Moon, 0)";
        let tiny_val = validate_script(tiny);
        assert!(!tiny_val.valid);
        assert!(execute_script(tiny, None, None).is_err());
    }
}
