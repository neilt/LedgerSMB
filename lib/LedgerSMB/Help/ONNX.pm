package LedgerSMB::Help::ONNX;
use strict;
use warnings;
use Carp qw(croak);
use PDL;
use PDL::ML::Engine::ONNX qw(load_session);

sub new {
    my ($class, %args) = @_;
    my $path = $args{model} // croak 'model path is required';
    my $session = load_session($path, $args{threads} // 0, 0);
    my $self = bless { session => $session, dimension => $args{dimension} // 384 }, $class;
    my $ins = $session->_xs_input_info();
    my $outs = $session->_xs_output_info();
    my %in = map { $_->{name} => 1 } @$ins;
    for my $name (qw(input_ids attention_mask token_type_ids)) {
        croak "ONNX model is missing required input '$name'" unless $in{$name};
    }
    my @outnames = map { $_->{name} } @$outs;
    my ($hidden) = grep { $_ eq 'last_hidden_state' } @outnames;
    $hidden //= $outnames[0];
    croak 'ONNX model has no output tensors' unless defined $hidden;
    $self->{output_name} = $hidden;
    return $self;
}

sub embed_batch {
    my ($self, $batch_ids, $batch_masks) = @_;
    my $batch = @$batch_ids;
    return () unless $batch;
    my $seq = @{$batch_ids->[0]};
    for my $i (0 .. $batch - 1) {
        croak 'Inconsistent token sequence lengths in ONNX batch'
            unless @{$batch_ids->[$i]} == $seq && @{$batch_masks->[$i]} == $seq;
    }
    # PDL is column-major. Reversed dimensions [sequence,batch] produce the
    # contiguous row-major ONNX tensor [batch,sequence] in the XS bridge.
    my (@ids_flat, @mask_flat, @type_flat);
    for my $b (0 .. $batch - 1) {
        push @ids_flat, @{$batch_ids->[$b]};
        push @mask_flat, @{$batch_masks->[$b]};
        push @type_flat, (0) x $seq;
    }
    my $ids = PDL::pdl(PDL::longlong(), \@ids_flat)->reshape($seq, $batch);
    my $mask = PDL::pdl(PDL::longlong(), \@mask_flat)->reshape($seq, $batch);
    my $types = PDL::pdl(PDL::longlong(), \@type_flat)->reshape($seq, $batch);
    my $result = $self->{session}->run({
        input_ids => $ids,
        attention_mask => $mask,
        token_type_ids => $types,
    });
    my $hidden = $result->{$self->{output_name}}
        // croak "ONNX output '$self->{output_name}' was not returned";
    my @dims = $hidden->dims; # bridge reverses ONNX [batch,seq,hidden]
    croak 'Expected a rank-3 token-embedding output [hidden,sequence,batch]'
        unless @dims == 3;
    croak "Expected hidden dimension $self->{dimension}; received $dims[0]"
        unless $dims[0] == $self->{dimension};
    croak "Expected sequence dimension $seq; received $dims[1]"
        unless $dims[1] == $seq;
    croak "Expected batch dimension $batch; received $dims[2]"
        unless $dims[2] == $batch;

    my @vectors;
    for my $b (0 .. $batch - 1) {
        my @sum = (0) x $self->{dimension};
        my $n = 0;
        for my $t (0 .. $seq - 1) {
            next unless $batch_masks->[$b][$t];
            ++$n;
            for my $d (0 .. $self->{dimension} - 1) {
                $sum[$d] += $hidden->at($d, $t, $b);
            }
        }
        croak 'Cannot mean-pool an empty attention mask' unless $n;
        $_ /= $n for @sum;
        my $norm2 = 0;
        $norm2 += $_ * $_ for @sum;
        my $norm = sqrt($norm2);
        croak 'Model returned a zero-length embedding' if !$norm;
        $_ /= $norm for @sum;
        push @vectors, \@sum;
    }
    return @vectors;
}
1;

=head1 NAME

LedgerSMB::Help::ONNX - run local ONNX inference and pool passage vectors

=head1 DESCRIPTION

This adapter loads an ONNX Runtime session through
C<PDL::ML::Engine::ONNX>. It expects three BERT-style inputs named
C<input_ids>, C<attention_mask>, and C<token_type_ids>. The selected output
must contain token-level hidden states with the configured hidden dimension
(default 384). A graph that already returns pooled sentence embeddings is not
compatible with this adapter's pooling step.

C<embed_batch> builds integer input tensors, executes one session call, then
computes attention-mask-aware mean pooling over the sequence axis. Each pooled
vector is L2-normalized before it is returned. Padding positions are excluded
from the mean.

The PDL/XS bridge used by this project presents ONNX dimensions in reverse
order. Accordingly, this adapter expects the returned PDL dimensions to be
C<[hidden, sequence, batch]>, corresponding to ONNX's
C<[batch, sequence, hidden]> output. This is a critical integration assumption
and should be checked against the installed binding version and a known model.

=head1 METHODS

=over 4

=item C<new(model =E<gt> $path, dimension =E<gt> 384, threads =E<gt> 0)>

Load the model and verify required input names and an available output.

=item C<embed_batch(\\@input_ids, \\@attention_masks)>

Run a batch of equally padded token sequences. Return one normalized Perl
array reference per input passage. Each input row must include its own C<[CLS]>
and C<[SEP]> tokens; the attention mask must mark padding as zero.

=back

=head1 LIMITATIONS

Input tensor types, tensor layout, output naming, and PDL dimension ordering are
binding/model dependent. This module performs structural checks but cannot
prove tokenizer parity or semantic correctness. Validate a small batch against
a trusted reference before production use.

=cut

