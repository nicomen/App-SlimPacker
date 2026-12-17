package RunPerl;
use strict;
use warnings;
use Exporter 'import';
use Capture::Tiny qw(capture_stdout capture_merged);

our @EXPORT_OK = qw(perl_out perl_all);

# Run this perl with @args as a list, without a shell, so no argument needs
# quoting on any platform. Both leave the exit status in $?.

# What it prints to STDOUT; STDERR passes through.
sub perl_out {
    my @args = @_;
    return scalar capture_stdout { system $^X, @args };
}

# STDOUT and STDERR together, like 2>&1.
sub perl_all {
    my @args = @_;
    return scalar capture_merged { system $^X, @args };
}

1;
