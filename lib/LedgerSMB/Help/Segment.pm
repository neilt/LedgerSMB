package LedgerSMB::Help::Segment;
use strict;
use warnings;
use Carp qw(croak);

sub new {
    my ($class, %args) = @_;
    my $target = $args{target_tokens} // 160;
    my $overlap = $args{overlap_tokens} // 24;
    my $max = $args{max_tokens} // 256;
    croak 'target_tokens must be between 16 and max_tokens' if $target < 16 || $target > $max;
    croak 'overlap_tokens must be smaller than target_tokens' if $overlap >= $target;
    return bless { tokenizer => $args{tokenizer}, target => $target,
        overlap => $overlap, max => $max }, $class;
}

sub _count {
    my ($self, $text) = @_;
    return scalar $self->{tokenizer}->tokenize($text);
}
sub _full {
    my ($title, $heading, $body) = @_;
    return join '. ', grep { defined && length } ($title, $heading, $body);
}

sub passages {
    my ($self, $title, $blocks) = @_;
    my (@out, @current);
    my $heading = '';
    my $flush = sub {
        return unless @current;
        my $body = join ' ', @current;
        push @out, { body => $body, heading => $heading } if $body =~ /\S/;
        @current = ();
    };

    for my $b (@$blocks) {
        my $txt = $b->{text} // '';
        $txt =~ s/\s+/ /g; $txt =~ s/^\s+|\s+$//g;
        next unless length $txt;
        if (($b->{type} // '') eq 'heading') {
            $flush->();
            $heading = $txt;
            next;
        }
        my $with_context = _full($title, $heading, $txt);
        if ($self->_count($with_context) + 2 > $self->{max}) {
            $flush->();
            push @out, map { { body => $_, heading => $heading } }
                $self->_split_sentences($title, $heading, $txt);
            next;
        }
        my $candidate = join ' ', @current, $txt;
        if (@current && $self->_count(_full($title, $heading, $candidate)) + 2 > $self->{target}) {
            $flush->();
        }
        push @current, $txt;
    }
    $flush->();

    my @final;
    for my $i (0 .. $#out) {
        my $body = $out[$i]{body};
        if ($i > 0 && $out[$i-1]{heading} eq $out[$i]{heading} && $self->{overlap} > 0) {
            my $overlap = $self->_tail_overlap($out[$i-1]{body});
            $body = join ' ', grep { length } ($overlap, $body);
        }
        push @final, { text => _full($title, $out[$i]{heading}, $body) };
    }
    return @final;
}

sub _tail_overlap {
    my ($self, $text) = @_;
    my @words = split /\s+/, $text;
    my @tail;
    while (@words) {
        my $candidate = join ' ', $words[-1], @tail;
        last if $self->_count($candidate) > $self->{overlap};
        unshift @tail, pop @words;
    }
    return join ' ', @tail;
}

sub _split_sentences {
    my ($self, $title, $heading, $text) = @_;
    my @sentences = $text =~ /(.+?(?:[.!?](?:\s+|$)|$))/g;
    @sentences = ($text) unless @sentences;
    my (@chunks, @chunk);
    for my $sentence (@sentences) {
        my $trial = join ' ', @chunk, $sentence;
        if (@chunk && $self->_count(_full($title, $heading, $trial)) + 2 > $self->{target}) {
            push @chunks, join(' ', @chunk);
            # Carry the last sentence forward as semantic overlap.
            my $last = pop @chunk;
            @chunk = defined $last ? ($last, $sentence) : ($sentence);
        } else {
            push @chunk, $sentence;
        }
        if ($self->_count(_full($title, $heading, join(' ', @chunk))) + 2 > $self->{max}) {
            # Very long sentence: split at whitespace boundaries. This is a
            # defensive fallback; ordinary prose should split on sentences.
            my @words = split /\s+/, join(' ', @chunk);
            @chunk = ();
            my $part = '';
            for my $word (@words) {
                my $try = length($part) ? "$part $word" : $word;
                if (length($part) && $self->_count(_full($title, $heading, $try)) + 2 > $self->{target}) {
                    push @chunks, $part;
                    $part = $word;
                } else { $part = $try }
            }
            push @chunks, $part if length $part;
        }
    }
    push @chunks, join(' ', @chunk) if @chunk;
    return @chunks;
}
1;

=head1 NAME

LedgerSMB::Help::Segment - create paragraph-aware embedding passages

=head1 DESCRIPTION

The segmenter accepts ordered blocks, each marked C<heading> or C<paragraph>.
A heading flushes the current passage and becomes the section context for
subsequent paragraphs. Adjacent paragraphs are accumulated until the configured
target token budget would be exceeded. The record title and current heading are
included in each emitted passage so a passage retains useful context when
separated from its source document.

A paragraph that is too large is split at sentence boundaries. If a single
sentence is still too large, a whitespace-boundary fallback prevents the
passage from exceeding the configured maximum. Neighboring passages in the same
section receive a tail overlap, measured by re-tokenizing candidate trailing
words.

Token budgets include the title and heading context. The command-line driver
adds C<[CLS]> and C<[SEP]> later, so the segmenter reserves two positions for
those special tokens when checking the maximum.

=head1 METHODS

=over 4

=item C<new(tokenizer =E<gt> $tokenizer, target_tokens =E<gt> N, overlap_tokens =E<gt> N, max_tokens =E<gt> N)>

Create a segmenter. The target must be at least 16 and no greater than the
maximum; overlap must be smaller than target.

=item C<passages($title, \\@blocks)>

Return an ordered list of hash references, each containing the complete text
for one passage.

=back

=head1 LIMITATIONS

Sentence splitting is punctuation-based and does not attempt full linguistic
sentence detection. The whitespace fallback can split a long token sequence
inside a sentence. Review passage output on real help content and tune the
thresholds before creating the production corpus.

=cut

