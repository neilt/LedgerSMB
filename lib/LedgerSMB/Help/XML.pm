package LedgerSMB::Help::XML;
use strict;
use warnings;
use Carp qw(croak);
use XML::LibXML;

sub new {
    my ($class, %args) = @_;
    my $parser = XML::LibXML->new;
    $parser->keep_blanks(1);
    my $doc = $parser->parse_file($args{input} // croak 'input is required');
    return bless { doc => $doc,
        record_xpath => $args{record_xpath} // '//entry',
        title_xpath => $args{title_xpath} // './title',
        content_xpath => $args{content_xpath} // './text',
        paragraph_xpath => $args{paragraph_xpath} // './/p | .//li | .//pre | .//code',
    }, $class;
}

sub records {
    my ($self) = @_;
    my $nodes = $self->{doc}->findnodes($self->{record_xpath});
    return $nodes->get_nodelist;
}

sub record_data {
    my ($self, $record) = @_;
    my ($title_node) = $record->findnodes($self->{title_xpath});
    my ($content_node) = $record->findnodes($self->{content_xpath});
    my $title = $title_node ? $title_node->textContent : '';
    my @blocks;
    if ($content_node) {
        my @nodes = $content_node->findnodes('.//*[self::h1 or self::h2 or self::h3 or self::h4 or self::h5 or self::h6] | ' . $self->{paragraph_xpath});
        if (@nodes) {
            for my $n (@nodes) {
                my $name = lc $n->nodeName;
                push @blocks, { type => ($name =~ /^h[1-6]$/ ? 'heading' : 'paragraph'), text => $n->textContent };
            }
        } else {
            my $text = $content_node->textContent;
            push @blocks, { type => 'paragraph', text => $text } if $text =~ /\S/;
        }
    }
    return ($title, \@blocks);
}

sub add_passages {
    my ($self, $record, $passages, %meta) = @_;
    # Remove only a previous generated element, making reruns idempotent.
    for my $old ($record->findnodes('./passages')) { $old->parentNode->removeChild($old) }
    my $root = $record->ownerDocument->createElement('passages');
    $root->setAttribute(model => $meta{model});
    $root->setAttribute(revision => $meta{revision}) if defined $meta{revision} && length $meta{revision};
    $root->setAttribute(dimensions => $meta{dimensions});
    $root->setAttribute(normalization => 'l2');
    $root->setAttribute(segmentation => 'paragraph-aware-v1');
    for my $i (0 .. $#$passages) {
        my $p = $record->ownerDocument->createElement('passage');
        $p->setAttribute(id => $i + 1);
        my $content = $record->ownerDocument->createElement('content');
        $content->appendText($passages->[$i]{text});
        my $embedding = $record->ownerDocument->createElement('embedding');
        $embedding->setAttribute(dimensions => scalar @{$passages->[$i]{vector}});
        $embedding->appendText(join ' ', map { sprintf('%.8g', $_) } @{$passages->[$i]{vector}});
        $p->appendChild($content);
        $p->appendChild($embedding);
        $root->appendChild($p);
    }
    $record->appendChild($root);
}

sub to_file {
    my ($self, $path) = @_;
    $self->{doc}->setEncoding('UTF-8');
    $self->{doc}->toFile($path, 1);
}
1;

=head1 NAME

LedgerSMB::Help::XML - read documentation records and append passage data

=head1 DESCRIPTION

This module owns the input XML DOM. The record, title, content-container, and
paragraph XPath expressions are configurable so the example schema is not
assumed to be the final LedgerSMB Book schema. For each record, C<record_data>
returns its title and an ordered sequence of heading/paragraph blocks. Heading
elements h1 through h6 are retained as context; paragraph-like elements are
selected by the configured paragraph XPath. If no block elements are found,
the content container's combined text is treated as one paragraph.

C<add_passages> replaces a previous direct-child C<passages> element, making
repeated runs idempotent with respect to generated output. Original title and
content nodes are not rewritten. Each passage receives text and a
space-separated embedding vector.

=head1 METHODS

=over 4

=item C<new(input =E<gt> $file, ...XPath options...)>

Parse the input XML and retain its DOM.

=item C<records>

Return the nodes selected by C<record_xpath>.

=item C<record_data($record)>

Return C<($title, \\@blocks)> for a record.

=item C<add_passages($record, \\@passages, %metadata)>

Append generated passage content and vectors to a record.

=item C<to_file($path)>

Serialize the complete DOM as UTF-8 XML.

=back

=head1 LIMITATIONS

The default XPath expressions target the example XML only. Namespaced source
XML may require namespace-aware XPath configuration/registration, which this
initial version does not yet expose.

=cut

