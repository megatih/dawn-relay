# Repository Guidelines

## Project Structure

This native macOS game uses Blood. Keep the package organized as follows.

- Keep `package.blood` and the entry point `main.blood` at the root.
- Put simulation rules in `game/`, screens and interface input in `ui/`, scene assembly in `renderer/`, and Metal shaders in `shaders/`. The AppKit window, native input, audio and GPU host live in `native/host.m`. Pass input and elapsed time into the simulation so tests can advance a frame without opening a window.
- Place tests beside their implementation, pairing files such as `game/movement.blood` and `game/movement_tests.blood`.
- Store artwork in `assets/images/` and music in `assets/audio/`. Sound effects are synthesized in `game/audio.blood`.

## Blood Workflow

Use the installed Blood skill at `~/.blood/default/share/skill/SKILL.md`. Run `blood guide` for syntax and core laws, `blood guide std` for typed standard library signatures, and `blood guide list` for all topics. Consult `blood guide ui` for native window and event handling.

Run these commands from the package root:

- Run both `blood check` and `blood test` after every edit. They automatically sync disk changes, check the package, and run tests.
- Use `blood run` to launch the game and verify input, resizing, and rendering on macOS.
- Run `blood lint` before submitting changes and `blood build` to compile the native executable.

## Coding Style

Indent with four spaces. Write one statement per line and omit trailing semicolons. Use `snake_case` for files, functions, and fields, and `UpperCamelCase` for types and enum variants. Mark visibility with `pub` or `priv`. Parameters borrow by default. Use `mut` for exclusive access and `move` to transfer ownership.

## Testing

Use Blood’s built-in `test` blocks and `assert`. Name tests for observable behavior, such as `test "pause freezes movement"`. Run `blood test -k pause` to focus on that behavior. Cover changed rules, boundary cases, and bug reproductions. Use fixed time steps and seeded randomness for repeatable gameplay tests.

## Commits and Pull Requests

Use short imperative subjects such as `Clamp player movement at window edges`. Describe the gameplay impact, link relevant issues, and list the checks you ran. Include a screenshot or short recording for visible changes.
