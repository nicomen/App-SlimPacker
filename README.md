# App::SlimPacker

Fatpack-style bundler with PPI-based minification for standalone Perl scripts.

`slimpack` turns a boot script plus its module tree into a single
self-contained, minified `#!/usr/bin/perl` script:

1. **`fatpack`** (from the App::FatPacker distribution) *traces* the boot script
   to discover which modules it loads, copies their sources into `fatlib/` and
   runs a `Module::CoreList` filter so only non-core modules are bundled.
2. **`slimpack`** (this package) reads every `.pm` under the project `lib/`
   and `fatlib/`, minifies each with `App::SlimPacker::process()`, and emits
   the final script — shebang, `%INC` preamble, minified modules, boot script —
   on stdout.

It is project-agnostic: no search paths or class layouts are baked in.

## Layout

| File | Purpose |
| --- | --- |
| `lib/App/SlimPacker.pm` | The minifier (`process`, `name_gen`, `needs_space`) |
| `bin/slimpack` | CLI bundler that assembles the final script |
| `bin/minify.pl` | Simpler standalone in-place minifier (comments/whitespace only) |
| `t/slimpack.t` | Tests for the minifier |
| `t/cli.t` | End-to-end tests for the `slimpack` CLI |
| `t/minify.t` | Tests for `minify.pl` |
| `legacy/` | The original one-file `pack.pl` bundler and its test, kept for reference |

## Installation

```sh
perl Makefile.PL
make
make test
make install        # installs bin/slimpack to your perl's bin dir
```

Requires `PPI` (not a core module).

## Usage

PAR::Packer `pp` style with perl-binary switches: `-o` names the output
(`chmod +x`'d), and the program comes from a script argument or from
`-m/-M/-e/-E`.

```sh
slimpack [options] script
slimpack [options] -e/-E 'code' [-m/-M module ...]

  script               boot script to bundle (ignored when -e/-E is given)
  -m module            use module with no imports  (like perl -m)
  -M module[=list]     use module, optional import list or version (like perl -M)
  -e CODE              code to bundle; may be repeated  (like perl -e)
  -E CODE              same, but enables all features  (like perl -E)
  -o, --output FILE    write the bundled script to FILE and chmod +x
                       (default a.out; use '-' for stdout)
  --lib DIR            project .pm sources  (default lib)
  --fatlib DIR         fatpacked core-module tree  (default fatlib)
  --no-minify          bundle modules and boot program verbatim
  --no-inline-plugins  keep Module::Pluggable as a runtime dependency
```

Module discovery still scans `--lib`/`--fatlib`, so modules referenced by `-M`
are only bundled if their `.pm` files are in those trees (e.g. after running
the `fatpack trace ... tree` pipeline); like perl, counterparts already present
on the target system work either way.

Examples:

```sh
# from this repo root, bundling a host project's boot script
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
* renames `my`/`local` variables to short names (`a`, `b`, ... `aa`, ...) to
  shrink the source — skipping names used inside strings, regexes, heredocs,
  `<...>` readlines and backticks, plus `%KEEP` names, ALL_CAPS names and
  single-character names. Pass `rename => 0` to disable renaming.

Because variable renaming can silently break code, the test suite pinpoints
every edge case. Bundlers typically run `slimpack` with `rename` disabled for
`fatlib/` (core modules must not be touched) and enabled for `lib/`.

## Running the tests

```sh
perl Makefile.PL
make test
```