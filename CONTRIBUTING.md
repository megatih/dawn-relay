# Contributing to Dawn Relay

Start with the [build guide](docs/development.md) and [test instructions](docs/testing.md). For gameplay changes, describe what a player will see, the mission or mode involved and how to reproduce the behavior.

- Keep simulation rules independent of the window. Pass elapsed time and input into the simulation, and cover boundary cases with fixed time steps and seeded randomness.
- Add Blood tests beside the code they exercise. Run `blood check` and `blood test` after each edit. Use `blood test -k pause` to focus on a behavior.
- Follow the [repository style](AGENTS.md). Keep generated builds, personal saves, credentials and raw captures out of Git.
- For artwork or audio, include its source, generation steps and reuse terms. Contribute only material you can share under the [MIT license](LICENSE).
- Run `./script/verify.sh` before submitting. For a visible change, include a screenshot or short clip and note the Mac model, macOS version and display settings.

Use a short imperative commit subject. In your pull request, link relevant issues and list the checks you ran. Report sensitive issues through the [security policy](SECURITY.md).
