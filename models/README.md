# Sentence Embedding Transformer Models

This directory contains the sentence transformers used for searchable help.

For example:

```bash
root@lsmb:/srv/ledgersmb# ll models/all-MiniLM-L6-v2
total 87M
-rw-r--r-- 1 root  612 Dec 19 13:42 config.json
-rw-r--r-- 1 root  87M Dec 19 13:42 model.onnx
-rw-r--r-- 1 root 456K Dec 19 13:42 tokenizer.json
-rw-r--r-- 1 root 227K Dec 19 13:42 vocab.txt

```

## Downloading the Sentence Transformers

These models have to be downloaded in order to used by LedgerSMB.

Typically that is something like the following:

```bash
cd ~/ledgersmb/models/all-MiniLM-L6-v2
wget https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/onnx/model.onnx
wget https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/vocab.txt
wget https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/tokenizer.json
wget https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/config.json

```

## Using the Models

To convert the help XML into vectors using the models:

```bash
cd ~/ledgersmb
perl bin/embed-xml.pl --input locale/help-input.xml \
--output locale/help-embeddings.xml \
--model-dir models/all-MiniLM-L6-v2 \
--model-name model
```

## Development Notes

Each help vector in the database will only take 1.544 kB, instead of 4.812 kB in xml. This does not include any help text.

gzip provides about 50% reduction for help-embeddings.xml
