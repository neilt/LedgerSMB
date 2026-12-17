package LedgerSMB::Help::Normalize;
use strict;
use warnings;
use Exporter 'import';
use Unicode::Normalize qw(NFKD);
our @EXPORT_OK = qw(normalize_text);

sub normalize_text {
    my ($text) = @_;
    $text //= '';
    $text = NFKD($text);
    $text =~ s/\pM//g;                 # strip combining accents
    $text =~ tr/\x{2018}\x{2019}\x{201A}\x{201B}/''''/;
    $text =~ tr/\x{201C}\x{201D}\x{201E}\x{201F}/""""/;
    $text =~ s/\x{2013}|\x{2014}/-/g;
    $text =~ s/\x{00A0}/ /g;
    $text =~ s/[\x00-\x08\x0B\x0C\x0E-\x1F]//g;
    $text =~ s/\s+/ /g;
    $text =~ s/^\s+|\s+$//g;
    return lc $text;
}
1;

=head1 NAME

LedgerSMB::Help::Normalize - normalize text before WordPiece tokenization

=head1 DESCRIPTION

C<normalize_text> applies Unicode NFKD decomposition, removes combining marks,
normalizes several typographic quote and dash characters, replaces non-breaking
spaces, removes selected ASCII control characters, collapses whitespace, and
lowercases the result. This is intended to approximate the normalization used
by the uncased BERT tokenizer expected by the selected MiniLM model.

This is deliberately a small Perl implementation, not a claim of complete
byte-for-byte equivalence with every version of Hugging Face's
BertNormalizer. Validate token IDs against the reference tokenizer before
using generated vectors as production data.

=head1 EXPORTS

C<normalize_text> is available only when requested explicitly:

  use LedgerSMB::Help::Normalize qw(normalize_text);

=cut

