package RunPerl;
use strict;
use warnings;
use Exporter 'import';
use File::Temp ();
use IPC::Run3 qw(run3);

our @EXPORT_OK = qw(perl_out perl_all);

# Run this perl with @args, the way bin/slimpack runs commands: IPC::Run3
# uses no shell, and on Windows quotes each argument so it arrives intact.
# Both leave the exit status in $?.

# What it prints to STDOUT; STDERR passes through.
sub perl_out {
    my @args = @_;
    my $out = '';
    run3 [$^X, @args], undef, \$out;
    return $out;
}

# STDOUT and STDERR together and in order, like 2>&1. Both go to one file;
# reading it back by name gives the usual line endings on every platform.
sub perl_all {
    my @args = @_;
    my $tmp = File::Temp->new;
    run3 [$^X, @args], undef, $tmp, $tmp;
    open my $in, '<', $tmp->filename or die "Cannot read $tmp: $!";
    return do { local $/; <$in> };
}

1;
