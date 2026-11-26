use parabola::commands;
use parabola::dispatcher;

use clap::Parser;
use commands::Cli;

fn main() {
    laminar_one::ensure_ephe_blob_mounted();
    let cli = Cli::parse();
    dispatcher::dispatch(cli);
}
