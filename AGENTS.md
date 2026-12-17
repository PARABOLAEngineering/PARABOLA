PARABOLA is a FOSS astrology app for all platforms 
Structurally, it is composed of four layers
the core: (internally named Laminar One)
This layer is Laminar One, an original pure-Rust ephemeris engine optimized with vectorized math and a Rust parallelization harness. it is intended to be able to pull massive amounts of astrological data at once, powering unprecedented depths of analysis
the daemon: (internally named the aphelion daemon) this process is PARABOLA's intent bus; it also logs and monitors PARABOLA's internal state, enabling debugging, self-repair, and more. when any new function is added, it should have an entry in the intent bus-- a single string that can be called by the GUI, CLI, or a script or plugin. all PARABOLA functions, internal and external, should be wrapped in one of these intents, from core to GUI-- this will enable next-gen features later on, including session restoration or even controlling the GUI via scripting. 
the CLI: written in Rust, PARABOLA's CLI is both a standalone app and a fallback for desktop PARABOLA in the unforeseen case of GUI failure. it should always have as many features as the GUI version, although presentation will necessarily be different in the interface.
the GUI: although built in Flutter, PARABOLA is intended to be modular, compatible with any GUI someone wants to make for it. nonetheless, beautiful and intuitive interfaces are always necessary; the user must be able to easily perform even advanced app usage under the worst conditions. docs/PRIMAL_COMPUTING.md is canonical for the interface: the mood is intense focus and wonder, and its criteria (F1-F8, W1-W6) apply to every change a user can see

overall, maximum speed and resource efficiency, robust architecture and user experience are always top priority.
