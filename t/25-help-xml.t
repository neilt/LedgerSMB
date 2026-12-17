use strict;
use warnings;
use Test::More;
use File::Temp qw(tempfile);
use FindBin;
use lib "$FindBin::Bin/../lib";
use LedgerSMB::Help::XML;
my ($fh, $path) = tempfile(SUFFIX => '.xml');
print {$fh} <<'XML';
<help-documentation><entry id="7"><title>Example</title><text><h1>Heading</h1><p>First paragraph.</p><p>Second paragraph.</p></text></entry></help-documentation>
XML
close $fh;
# Exercise the example schema, then verify that generated passages serialize.
my $x = LedgerSMB::Help::XML->new(input=>$path);
my @r = $x->records;
is(scalar @r, 1, 'finds entry record');
my ($title, $blocks) = $x->record_data($r[0]);
is($title, 'Example', 'extracts title');
is(scalar @$blocks, 3, 'extracts heading and paragraphs');
is($blocks->[0]{type}, 'heading', 'identifies heading');
$x->add_passages($r[0], [{text=>'Example. Heading. A passage.', vector=>[0.5,0.5]}], model=>'test-model', dimensions=>2);
my $out = $path . '.out';
$x->to_file($out);
ok(-s $out, 'writes XML output');
unlink $out;
done_testing;
