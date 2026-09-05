# App::SlimPacker

Fatpack-style bundler with PPI-based minification for standalone Perl scripts.

`slimpack` turns a boot script plus its module tree into a single
self-contained, minified `#!/usr/bin/perl` script. By default it runs the whole
`fatpack` pipeline internally (via `App::FatPacker`'s methods):

1. **trace** the boot script to discover which modules it loads,
2. **drop** core modules with a `Module::CoreList` filter,
3. **resolve** the surviving modules' `.packlist` files,
4. **copy** their sources into a temporary `fatlib/`,
5. **minify** each reachable `.pm` from `lib/` plus every `.pm` from `fatlib/`
   with `App::SlimPacker::process()`, and emit the final script — shebang,
   `%INC` preamble, minified modules, boot script.

Each step is also available as its own subcommand (see Usage). It is
project-agnostic: no search paths or class layouts are baked in.

## Layout

| File | Purpose |
| --- | --- |
| `lib/App/SlimPacker.pm` | The minifier (`process`, `name_gen`, `needs_space`) and bundling helpers |
| `bin/slimpack` | CLI bundler that assembles the final script |
| `t/minify.t` | Tests for the minifier (whitespace rules, variable renaming) |
| `t/deps.t` | Tests for dependency finding (`module_deps`, plugin inlining, `perl_switches`) |
| `t/bundle.t` | End-to-end tests for the `bundle` subcommand |
| `t/cli.t` | Tests for subcommand dispatch (`pack`, `trace`, `packlists-for`, `tree`, `bundle`) |

## Installation

```sh
perl Makefile.PL
make
make test
make install        # installs bin/slimpack to your perl's bin dir
```

Requires `PPI`, `App::FatPacker` and `Module::CoreList` (none are core modules).

## Usage

By default `slimpack` runs the whole fatpack pipeline internally (calling
`App::FatPacker`'s methods, no shelling out): trace the boot script, drop core
modules via `Module::CoreList`, resolve their `.packlist` files, copy the
sources into a temporary `fatlib/`, then minify and emit the standalone script.
Each step is also exposed as a subcommand with the same arguments as `fatpack`:

```sh
slimpack [OPTIONS] [COMMAND] [ARGS]

# default 'pack' — full pipeline
slimpack [OPTIONS] script
slimpack [OPTIONS] -e/-E 'code' [-m/-M module ...]

# individual steps (fatpack-compatible args)
slimpack trace        [--to=FILE|--to-stderr] [--use=MODULE] script
slimpack packlists-for MODULE...
slimpack tree         [PACKLIST ...]
slimpack bundle       [OPTIONS] script          # minify+bundle only (--lib/--fatlib)

  script               boot script to bundle (ignored when -e/-E is given)
  -m module            use module with no imports  (like perl -m)
  -M module[=list]     use module, optional import list or version (like perl -M)
  -e CODE              code to bundle; may be repeated  (like perl -e)
  -E CODE              same, but enables all features  (like perl -E)
  -o, --output FILE    write the bundled script to FILE and chmod +x
                       (default a.out; use '-' for stdout)
  --lib DIR            project .pm sources  (default lib)
  --fatlib DIR         fatpacked core-module tree  (default fatlib; pack uses a temp one)
  --no-minify          bundle modules and boot program verbatim
  --no-inline-plugins  keep Module::Pluggable as a runtime dependency
  --bundle-lib-all     include every .pm under --lib, even if not referenced
                       from the boot program (default: only statically-reachable
                       lib modules are bundled; fatlib is always fully included)
```

Module discovery resolves the static dependency tree from `--lib` and fully
includes what `pack` collected into `fatlib`, so modules referenced by `-M` or
by `use base`/`use parent` are only bundled if their `.pm` files are in those
trees; like perl, counterparts already present on the target system work either
way. Pass `--bundle-lib-all` to include every `.pm` under `--lib` regardless.

Examples:

```sh
# from this repo root, bundling a host project's boot script (full pipeline)
perl -Ilib bin/slimpack -o myapp bin/boot

# a one-liner program, pp/perl style
slimpack -o myapp -M List::Util=sum -e 'print sum(1..100)'
slimpack -o myapp -E 'say reverse qw(b a c)'
slimpack -o myapp -M strict bin/myapp          # -M also applies to scripts
```

### Module::Pluggable inlining

If the boot script contains `use Module::Pluggable(...)`, `slimpack` reads the
`search_path` from its arguments and inlines the matching plugin classes into
the `plugins()` call, so `Module::Pluggable` never needs to load at runtime.
This is on by default; disable with `--no-inline-plugins`. Boot scripts without
`Module::Pluggable` are unaffected.

## The minifier

`App::SlimPacker::process` does PPI-based minification:

* strips comments and POD,
* collapses blank lines and intra-line whitespace,
* renames `my` variables to short names (`a`, `b`, ... `aa`, ...) to
  shrink the source — skipping names used inside strings, regexes, heredocs,
  `<...>` readlines and backticks, plus `%KEEP` names, ALL_CAPS names and
  single-character names. `local`/`our` declarations are left untouched
  (they may be package globals read via `$PKG::name`). Pass `rename => 0`
  to disable renaming.

Because variable renaming can silently break code, the test suite pinpoints
every edge case. Bundlers typically run `slimpack` with `rename` disabled for
`fatlib/` (core modules must not be touched) and enabled for `lib/`.

## Fatpack vs SlimPacker

Both tools pack a program into a single file; the difference shows up on a
real project. Packing the `cpm` client (v1.1.5; Debian Bookworm, perl
5.40.1, deps installed partly via the distro, partly by hand):

| | `fatpack pack` | `slimpack` |
| --- | --- | --- |
| size | 386 KB | 488 KB |
| lines | 13,906 | 123 |
| modules inlined | 41 | 109 |
| complete | no — 7 used modules missing | yes |

`fatpack` resolves modules by `.packlist` file only, so the seven modules `cpm`
loads but that were installed without a packlist (`Proc::ForkSafe`,
`File::Which`, `File::HomeDir`, `Archive::Zip`, `CPAN::02Packages::Search`,
`Parallel::Pipes::App`, `IPC::Run3`) are silently left out — the smaller
bundle is simply incomplete. `slimpack` falls back to the modules' original
`@INC` locations, bundles them too, and minifies the result from 13,906 lines
to 123. With a flat library (`File::pushd`, `File::Slurp`, `List::MoreUtils`),
`fatpack pack` emits a 1 KB stub with no modules inlined at all; `slimpack`
produces a working 34 KB script.

Exact sizes depend on each system's module set, but the completeness gap does
not.

## Running the tests

```sh
perl Makefile.PL
make test
```