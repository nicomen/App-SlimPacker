#!/usr/bin/perl
use strict;
use warnings;
use Test::More;
use FindBin;
use Cwd ();
use File::Temp qw(tempdir);
use File::Path qw(mkpath);

my $MINIFY = "$FindBin::Bin/../bin/minify.pl";

my $td = tempdir(CLEANUP => 1);
mkpath("$td/fatlib");
mkpath("$td/lib.stripped/Fixture");
mkpath("$td/bin");

my $mod = <<'MOD';
package Fixture::Thing;
# a comment that must die
=pod
pod to strip
=cut

use strict;
my $long_variable_name = 1;
print "ok\n";
1;
MOD
open my $fh, '>', "$td/lib.stripped/Fixture/Thing.pm" or die $!;
print {$fh} $mod;
close $fh;
open my $fh2, '>', "$td/bin/saisons.stripped" or die $!;
print {$fh2} $mod;
close $fh2;
open my $fh3, '>', "$td/fatlib/Always.pm" or die $!;
print {$fh3} $mod;
close $fh3;
open my $fh4, '>', "$td/fatlib/Tiny.pm" or die $!;
print {$fh4} "1;\n";
close $fh4;

my $prev = Cwd::getcwd;
chdir $td or die "chdir $td: $!";
my $cover = '';
if ($ENV{COVER_DB}) {
    my $sel = join ',', '-silent,+select,bin/minify';
    $cover = qq{-MDevel::Cover=-db,$ENV{COVER_DB},$sel };
}
my $out = `'$^X' $cover'$MINIFY' 2>&1`;
$out =~ s/^Devel::Cover:.*\n//mg;
my $rc = $? >> 8;
chdir $prev or die "chdir $prev: $!";

is $rc, 0, 'minify.pl exits 0';
is $out, '', 'runs silently';

my @files = ('lib.stripped/Fixture/Thing.pm', 'bin/saisons.stripped', 'fatlib/Always.pm');
for my $file (@files) {
    open my $f, '<', "$td/$file" or die $!;
    my $c = do { local $/; <$f> };
    close $f;
    unlike $c, qr/# a comment that must die/, "$file: comment removed";
    unlike $c, qr/=pod|pod to strip|=cut/, "$file: POD removed";
    unlike $c, qr/\n{2,}/, "$file: blank-line runs collapsed";
    like $c, qr/print "ok\\n";\n/, "$file: code preserved";
    like $c, qr/my \$long_variable_name = 1;\n/, "$file: long variable name kept";
}
{
    open my $f, '<', "$td/fatlib/Tiny.pm" or die $!;
    my $c = do { local $/; <$f> };
    close $f;
    is $c, "1;\n", 'no-whitespace file left untouched';
}

SKIP: {
    skip 'unwritable-output test needs non-root', 1 if $> == 0;
    my $td2 = tempdir(CLEANUP => 1);
    mkpath("$td2/lib.stripped/ro");
    open my $f, '>', "$td2/lib.stripped/ro/Blocked.pm" or die $!;
    print {$f} "1;\n";
    close $f;
    chmod 0444, "$td2/lib.stripped/ro/Blocked.pm" or die $!;
    chdir $td2 or die $!;
    my $o = `'$^X' $cover'$MINIFY' 2>&1`;
    $o =~ s/^Devel::Cover:.*\n//mg;
    my $rc2 = $? >> 8;
    chdir $prev or die $!;
    chmod 0644, "$td2/lib.stripped/ro/Blocked.pm" or die $!;
    isnt $rc2, 0, 'minify.pl exits nonzero on unwritable output';
    like $o, qr/Cannot write/, 'error reported';
    ok -e "$td2/lib.stripped/ro/Blocked.pm", 'original file untouched';
}

done_testing;