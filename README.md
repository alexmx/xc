# xc

**The task runner for Xcode projects.** Tame `xcodebuild` *and* run every project task (build, test, lint, codegen, release) from one `xc.yaml`.

<p align="center">
<img width="700" alt="hero" src="https://github.com/user-attachments/assets/57f2944d-2df2-4b89-9208-de01e9e5660e" />
</p>

Think `make` or `just`, but it natively understands schemes, destinations, SwiftPM packages, and xcodebuild.

```bash
# Before
xcodebuild build \
  -workspace App.xcworkspace \
  -scheme App \
  -configuration Release \
  -destination "platform=iOS Simulator,name=iPhone 17 Pro" \
  -derivedDataPath ./DerivedData

# After
xc build:release
```

## Why xc?

xc does two jobs in one tool:

**Tames xcodebuild.** Short `build:release` / `test:ci` variants instead of flag strings, `sim`/`mac` aliases instead of destination specs, readable xcbeautify output by default, and [test runs that end with what failed and where](#test-results).

**Runs your project tasks.** Wrap `swiftlint`, `swiftformat`, `tuist generate`, or any shell command as a first-class task, with the same variants, hooks, and `--dry-run` as a build. Chain tasks with [`steps:`](#steps) (say, a `gate` of lint, build and test) and get a per-step timing summary. `xc list` is a self-documenting menu of every command in the repo.

One `xc.yaml`, shared by the whole team, portable across machines and CI with `${VAR}` interpolation.

## Installation

### Homebrew

```bash
brew install alexmx/tools/xc
```

### Mise

```bash
mise use --global github:alexmx/xc
```

## Quick Start

```bash
cd your-xcode-project

xc init            # auto-detects your project, generates xc.yaml
xc build           # build with defaults
xc test            # run tests
xc build:release   # switch to release in one word
xc doctor          # verify everything is set up correctly
```

## Configuration

One `xc.yaml` at your project root defines every command, builds and tasks alike:

```yaml
workspace: App.xcworkspace

destinations:                          # short names for long -destination strings
  sim: "platform=iOS Simulator,name=${IOS_SIMULATOR:-iPhone 17 Pro}"
  mac: "platform=macOS"

defaults:                              # applied to every command
  scheme: App
  configuration: Debug
  destination: sim

commands:
  build:
    hooks: { pre: "tuist generate" }   # a step to run before building
    variants:
      release: { configuration: Release }
  test:
    scheme: AppTests
    variants:
      ci:
        result-bundle-path: "./build/tests.xcresult"
        extra-args: ["-enableCodeCoverage", "YES"]
  archive: { configuration: Release, archive-path: "./build/App.xcarchive" }
  clean: {}
  lint:                                # a `run:` field makes it a shell task
    run: "swiftlint lint --quiet"
    variants:
      fix: { run: "swiftlint lint --fix" }
```

That single file gives you:

```bash
xc build           # debug build (runs tuist generate first)
xc build:release   # release build
xc test:ci         # tests with coverage + result bundle
xc archive         # release archive
xc lint:fix        # autofix lint
xc list            # the whole catalog, self-documenting
```

Commands without a `run:` field become `xcodebuild` invocations; commands with one are shell tasks. Both share variants, hooks, env vars, and the `xc list` catalog.

## CLI Reference

```
xc [<member>/]<command>[:<variant>] [options] [-- extra-xcodebuild-args...]
```

| Command | |
|---------|---|
| `xc <command>` | Run a configured command |
| `xc <member>/<command>` | Run a command in a nested member project |
| `xc list` | Show available commands, variants, and members |
| `xc init` | Generate `xc.yaml` from your project |
| `xc doctor` | Validate setup and diagnose issues; exits 1 if a check fails, so it can gate CI |
| `xc destinations` | List available simulators and platforms |

| Option | |
|--------|---|
| `--dest <name>` | Override destination by name or raw string |
| `--raw` | Skip xcbeautify, show raw xcodebuild output |
| `-v`, `--verbose` | Print the resolved xcodebuild invocation |
| `--dry-run` | Print the command without executing it |
| `-C`, `--directory <dir>` | Run as if in `<dir>`, using its `xc.yaml` |
| `--all` | Run the command in the root project and every member |
| `--members <names>` | Run the command in the listed members (comma-separated) |
| `--continue` | Keep going after a failure: a failed member when fanning out, or a failed step in a `steps:` command |
| `--version` | Show version |

```bash
xc test --dest mac                             # test on macOS
xc build --dry-run                             # inspect without running
xc test --raw -- -enableAddressSanitizer YES   # raw output + extra flags
```

## Configuration Guide

### Variants

A variant inherits its command and overrides only what it names:

```yaml
commands:
  build:
    configuration: Debug
    variants:
      release: { configuration: Release }   # flip one field
      core:    { scheme: Core }              # swap the scheme
```

### Named destinations

Alias long `-destination` strings; pass a list to run several at once:

```yaml
destinations:
  sim: "platform=iOS Simulator,name=iPhone 17 Pro"
  mac: "platform=macOS"
commands:
  test: { destination: [sim, mac] }   # test on both
```

Run `xc destinations` to see what's installed.

### Script commands

A `run:` field runs shell instead of xcodebuild. That's what turns xc into a task runner. Script commands take variants, hooks, extra-args, and `--dry-run` like any build, and share the `xc list` catalog:

```yaml
commands:
  generate: { run: "tuist generate" }
  loc:      { run: "find Sources -name '*.swift' | xargs wc -l | tail -1" }
```

### Steps

A `steps:` command runs other commands in order, each exactly as `xc <step>` would, and stops at the first failure. Steps use the command-line syntax, so variants (`build:release`) and members (`core/test`) work:

```yaml
commands:
  gate:
    steps: [lint, build:release, test]
```

Each step gets an `==> step` header, then a summary shows how long each one took:

```
✓ lint            2.1s
✓ build:release  41.3s
✗ test           12.8s  Command 'test' exited with code 1.
Error: Step 'test' failed.
```

`--continue` runs every step and lists all failures; `--raw`, `-v`, `--dest` and `--dry-run` apply to each step. The whole chain is checked before anything runs, so an unknown step or a loop fails up front. A steps command only lists commands: it can't also set `run:` or xcodebuild settings, and takes no arguments after `--`. Its `hooks` run once around the whole chain.

### Any xcodebuild action

A command with no `run:` passes its name to `xcodebuild` as the action, so any action works, not just `build`/`test`/`clean`/`archive`:

```yaml
commands:
  build-for-testing: {}                          # compile once
  test-without-building: { test-plan: Smoke }     # then re-run without rebuilding
  analyze: {}
```

### Test results

`test` and `test-without-building` end with the number of tests that ran and, after a failure, every failed expectation with its file and line:

```
✗ 2 failed, 1,554 passed, 2 skipped
AppTests/CartTests/total()
  CartTests.swift:42: Expectation failed: cart.total == 30
    cart.total → 20
AppTests/parses(input:) with "1,5"
  ParserTests.swift:18: Caught error: ParserError.separator
Results: /var/folders/…/xc-test-….xcresult
Error: xcodebuild exited with code 65.
```

A test counts once, however many destinations it ran on; a failure names its devices when there were several. The same failure repeated, say in a loop, is listed once with `(3 times)`.

**A run without any tests fails.** xcodebuild reports success when `-only-testing` matches nothing; xc exits 1 with `No tests ran`. Swift Testing names need their parentheses and argument labels, as the failure list prints them:

```bash
xc test -- '-only-testing:AppTests/CartTests/total()'
```

xc reads the results from a temporary result bundle, kept only when the run fails (`open` it in Xcode for logs and attachments). Each test run clears out the older ones: the 5 newest stay, and any from the last hour. Set `result-bundle-path` to always keep it, at a path of your own; xcodebuild won't replace a bundle that's already there. Either way, the run isn't listed in Xcode's Report navigator.

`run:` commands such as `swift test` print their own results.

### Swift packages

A SwiftPM package has no `.xcodeproj`/`.xcworkspace`, so omit both `project` and `workspace` and xc drives the `Package.swift` in the current directory. Use `run: "swift build"` / `"swift test"` for the toolchain, or set `scheme:` + `destination:` to build the package with xcodebuild (for simulators or other platforms). See [`Examples/Package`](Examples/Package).

### Monorepos & members

Register nested projects as **members** of a root `xc.yaml` and drive them from the repo root. Each member stays a standalone `xc.yaml` that still works on its own:

```yaml
members:
  core: Packages/Core
  network: Packages/Network
```

```bash
xc -C Packages/Core test     # run in any directory's xc.yaml (no registration needed)
xc core/build:release        # member/command:variant
xc test --all                # run `test` in the root and every member that defines it
xc build --all --continue    # don't stop at the first failure
```

`--all` runs the command in the root project and every member; `--members core,network` limits it to the named members (root excluded). Fan-out runs sequentially, skips targets that don't define the command, and is fail-fast unless `--continue`. `xc list` and `xc doctor` are member-aware. Members are one level deep and inherit nothing from the root; use the [global config](#global-config) for cross-project defaults. See [`Examples/Monorepo`](Examples/Monorepo).

### Environment variables

`${VAR}` and `${VAR:-default}` expand in every value of the project, member and global configs (keys such as command or destination names stay literal):

```yaml
destinations:
  sim: "platform=iOS Simulator,name=${IOS_SIMULATOR:-iPhone 17 Pro}"
```

```bash
IOS_SIMULATOR="iPhone SE" xc test   # override from env
```

`${XC_ROOT}` is built in: the absolute path of the folder holding the `xc.yaml` being run (a member's own folder inside a member), wherever xc was started from. Use it for paths that must be absolute, such as `SYMROOT` for a Swift package, which resolves relative paths against its own folder:

```yaml
commands:
  build:
    variants:
      release:
        configuration: Release
        extra-args: ["SYMROOT=${XC_ROOT}/Build"]
```

`XC_ROOT` is also exported to xcodebuild, `run:` scripts and hooks, and it overrides any `XC_ROOT` already in the environment. xcodebuild commands run without a shell, so `extra-args` reach xcodebuild as-is; use `${XC_ROOT}` rather than `$PWD`, which is wherever xc was started.

### Hooks

`pre`/`post` shell steps on any command. A variant overrides them, or disables them with `hooks: {}`:

```yaml
commands:
  build:
    hooks: { pre: "swiftlint lint", post: "say 'build complete'" }
```

### Resolution order

Settings layer most to least specific: **CLI flags → variant → command → project `defaults` → global config**.

### Global config

`~/.config/xc/config.yaml` holds cross-project `defaults` and `settings`:

```yaml
defaults:
  destination: "platform=iOS Simulator,name=iPhone 17 Pro"
settings:
  formatter: xcbeautify   # or "xcbeautify --disable-logging", xcpretty, raw
  verbose: false
```

`formatter` is any shell command xcodebuild output is piped through; `raw` (or `--raw` on a single run) disables it. `verbose: true` prints each resolved command before running it, as `-v` does. A project `xc.yaml` can set its own `settings` block to override the global one.

### Config reference

**Root fields:** `project` *or* `workspace` (mutually exclusive), `destinations`, `defaults`, `commands` (required), `settings`, `members`.

| Command field | Type | Description |
|-------|------|-------------|
| `run` | string | Shell script (makes this a script command) |
| `scheme` | string | Xcode scheme |
| `configuration` | string | Build configuration |
| `destination` | string or list | Destination name(s) or raw string(s) |
| `xcconfig` | string | Path to `.xcconfig` file |
| `test-plan` | string | Test plan (test commands only) |
| `result-bundle-path` | string | Where to keep the [result bundle](#test-results) (test commands only); must not exist yet |
| `derived-data-path` | string | Custom derived data path |
| `archive-path` | string | Archive path (archive command only) |
| `extra-args` | list | Additional xcodebuild arguments |
| `hooks` | object | `pre` and `post` shell commands |
| `variants` | map | Named variant overrides |
| `steps` | list | Other commands to run in order (makes this a steps command) |

## Diagnostics

`xc doctor` validates your setup; `xc list` prints the command catalog:

```
$ xc doctor
  OK    xc.yaml
  OK    Workspace    App.xcworkspace
  OK    Scheme: App
  OK    Dest: sim    iPhone 17 Pro
  OK    xcbeautify

$ xc list
  build
    :release   configuration: Release
  test         scheme: AppTests
    :ci        result-bundle-path: ./build/tests.xcresult, extra-args: -enableCodeCoverage YES
  lint         $ swiftlint lint --quiet
    :fix       $ swiftlint lint --fix
```

## Use with AI agents

A skill guide for agents driving xc lives at [`skills/use-xc/SKILL.md`](skills/use-xc/SKILL.md). Install it with [Skillman](https://github.com/alexmx/skillman):

```bash
skillman install github.com/alexmx/xc
```

## License

MIT
