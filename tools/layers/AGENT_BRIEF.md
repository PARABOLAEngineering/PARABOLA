# Untangling the core: shared brief for the three layer agents

The Rust core (`src/`, one crate, ~119k lines) is one 57-module dependency cycle.
We are making the module graph a DAG that respects four layers, so each layer can
then become its own crate:

    base  <-  astro  <-  store  <-  app        (arrows: "is used by")

`tools/layers/layers.toml` says which module is in which layer.
`python3 tools/layers/check_layers.py` lists every violation:
- `UP` lines: a module uses a module in a higher layer.
- `CYCLE` lines: modules that reach each other.

## Rules

1. **No behaviour change.** Move code; don't rewrite it. Same logic, same numbers,
   same JSON. Astronomy and astrology results must be bit-for-bit identical.
2. **Keep public paths working.** When you move a public item, leave
   `pub use new::path::Item;` at the old location, so FFI, intents, the CLI and
   Flutter-facing JSON are unaffected. A re-export in a higher layer pointing down is
   fine. (These re-exports go away later, in the crate split.)
3. **How to break an edge**, in order of preference:
   - **Move the item down.** If a low module needs a type or helper that lives in a
     high module, move that item to the lowest layer that makes sense: an existing
     module, or a new small one such as `src/fsutil.rs` (base) or
     `src/chart_model.rs` (astro). Leave a re-export behind.
   - **Move the caller up.** If a low module has a convenience function that calls
     something high (for example it calls the whole-chart builder or the intent
     dispatcher), move that function to the high module, or make it take the computed
     value as a parameter.
   - **Invert with a hook.** Last resort, only for genuine call-backs (for example the
     store running a script). Use a `OnceLock<fn(...)>` registered at startup by the
     higher layer. Use plain data in the signature (`&str`, `serde_json::Value`, or a
     type from a lower layer).
4. **Tests count too.** A `#[cfg(test)]` block in a low module that uses a high module
   must move into the high module's tests. After the crate split, a lower crate's tests
   can't see a higher crate.
5. **Macros count too.** `$crate::intent::...` inside a macro defined in a low module
   is an upward use. Move the macro to the layer whose items it uses.
6. **Stay in your files.** Edit only the files your assignment lists, plus:
   - new files you create;
   - `src/lib.rs`, only to add `pub mod` lines;
   - a one-line `pub use` re-export, or the removal of a moved item, in someone
     else's file, when you move an item out of it.

   Note every cross-ownership edit in your report.
7. **Don't touch** `tools/layers/layers.toml`, except to add a new module you created
   to the right layer. Don't touch `Cargo.toml`, the build scripts, or Flutter.
8. **Clean-room rule:** never read or copy Swiss Ephemeris source. Not relevant to
   moving code, but absolute.

## Build and verify (in your worktree)

Use `export CARGO_BUILD_JOBS=3`. Three agents share the machine, and the user capped
cargo at 8 cores.

- `cargo check --all-targets`, with zero new warnings.
- `cargo check --lib --no-default-features`, with zero new warnings.
- `cargo test --lib`, with all 278 tests passing (1 ignored). Use the dev profile, not
  `--release`.
- `cargo clippy --all-targets 2>&1 | grep -c '^error'`, no higher than at the start
  (record it first).
- `python3 tools/layers/check_layers.py`: every `UP` line from your layer and every
  cycle edge inside your layer is gone.

Commit on your branch in small commits, one edge or one group of edges each, with
messages like `untangle(astro): vedic takes a computed chart instead of building one`.
End every commit message with:

    Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>

Don't push. Don't merge. Don't switch branches.

## Report

When finished, report:
- what you moved where;
- every cross-ownership edit;
- edges you couldn't break, and why;
- the checker output for your layer;
- test, check and clippy results.
