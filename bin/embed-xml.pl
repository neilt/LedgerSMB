#!/usr/bin/env perl
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Getopt::Long qw(GetOptions);
use File::Basename qw(dirname basename);
use File::Spec;
use File::Temp qw(tempfile);
use LedgerSMB::Help::XML;
use LedgerSMB::Help::Tokenizer;
use LedgerSMB::Help::Segment;
use LedgerSMB::Help::ONNX;

# Defaults are intentionally aligned with the example XML and the
# all-MiniLM-L6-v2 encoder. Every XPath and segmentation setting can be
# overridden on the command line when the real documentation XML differs.
my %o = (
    record_xpath => '//entry', title_xpath => './title', content_xpath => './text',
    paragraph_xpath => './/p | .//li | .//pre | .//code',
    target_tokens => 160, overlap_tokens => 24, max_tokens => 256,
    batch_size => 16, model_name => 'all-MiniLM-L6-v2', revision => '',
    dimension => 384, threads => 0,
);
GetOptions(
    'input=s' => \$o{input}, 'output=s' => \$o{output}, 'model-dir=s' => \$o{model_dir},
    'record-xpath=s' => \$o{record_xpath}, 'title-xpath=s' => \$o{title_xpath},
    'content-xpath=s' => \$o{content_xpath}, 'paragraph-xpath=s' => \$o{paragraph_xpath},
    'target-tokens=i' => \$o{target_tokens}, 'overlap-tokens=i' => \$o{overlap_tokens},
    'max-tokens=i' => \$o{max_tokens}, 'batch-size=i' => \$o{batch_size},
    'model-name=s' => \$o{model_name}, 'model-revision=s' => \$o{revision},
    'dimension=i' => \$o{dimension}, 'threads=i' => \$o{threads},
) or die "Invalid options\n";
for my $required (qw(input output model_dir)) { die "--$required is required\n" unless defined $o{$required} && length $o{$required} }
die "Input file does not exist: $o{input}\n" unless -f $o{input};
die "Batch size must be positive\n" unless $o{batch_size} > 0;
my $model_file = File::Spec->catfile($o{model_dir}, 'model.onnx');
my $vocab_file = File::Spec->catfile($o{model_dir}, 'vocab.txt');
die "Missing model file: $model_file\n" unless -f $model_file;
die "Missing vocabulary: $vocab_file\n" unless -f $vocab_file;

# Load the XML once and keep its DOM in memory. The DOM is also the object
# that will receive the generated <passages> elements near the end.
my $xml = LedgerSMB::Help::XML->new(
    input => $o{input}, record_xpath => $o{record_xpath}, title_xpath => $o{title_xpath},
    content_xpath => $o{content_xpath}, paragraph_xpath => $o{paragraph_xpath});
# The vocabulary must come from the exact same model revision as model.onnx.
# Token IDs are model inputs: a different vocabulary silently changes meaning.
my $tokenizer = LedgerSMB::Help::Tokenizer->new(vocab => $vocab_file);
my $segmenter = LedgerSMB::Help::Segment->new(tokenizer => $tokenizer,
    target_tokens => $o{target_tokens}, overlap_tokens => $o{overlap_tokens}, max_tokens => $o{max_tokens});
my $onnx = LedgerSMB::Help::ONNX->new(model => $model_file,
    dimension => $o{dimension}, threads => $o{threads});

# Extract and segment every record before inference. Keeping the pending list
# separate from the XML-writing phase means inference failures cannot leave a
# partially updated output document.
my @records = $xml->records;
die "No records matched --record-xpath '$o{record_xpath}'\n" unless @records;
my @pending;
my $record_count = 0;
# Only after every batch has succeeded do we modify the in-memory XML DOM.
for my $record (@records) {
    my ($title, $blocks) = $xml->record_data($record);
    my @passages = $segmenter->passages($title, $blocks);
    # Add the model's required [CLS] and [SEP] tokens after tokenizing the
    # passage. Padding is added later, per batch, so batches can use the
    # shortest sequence length needed by their longest member.
    for my $p (@passages) {
        my @ids = $tokenizer->tokenize($p->{text});
        my ($pad, $unk, $cls, $sep) = $tokenizer->special_ids;
        @ids = ($cls, @ids, $sep);
        die "A generated passage exceeds --max-tokens ($o{max_tokens}) after special tokens\n"
            if @ids > $o{max_tokens};
        push @pending, { record => $record, passage => $p, ids => \@ids };
    }
    ++$record_count;
}

# ONNX returns one vector per passage. Keep a mapping back to the source DOM
# node so that each vector is written under the record it came from.
my %by_record;
my $batch_size = $o{batch_size};
while (@pending) {
    my @batch = splice @pending, 0, $batch_size;
    my $seq = 0;
    for my $item (@batch) {
        my $n = scalar @{$item->{ids}};
        $seq = $n if $n > $seq;
    }
    # Attention mask 1 means a real token; 0 means padding. Mean pooling must
    # ignore padding positions or the vector would depend on batch composition.
    my ($pad) = $tokenizer->special_ids;
    my (@ids, @masks);
    for my $item (@batch) {
        my @row = @{$item->{ids}};
        my $len = @row;
        push @row, ($pad) x ($seq - $len);
        push @ids, \@row;
        push @masks, [ (1) x $len, (0) x ($seq - $len) ];
    }
    my @vectors = $onnx->embed_batch(\@ids, \@masks);
    die "ONNX returned an unexpected number of vectors\n" unless @vectors == @batch;
    for my $i (0 .. $#batch) {
        push @{$by_record{$batch[$i]{record}}}, { %{$batch[$i]{passage}}, vector => $vectors[$i] };
    }
}

# Only after every batch has succeeded do we modify the in-memory XML DOM.
for my $record (@records) {
    my $passages = $by_record{$record} // [];
    $xml->add_passages($record, $passages,
        model => $o{model_name}, revision => $o{revision}, dimensions => $o{dimension});
}

# Write to a temporary file in the destination directory. A same-filesystem
# rename is atomic on normal local filesystems, so an existing output is not
# replaced by a half-written document if serialization fails.
my $outdir = dirname(File::Spec->rel2abs($o{output}));
my ($tmpfh, $tmpfile) = tempfile('.' . basename($o{output}) . '.XXXXXX', DIR => $outdir, UNLINK => 0);
close $tmpfh;
eval {
    $xml->to_file($tmpfile);
    rename $tmpfile, $o{output} or die "Cannot rename '$tmpfile' to '$o{output}': $!\n";
    1;
} or do {
    my $err = $@ || 'Unknown output error';
    unlink $tmpfile if -e $tmpfile;
    die $err;
};
print "Processed $record_count records; wrote $o{output}\n";
