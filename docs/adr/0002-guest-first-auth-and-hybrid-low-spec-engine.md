# Guest-First Auto-Provisioned Auth and Hybrid Low-Spec Engine Architecture

We supersede the static three-key `X-ChessMind-Key` (`u1/u2/u3`) header requirement with automatic zero-config Guest Sessions that upgrade losslessly into Email/Password ChessMind Accounts via deterministic union merge, paired with a Cloud-First / Throttled-Offline engine pipeline (`libmultistockfish_light.so` bundled in both Flutter and .NET MAUI under a lazy 1-thread, 16 MB Hash power governor) and local SQLite indexing. Static developer keys left fresh installs disconnected from `https://chess.digitbox.tech` and forced weak tablets to run multi-threaded local search and `.gz` RAM decompression on startup.

## Considered Options

- **Static pre-shared `X-ChessMind-Key` headers**: Rejected because every fresh install starts unconfigured, confuses players with developer credentials, and cannot scale to real user accounts.
- **Mandatory sign-up wall before play**: Rejected because offline-first play and instant onboarding are core product requirements.
- **Guest-First bearer tokens + optional Email/Password account merge (Chosen)**: Connects to the server out-of-the-box with zero user input, works offline seamlessly, and merges progress losslessly when signing in across tablet and phone.
