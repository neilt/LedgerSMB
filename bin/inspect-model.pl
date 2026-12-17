#!/usr/bin/env perl
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Getopt::Long qw(GetOptions);
use PDL::ML::Engine::ONNX qw(onnx_version available_providers load_session);
my $model = '';
GetOptions('model=s' => \$model) or die "Usage: $0 --model model.onnx\n";
die "Usage: $0 --model model.onnx\n" unless length $model;
# Loading the session also verifies that ONNX Runtime can open this graph.
# The metadata calls below reveal the exact tensor names/types/shapes the
# inference adapter must agree with; do this before a full XML run.
my $s = load_session($model);
print "ONNX Runtime: ", onnx_version(), "\n";
print "Providers: ", join(', ', available_providers()), "\n";
print "Inputs:\n";
for my $i (@{$s->_xs_input_info}) { print "  $i->{name} type=$i->{ort_type} dims=[", join(',', @{$i->{dims}}), "]\n" }
print "Outputs:\n";
for my $i (@{$s->_xs_output_info}) { print "  $i->{name} type=$i->{ort_type} dims=[", join(',', @{$i->{dims}}), "]\n" }
