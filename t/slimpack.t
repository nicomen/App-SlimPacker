#!/usr/bin/perl
use strict;
use warnings;
use Test::More;
use FindBin;

use lib "$FindBin::Bin/../lib";
use App::SlimPacker qw(process name_gen needs_space perl_switches plugin_search_paths inline_plugins module_deps);

# ── perl_switches: -m / -M / -e / -E → program text ───────────────────────
{
    is perl_switches(['Foo'], [], [], []), "use Foo ();\n", '-m Foo → use Foo ();';
    is perl_switches([], ['Foo'], [], []), "use Foo;\n",    '-M Foo → use Foo;';
    is perl_switches([], ['Foo=bar,baz'], [], []), "use Foo qw(bar baz);\n", '-M Foo=bar,baz → use Foo qw(bar baz);';
    is perl_switches([], ['Foo=5.010'], [], []), "use Foo 5.010;\n", '-M Foo=5.010 → use Foo 5.010;';
    is perl_switches([], ['5.010'], [], []), "use 5.010;\n", '-M 5.010 → use 5.010;';
    is perl_switches([], [], ['print 1;'], []), "print 1;\n", '-e CODE → code';
    is perl_switches([], [], [], ['say q(hi);']), "use feature qw(:all);\nsay q(hi);\n", '-E CODE → feature on + code';
    is perl_switches([], ['List::Util=sum'], ['print sum(1,2);'], []),
       "use List::Util qw(sum);\nprint sum(1,2);\n", '-m/-M before -e code';
}

# ── plugin_search_paths ───────────────────────────────────────────────────
{
    my $p = plugin_search_paths('use Module::Pluggable (search_path => q{App::Foo});');
    is_deeply $p, { 'App::Foo' => 1 }, 'scalar search_path found';
    $p = plugin_search_paths(q{use Module::Pluggable (search_path => ['A::B','C::D'], require => 1);});
    is_deeply $p, { 'A::B' => 1, 'C::D' => 1 }, 'arrayref search_path found';
    $p = plugin_search_paths(q{use Module::Pluggable (search_path => "Dbl::Quoted");});
    is_deeply $p, { 'Dbl::Quoted' => 1 }, 'double-quoted search_path found';
    $p = plugin_search_paths('use Module::Pluggable (search_path => [q{Foo::A}, "Foo::B", q{Baz::C}]);');
    is_deeply $p, { 'Foo::A' => 1, 'Foo::B' => 1, 'Baz::C' => 1 }, 'arrayref with mixed quote styles';
    $p = plugin_search_paths('print 1;');
    is_deeply $p, {}, 'no Module::Pluggable → empty';
    $p = plugin_search_paths('use Module::Pluggable (inner => 1);');
    is_deeply $p, {}, 'Module::Pluggable without search_path → empty';
}

# ── inline_plugins ─────────────────────────────────────────────────────────
{
    my $classes = {
        'App::Foo::A'        => 1,
        'App::Foo::B'        => 1,
        'App::Foo::Deep::C'  => 1,   # nested → not a plugin (one level deep)
        'App::Bar::X'        => 1,
    };
    my $boot = 'use Module::Pluggable (search_path => q{App::Foo});' . "\n" . 'my @p = plugins();';
    my $out = inline_plugins($boot, $classes);
    like $out, qr/\(\s*"App::Foo::A","App::Foo::B"\s*\)/, 'search_path inlined, sorted, one level only';
    unlike $out, qr/Module::Pluggable/, 'use Module::Pluggable removed';
    unlike $out, qr/App::Foo::Deep::C/, 'nested class not inlined';
    like $out, qr/my \@p = /, 'rest of program preserved';
    my $ary = inline_plugins('use Module::Pluggable (search_path => [q{App::Foo}, q{App::Bar}]);' . "\n" . 'my @p = plugins();', $classes);
    like $ary, qr/"App::Bar::X"/,     'arrayref search_path matches both namespaces';
    like $ary, qr/"App::Foo::A"/,     'arrayref search_path matches both namespaces';
    like $ary, qr/require "App\/Foo\/A\.pm";/, 'inlined plugin gets a require to load it';
    like $ary, qr/require "App\/Foo\/B\.pm";/, 'each inlined plugin gets its own require';
    is inline_plugins('print 1;', $classes), 'print 1;', 'no Module::Pluggable → unchanged';
    my $kept = inline_plugins('use Module::Pluggable ();' . "\n" . 'my @p = plugins();', $classes);
    like $kept, qr/Module::Pluggable/, 'no search_path → Module::Pluggable kept';
    like $kept, qr/plugins\(\)/,       'no search_path → plugins() untouched';
}

# ── name_gen ──────────────────────────────────────────────────────────────
is name_gen(0),  'a',  'name_gen(0) = a';
is name_gen(1),  'b',  'name_gen(1) = b';
is name_gen(25), 'z',  'name_gen(25) = z';
is name_gen(26), 'aa', 'name_gen(26) = aa';
is name_gen(27), 'ab', 'name_gen(27) = ab';

# ── process: comment + POD stripping ──────────────────────────────────────
{
    my $out = process("use strict;\n# comment\nmy \$foo = 1;\n=head1 DOC\n=cut\nprint \"\$foo\\n\";\n");
    unlike $out, qr/comment/, 'comments stripped';
    unlike $out, qr/=head1/,  'POD stripped';
    like $out, qr/\$foo/,     'code preserved';
}

# ── process: whitespace stripping ─────────────────────────────────────────
{
    my $src = "use strict;\n\n\nuse warnings;\n";
    my $out = process($src);
    unlike $out, qr/\n\n/, 'blank lines collapsed';
}

# ── process: `use Foo VERSION (LIST)` keeps the space before the paren ────
# `use Foo 5.57(qw/x/)` (no space) is a Perl syntax error.
{
    my $src = "use Exporter 5.57   (qw/import/);\n1;\n";
    my $out = process($src);
    like $out, qr/5\.57 \(/, 'space preserved between VERSION and (LIST)';
    ok eval $out, 'minified use VERSION(LIST) still compiles';
}

# ── process: newline-split postfix `if` keeps a space before the keyword ──
# `push @x, $path\n  if $cond` must not become `$pathif$cond`.
{
    my $src = "my (\@dirs, \$path);\npush \@dirs, \$path\n  if \$path =~ /x/;\n1;\n";
    my $out = process($src);
    unlike $out, qr/\$pathif/, 'no bare-var/keyword merge across a newline';
    ok(do { no warnings 'uninitialized'; eval $out }, 'minified newline-split postfix if compiles');
}

# ── process: rename => 0 disables renaming ────────────────────────────────
{
    my $src = 'my $longname = 1; print $longname;';
    my $out = process($src, rename => 0);
    like $out, qr/\$longname/, 'rename=0 keeps variable names';
}

# ── process: renames variables ────────────────────────────────────────────
{
    my $src = 'my $longname = 1; print $longname;';
    my $out = process($src, rename => 1);
    unlike $out, qr/\$longname/, 'long variable renamed';
    like $out, qr/\$[a-z]+/,     'short name assigned';
}

# ── process: single-char names NOT renamed ────────────────────────────────
{
    my $src = 'my $x = 1; print $x;';
    my $out = process($src);
    like $out, qr/\$x/, 'single-char $x preserved';
}

# ── process: uppercase names NOT renamed ──────────────────────────────────
{
    my $src = 'my $COUNT = 1; print $COUNT;';
    my $out = process($src);
    like $out, qr/\$COUNT/, 'ALL_CAPS $COUNT preserved';
}

# ── process: %KEEP names NOT renamed ──────────────────────────────────────
{
    for my $name (qw(self class VERSION)) {
        my $src = "my \$$name = 1; print \$$name;";
        my $out = process($src);
        like $out, qr/\$$name/, "\%KEEP name \$$name preserved";
    }
}

# ── process: variables inside double-quoted strings NOT renamed ───────────
{
    my $src = q{my $title = "hello"; print "$title\n";};
    my $out = process($src);
    # $title is in a string → not renamed anywhere
    like $out, qr/\$title/, '$title preserved (in string)';
}

# ── process: variables inside m// NOT renamed ─────────────────────────────
{
    my $src = q{my $only = "foo"; $x =~ m!$only!;};
    my $out = process($src);
    like $out, qr/\$only/, '$only preserved (in regex m//)';
}

# ── process: variables inside s/// NOT renamed ────────────────────────────
{
    my $src = q{my $pkg_dir = "Foo"; $d =~ s/\Q$pkg_dir\E/$pkg_dir/i;};
    my $out = process($src);
    like $out, qr/\$pkg_dir/, '$pkg_dir preserved (in regex s///)';
}

# ── process: variables inside qr// NOT renamed ────────────────────────────
{
    my $src = q{my $file_regex = qr/\.pm$/; $f =~ /(.*$file_regex)$/;};
    my $out = process($src);
    like $out, qr/\$file_regex/, '$file_regex preserved (in qr//)';
}

# ── process: heredoc contents scanned for variable names ──────────────────
{
    my $src = "my \$greeting = \"hi\";\nmy \$tmpl = <<\"EOF\";\nhello \$greeting\nEOF\nprint \$tmpl;\n";
    my $out = process($src);
    like $out, qr/\$greeting/, 'name inside heredoc body preserved';
    unlike $out, qr/\$tmpl/,   'heredoc variable itself renamed';
}

# ── process: backtick / readline scanned for variable names ───────────────
{
    my $src = q{my $dir = "/tmp"; my $listing = `ls $dir`; my $self = <$fh>;};
    my $out = process($src);
    like $out, qr/\$dir/, 'name inside backticks preserved';
}

# ── process: ${var} brace form scanned for variable names ─────────────────
{
    my $src = q{my $yrs = 30; print "${yrs}yo";};
    my $out = process($src);
    like $out, qr/\$yrs/, '${name} inside string preserved';
}

# ── needs_space: every spacing rule, both outcomes ────────────────────────
use PPI ();
sub nt { my ($c, $s) = @_; my $cl = "PPI::Token::$c"; no strict 'refs'; return $cl->new($s) }
{
    # rule 1: word-char left, word-char right  → space
    is needs_space(nt('Word','foo'), nt('Word','bar')), 1, 'wc+wc → space';
    # rule 2: trailing sigil left, word right   → space
    is needs_space(nt('Symbol','$@'), nt('Word','zap')), 1, 'sigil+wc → space';
    # left neither word nor sigil end → no space on all rules
    is needs_space(nt('Word','foo'), nt('Symbol','$x')), 0, 'wc + nonwc → none';
    is needs_space(nt('Word',';'),   nt('Word','zz')), 0, '; + wc → none';
    # rule 3: word-char left, quote right       → space
    is needs_space(nt('Word','foo'), nt('Quote::Double','"1"')), 1, 'wc+quote → space';
    # rule 4: quote left, word-char right       → space
    is needs_space(nt('Quote::Double','""'), nt('Word','bar')), 1, 'quote+wc → space';
    is needs_space(nt('Quote::Double','""'), nt('Symbol','$x')), 0, 'quote + nonwc → none';
    # rule 5: symbol+symbol                     → space
    is needs_space(nt('Symbol','$a'), nt('Symbol','$b')), 1, 'sym+sym → space';
    is needs_space(nt('Symbol','$a'), nt('Word','b')), 1, 'sym($a)+wc(b) → space (else $ab)';
    # rule 6: word-char left, quote char right  → space
    is needs_space(nt('Word','eq'), nt('Word','"x"')), 1, 'wc+quotechar → space';
    # rule 7: regexp left, word-char right      → space
    is needs_space(nt('Regexp','abc/'), nt('Word','bar')), 1, 'regexp+wc → space';
    is needs_space(nt('Regexp','abc/'), nt('Symbol','$x')), 0, 'regexp + nonwc → none';
    # rule 2's A-true/B-false: sigil-ending left, non-word right
    is needs_space(nt('Symbol','$@'), nt('Word',';')), 0, 'sigil + nonwc → none';
}

# ── process: empty source short-circuits ──────────────────────────────────
{
    is process(''), '', 'empty source → empty output';
}

# ── process: my ($a, $b) list declaration ─────────────────────────────────
{
    my $src = 'sub pair { my ($left_arg, $right_arg) = @_; return [$left_arg, $right_arg] }';
    my $out = process($src);
    unlike $out, qr/\$left_arg/,  'list-declared variable renamed';
    unlike $out, qr/\$right_arg/, 'list-declared variable renamed';
}

# ── process: local declaration counts as a rename candidate ──────────────
{
    my $src = 'local $signal = 0; print $signal;';
    my $out = process($src);
    unlike $out, qr/\$signal/, 'local variable renamed';
}

# ── process: repeated same-name declaration only renamed once ─────────────
{
    my $src = 'my $counter_val = 1; { my $counter_val = 2 } print $counter_val;';
    my $out = process($src);
    unlike $out, qr/\$counter_val/, 'duplicate declaration renamed consistently';
}

# ── process: variables inside <> NOT renamed ──────────────────────────────
{
    my $src = q{my $fh = "x"; open my $fh2, '<', $fh; while (<$fh2>) { print }};
    my $out = process($src);
    # $fh2 appears in <$fh2> readline → must not be renamed
    like $out, qr/\$fh2/, '$fh2 preserved (in readline <>)';
}

# ── process: variables inside heredocs NOT renamed ────────────────────────
{
    my $src = "my \$name = \"world\"; print <<\"EOT\";\nHello \$name\nEOT\n";
    my $out = process($src);
    like $out, qr/\$name/, '$name preserved (in heredoc)';
}

# ── process: variables inside ${} interpolation NOT renamed ───────────────
{
    my $src = q{my $path = "Foo"; print "${path}::Plugin";};
    my $out = process($src);
    like $out, qr/\$path/, '$path preserved (in "${path}")';
}

# ── process: variable used ONLY in code IS renamed ────────────────────────
{
    my $src = q{my $counter = 0; $counter++; print $counter;};
    my $out = process($src);
    unlike $out, qr/\$counter/, '$counter renamed (code only)';
}

# ── process: variable used in code AND string — not renamed ───────────────
{
    my $src = q{my $widget = "hi"; print "val=$widget\n";};
    my $out = process($src);
    like $out, qr/\$widget/, '$widget preserved (used in string)';
}

# ── process: @array in string not renamed ─────────────────────────────────
{
    my $src = q{my @items = (1,2); print "@items";};
    my $out = process($src);
    like $out, qr/\@items/, '\@items preserved (in string)';
}

# ── process: %hash in string not renamed ──────────────────────────────────
{
    my $src = q{my %map = (a=>1); print "%map";};
    my $out = process($src);
    like $out, qr/\%map/, '\%map preserved (in string)';
}

# ── process: no crash on empty source ─────────────────────────────────────
{
    my $out = process("1;\n");
    like $out, qr/1;/, 'minimal valid source processed';
}

# ── process: $#array index renamed consistently with @array ───────────────
{
    my $src = 'my @letters = (1,2); print $#letters;';
    my $out = process($src);
    unlike $out, qr/\$#letters/, '$#letters renamed (matches @letters rename)';
    like $out, qr/\$#[a-z]+/,    'short $#name assigned';
}

# ── process: multiple variables with correct renaming ─────────────────────
{
    my $src = 'my $alpha = 1; my $beta = 2; print $alpha + $beta;';
    my $out = process($src);
    unlike $out, qr/\$alpha/, '$alpha renamed';
    unlike $out, qr/\$beta/,  '$beta renamed';
    # Both should get distinct short names
    my ($a1) = $out =~ /(\$[a-z]+)/;
    my @all = $out =~ /(\$[a-z]+)/g;
    ok scalar(@all) >= 2, 'multiple variables renamed';
}

# ── module_deps: use / require ─────────────────────────────────────────────
{
    my @d = module_deps('use App::Foo;');
    is_deeply \@d, ['App::Foo'], 'use App::Foo → (App::Foo)';
    @d = module_deps('use App::Foo 1.2; require Baz::Qux;');
    is_deeply \@d, ['App::Foo', 'Baz::Qux'], 'use + require → (Foo, Qux)';
}

# ── module_deps: use parent / use base ─────────────────────────────────────
{
    my @d = module_deps('use parent qw(A::B C::D);');
    is_deeply \@d, ['A::B', 'C::D'], 'use parent qw(A::B C::D)';
    @d = module_deps('use base q{Z::Y};');
    is_deeply \@d, ['Z::Y'], 'use base q{Z::Y}';
}

# ── module_deps: require "Foo/Bar.pm" string form ──────────────────────────
{
    my @d = module_deps('require "App/Saisons.pm";');
    is_deeply \@d, ['App::Saisons'], 'require "App/Saisons.pm" → App::Saisons';
}

# ── module_deps: pragmas skipped ───────────────────────────────────────────
{
    my @d = module_deps('use strict; use warnings; use 5.010; use lib "lib";');
    is_deeply \@d, [], 'pragmas and version deps → empty';
}

# ── module_deps: require 5.010 skipped ─────────────────────────────────────
{
    my @d = module_deps('require 5.010;');
    is_deeply \@d, [], 'require 5.010 → empty';
}

# ── module_deps: empty source ──────────────────────────────────────────────
{
    my @d = module_deps('');
    is_deeply \@d, [], 'empty source → empty deps';
}

done_testing;
