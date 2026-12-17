package LedgerSMB::Help::Tokenizer;
use strict;
use warnings;
use utf8;
use Carp qw(croak);
use LedgerSMB::Help::Normalize qw(normalize_text);

sub new {
    my ($class, %args) = @_;
    my $path = $args{vocab} // croak 'vocab path is required';
    open my $fh, '<:encoding(UTF-8)', $path or croak "Cannot open vocabulary '$path': $!";
    my (%vocab, @tokens);
    while (my $line = <$fh>) {
        chomp $line;
        $vocab{$line} = scalar @tokens;
        push @tokens, $line;
    }
    close $fh;
    for my $special (qw([PAD] [UNK] [CLS] [SEP])) {
        croak "Vocabulary is missing $special" unless exists $vocab{$special};
    }
    return bless { vocab => \%vocab, tokens => \@tokens,
        pad => $vocab{'[PAD]'}, unk => $vocab{'[UNK]'},
        cls => $vocab{'[CLS]'}, sep => $vocab{'[SEP]'} }, $class;
}

sub vocab_id { $_[0]->{vocab}{$_[1]} }
sub special_ids { my ($s)=@_; return @{$s}{qw(pad unk cls sep)} }

sub _basic_tokens {
    my ($text) = @_;
    $text = normalize_text($text);
    my @out;
    for my $word (split /\s+/, $text) {
        next unless length $word;
        # BERT basic tokenizer: isolate punctuation and CJK characters.
        my $piece = '';
        for my $ch (split //, $word) {
            if ($ch =~ /[\pP\pS]/ || $ch =~ /[\x{3400}-\x{4DBF}\x{4E00}-\x{9FFF}\x{F900}-\x{FAFF}\x{3040}-\x{30FF}\x{AC00}-\x{D7AF}]/) {
                push @out, $piece if length $piece;
                $piece = '';
                push @out, $ch;
            } else { $piece .= $ch }
        }
        push @out, $piece if length $piece;
    }
    return @out;
}

sub _wordpiece {
    my ($self, $word) = @_;
    return ($self->{unk}) if length($word) > 100;
    return ($self->{vocab}{$word}) if exists $self->{vocab}{$word};
    my @chars = split //, $word;
    my @ids;
    my $start = 0;
    while ($start < @chars) {
        my $end = scalar @chars;
        my $found;
        while ($end > $start) {
            my $candidate = join '', @chars[$start .. $end - 1];
            $candidate = '##' . $candidate if $start;
            if (exists $self->{vocab}{$candidate}) {
                push @ids, $self->{vocab}{$candidate};
                $found = 1;
                last;
            }
            --$end;
        }
        return ($self->{unk}) unless $found;
        $start = $end;
    }
    return @ids;
}

sub tokenize {
    my ($self, $text) = @_;
    my @ids;
    for my $word (_basic_tokens($text)) {
        push @ids, $self->_wordpiece($word);
    }
    return @ids;
}
1;

=head1 NAME

LedgerSMB::Help::Tokenizer - WordPiece tokenizer backed by a model vocabulary

=head1 DESCRIPTION

The constructor reads C<vocab.txt> in line order. A token's line number, starting
at zero, is its model token ID. The four standard special tokens C<[PAD]>,
C<[UNK]>, C<[CLS]>, and C<[SEP]> are required.

C<tokenize> first applies C<normalize_text>, separates whitespace-delimited
words, isolates punctuation/symbols and common CJK ranges, and then applies
greedy longest-match-first WordPiece segmentation. Continuation pieces are
looked up with the C<##> prefix. A word that cannot be fully segmented becomes
one C<[UNK]> token.

The caller is responsible for adding C<[CLS]> and C<[SEP]>, truncating or
rejecting overlong sequences, and padding batches. This implementation is an
initial BERT-compatible tokenizer; exact parity with the model's canonical
tokenizer must be tested before production use.

=head1 METHODS

=over 4

=item C<new(vocab =E<gt> $path)>

Load the vocabulary and special-token IDs.

=item C<tokenize($text)>

Return a list of integer token IDs, without sequence boundary tokens.

=item C<special_ids>

Return the IDs in this order: padding, unknown, classification, separator.

=back

=cut

