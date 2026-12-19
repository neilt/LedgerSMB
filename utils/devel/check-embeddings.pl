#!/usr/bin/env perl


use v5.24;
use strict;
use warnings;
use XML::LibXML;

# Check the output of the sentence embedding pipeline
#
# output should look like
#
# root@lsmb:/srv/ledgersmb# perl check-embeddings.pl
# Dimensions: 384  L2 norm: 1.0000000001
# Dimensions: 384  L2 norm: 0.9999999997

my $doc = XML::LibXML->load_xml(
    location => '../locale/help-embeddings.xml'
);

for my $embedding ($doc->findnodes('//embedding')) {
    my @values = split /\s+/, $embedding->textContent;

    my $sum = 0;
    $sum += $_ * $_ for @values;

    my $norm = sqrt($sum);

    printf "Dimensions: %d  L2 norm: %.10f\n",
        scalar(@values), $norm;
}