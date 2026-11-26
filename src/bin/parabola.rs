use clap::Parser;

fn main() {
    parabola::ensure_ephe_blob_mounted();
    if std::env::args_os().len() > 1 {
        let cli = parabola::commands::Cli::parse();
        parabola::dispatcher::dispatch(cli);
    } else {
        parabola::cli::run_cli();
    }
}
