# LSMB Semantic Search with Embeddings

[Go here for a good base explanation](https://bitesizedchunks.com/courses/ai-engineering/lessons/214-embeddings-vs-full-text-search)

For semantic search we need the original help text and the embedding vectors in the database.

Then a view can request the help directly from the database because it already knows the context or a user may search help.  

For direct help, the view can simply load the Help text using the correct key from the database.

When the user searches for semantic help, LSMB vectorizes the search text using the hugging face sentence embedding models and then pgvector calculates the L2 distance between the search text vectors and each help row vectors in the database and returns the best matches.  The static help vectors are stored in the database so they don't have to be recalculated each search.  Since vectors can be indexed the search does not need to iterate the help rows.

The `help` table will also contain topic columns so that each help text row can be effectively used with full text search or refined with semantic search.

Remember that full-text search finds exactly what was searched for; embeddings find what you meant to search for.

## Prototype Limitations

There are multiple ways to make semantic search multilingual including using multilingual models and mapping English to other languages. For our prototyping we will be using only English. Incorporating other languages should only require minor modifications to the process.

We are using local models in the prototype that do not require network connections or API keys. The tradeoff here is that the local model must be stored within LSMB. 

OpenAI, Cohere, Anthropic and others have network APIs to do the same functions. Of course, these have issues related to complexity, requiring a network connection, API keys, capacity limits, cost, etc. The upside is that the APIs reduce the size the LSMB distribution.

We expect the model chosen (`all-MiniLM-L6-v2`), for the prototype, might not match LSMB's needs.  For an extreme example, models trained on old english poetry will not work well with modern accounting terms and usage. We picked a generic model to start with, but may need to change or create our own models once we see the performance and quality in our usage.

## Ubuntu 26.04 LTS Testing Configuration

None of the semantic help required libs have been added to any of the installation code.

For testing the prototype you will need to have a fully functioning 1.14 dev docker install and then add the following to the running docker images:

```bash
# Searchable Help Postgres specific libs
docker exec -it -u 0 ldmaster_db apt update -y
docker exec -it -u 0 ldmaster_db apt upgrade -y
docker exec -it -u 0 ldmaster_db apt -y install postgresql-19-pgvector

# Searchable Help LSMB specific libs
docker exec -it -u 0 ldmaster_lsmb apt -y install perl cpanminus pdl pkg-config gcc g++ make libonnxruntime-dev libcrypt-dev libextutils-cppguess-perl
docker exec -it -u 0 ldmaster_lsmb apt -y install libxml-perl
docker exec -it -u 0 ldmaster_lsmb cpanm Getopt::Long
docker exec -it -u 0 ldmaster_lsmb cpanm PDL::ML::Engine::ONNX

docker exec -it -u 0 ldmaster_lsmb bash -c $'mkdir -p models/all-MiniLM-L6-v2'
docker exec -it -u 0 ldmaster_lsmb bash -c $'cd models/all-MiniLM-L6-v2 && wget https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/onnx/model.onnx'
docker exec -it -u 0 ldmaster_lsmb bash -c $'cd models/all-MiniLM-L6-v2 && wget https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/vocab.txt'
docker exec -it -u 0 ldmaster_lsmb bash -c $'cd models/all-MiniLM-L6-v2 && wget https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/tokenizer.json' #
docker exec -it -u 0 ldmaster_lsmb bash -c $'cd models/all-MiniLM-L6-v2 && wget https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/config.json'

```

## Initial Sentence Embedding Transformer Models

The `models` directory should now contain the sentence transformers used for semantic search help.

For example:

```bash
ledgersmb# ll ledgersmb/models/all-MiniLM-L6-v2
total 87M
-rw-r--r-- 1 root  612 Dec 19 13:42 config.json
-rw-r--r-- 1 root  87M Dec 19 13:42 model.onnx
-rw-r--r-- 1 root 456K Dec 19 13:42 tokenizer.json
-rw-r--r-- 1 root 227K Dec 19 13:42 vocab.txt

```

## Using the Models

To convert the help text input XML into embedded help with vectors using the above models:

```bash
cd ledgersmb
perl bin/embed-xml.pl --input locale/help-input.xml \
--output locale/help-embeddings.xml \
--model-dir models/all-MiniLM-L6-v2 \
--model-name model
```

The `locale/help-embeddings.xml` file is the data that will be loaded into the `help` table and used for semantic searching.

## Development Notes

Each 384 dimension help vector in the database takes about 1.544 kB, instead of 4.812 kB in xml. This does not include any help text.

`gzip` provides about 50% reduction for help-embeddings.xml

## Initial Testing

We used a LLM to scan existing help documents and generate an initial XML file (`locale/help-input.xml`) with these 23 topics:

| Area             | Topics                                                |
| ---------------- | ----------------------------------------------------- |
| Initial setup    | First login, defaults, Chart of Accounts              |
| Contacts         | Customers, vendors, credit accounts, contact searches |
| Goods & Services | Parts, services, assemblies, inventory groups         |
| Purchasing       | RFQs, quotations, purchase orders, receiving          |
| Sales            | Sales orders, invoicing, invoice corrections          |
| Cash & Banking   | Receipts, payments, reconciliation                    |
| Tax reporting    | Tax forms, 1099-MISC, 1099-INT, troubleshooting       |
| Administration   | Users, permissions, company settings                  |
| Reporting        | AR/AP aging, general ledger, financial statements     |
