use strict;
use warnings;
use Test::More;
use File::Temp qw(tempfile);
use FindBin;
use lib "$FindBin::Bin/../lib";
use LedgerSMB::Help::Tokenizer;

my ($fh, $path) = tempfile();
print {$fh} "[PAD]\n[UNK]\n[CLS]\n[SEP]\nhello\nworld\n##s\n,\n!\n";
close $fh;
# Use a deliberately tiny vocabulary so the expected token IDs are transparent.
my $t = LedgerSMB::Help::Tokenizer->new(vocab => $path);
is_deeply([$t->tokenize('Hello worlds!')], [4,5,6,8], 'basic WordPiece tokenization');
done_testing;
