use strict;
use warnings;
use Test::More;
use File::Temp qw(tempfile);
use FindBin;
use lib "$FindBin::Bin/../lib";
use LedgerSMB::Help::Tokenizer;
use LedgerSMB::Help::Segment;
my ($fh, $path) = tempfile();
print {$fh} "[PAD]\n[UNK]\n[CLS]\n[SEP]\na\nb\nc\nd\ne\nf\ng\nh\ni\nj\nk\nl\nm\nn\no\np\nq\nr\ns\nt\nu\nv\nw\nx\ny\nz\n.\n";
close $fh;
# The small vocabulary makes token counts deterministic for this unit test.
my $tok = LedgerSMB::Help::Tokenizer->new(vocab => $path);
my $seg = LedgerSMB::Help::Segment->new(tokenizer => $tok, target_tokens => 16, overlap_tokens => 2, max_tokens => 32);
my @p = $seg->passages('Title', [
 {type=>'heading', text=>'Section'},
 {type=>'paragraph', text=>'a b c d e f g h i j k l m n o p.'},
 {type=>'paragraph', text=>'q r s t u v w x y z.'},
]);
ok(@p >= 1, 'creates at least one passage');
ok(!(grep { !length($_->{text}) } @p), 'passages are nonempty');
done_testing;
