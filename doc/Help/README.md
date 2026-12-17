# LedgerSMB help-documentation embedding generator

A Perl-only XML transformation pipeline. It reads documentation records, creates
passages, runs local ONNX inference, and writes passage text plus normalized
384-dimensional vectors into a new XML document. It does not connect to
PostgreSQL and does not implement search.

## Important model requirement

Put the **same-revision** files for `sentence-transformers/all-MiniLM-L6-v2`
under `models/all-MiniLM-L6-v2/`:

- `model.onnx` — BERT encoder ONNX graph whose output is token-level hidden states
- `vocab.txt` — matching uncased WordPiece vocabulary

The code expects model inputs named `input_ids`, `attention_mask`, and
`token_type_ids`, and a token-level output named `last_hidden_state` (or the
first output if the graph uses another name). The ONNX graph must return
`[batch, sequence, 384]` token embeddings. A graph that already returns pooled
sentence vectors is not compatible with this mean-pooling implementation.

Use a pinned model revision and record it in your deployment notes. Do not mix
`model.onnx` and `vocab.txt` from different revisions.

## Dependencies

Perl modules:

- XML::LibXML
- Unicode::Normalize
- Getopt::Long (core)
- PDL
- PDL::ML::Engine::ONNX

Install the Perl modules with your normal CPAN client, for example:

```sh
cpanm XML::LibXML Unicode::Normalize PDL PDL::ML::Engine::ONNX
```

`PDL::ML::Engine::ONNX` requires a working ONNX Runtime installation as
provided by its build/runtime dependency. Verify that it loads before running
the full job:

```sh
perl -MPDL -MPDL::ML::Engine::ONNX -e 'print PDL::ML::Engine::ONNX::onnx_version(), "\n"'
```

## Example input

```xml
<?xml version="1.0" encoding="UTF-8"?>
<help-documentation>
  <entry id="1001">
    <title>Vendor Management</title>
    <text>
      <h1>Creating a vendor</h1>
      <p>Open the vendor screen from the menu.</p>
      <p>Enter the vendor name and address, then save the record.</p>
      <h2>Payment details</h2>
      <p>Payment terms can be configured on the vendor record.</p>
    </text>
  </entry>
</help-documentation>
```

## Run

From this directory:

```sh
perl -Ilib bin/embed-xml.pl \
  --input example-input.xml \
  --output example-embedded.xml \
  --model-dir models/all-MiniLM-L6-v2
```

Useful options:

```text
--record-xpath '//entry'
--title-xpath './title'
--content-xpath './text'
--paragraph-xpath './/p | .//li | .//pre | .//code'
--target-tokens 160
--overlap-tokens 24
--max-tokens 256
--batch-size 16
--model-name all-MiniLM-L6-v2
--model-revision <pinned-revision>
```

The default selectors match the example XML. The content XPath selects the
container; paragraph XPath selects block-level text inside it. Headings are
tracked as context and included in passage text, but are not modified in the
source XML. If a record has no matching block elements, its content container's
text content is treated as one block.

The script writes to a temporary file in the destination directory and renames
it to the requested output path only after successful processing. The input is
never modified.

## Output shape

Each input `<entry>` receives a sibling `<passages>` element. Each `<passage>`
contains `<content>` and `<embedding>` children. Embedding values are
space-separated decimal floats. The `<passages>` element records model,
dimension, normalization, segmentation parameters, and tokenizer type.

## How the program is organized

The command-line program is intentionally an orchestration layer. The modules
under `lib/LedgerSMB/Help/` each own one responsibility:

- `XML.pm` parses the source document, locates records using XPath, extracts
  headings and text blocks, and adds the generated passage elements. It does
  not know anything about ONNX or vector mathematics.
- `Normalize.pm` performs the Unicode and case normalization used before
  tokenization.
- `Tokenizer.pm` maps normalized text to integer WordPiece token IDs using
  the model's `vocab.txt`. It does not add `[CLS]`/`[SEP]` or pad sequences;
  the driver does those steps because they depend on model input limits/batches.
- `Segment.pm` combines related paragraphs and splits long content into
  overlapping passages. It uses the tokenizer to measure passage lengths.
- `ONNX.pm` builds PDL input tensors, runs the ONNX Runtime session, mean-pools
  token vectors using the attention mask, and L2-normalizes the result.
- `embed-xml.pl` connects these pieces, batches inference, maps each vector
  back to its source record, and writes the completed XML safely.

### One record through the pipeline

1. XPath selects an `<entry>` record. The title and ordered heading/paragraph
   blocks are extracted from its `<text>` element.
2. The segmenter creates passage strings. Each passage includes the record title
   and current heading as context, followed by the passage body.
3. The tokenizer converts the passage to vocabulary IDs. The driver adds
   `[CLS]` and `[SEP]`, then pads sequences within each inference batch.
4. `attention_mask` contains `1` for real tokens and `0` for padding.
   `token_type_ids` are all zero because these are single-sequence inputs.
5. ONNX returns one hidden-state vector per token. The adapter averages only
   the non-padding token vectors and normalizes the resulting 384 values to
   unit length.
6. The passage text and vector are added under a `<passages>` element on the
   original record. The original documentation nodes remain in the XML.

### Re-running the program

The program always reads the original input file and writes a separate output
file. If the input already contains a direct-child `<passages>` element, that
element is replaced in the in-memory output DOM; it is not included in the
text extraction XPath by default. Do not use a previous generated output as
the source unless that is intentional.

### Important implementation contracts

- The vocabulary line order defines token IDs. Never edit or reorder `vocab.txt`.
- The ONNX graph must expose the three BERT input names expected by the adapter
  and token-level hidden states, not pre-pooled sentence vectors.
- The model hidden dimension and `--dimension` must agree (384 for this model).
- The maximum sequence length includes `[CLS]` and `[SEP]`. The defaults reserve
  those two positions when segmenting.
- Passage vectors are already L2-normalized. The downstream PostgreSQL import
  should store the exact values; the later search component can use pgvector
  distance operations independently.
- `--model-revision` is metadata supplied by the operator. The program does not
  download models or verify that the files actually correspond to that revision.

## Initial validation checklist

1. Run with a small input file and inspect generated XML.
2. Confirm the model's input and output names with `bin/inspect-model.pl`.
3. Compare at least one generated vector with a trusted reference implementation
   using the exact same model revision, tokenizer, mean pooling, and L2 norm.
4. Confirm the resulting vector contains exactly 384 finite values.
5. Only then process the full documentation export.

The ONNX bridge and PDL array layout are version-sensitive. The adapter checks
model names and output dimensions at runtime; validate it on your target OS and
installed PDL/ONNX Runtime versions before treating generated vectors as
production data.
