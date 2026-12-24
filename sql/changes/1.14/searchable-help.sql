-- Searchable help storage for LedgerSMB.
--
-- This migration creates storage only. It deliberately does not import
-- help-embeddings.xml or insert any help content.
--
-- Requires the pgvector extension to be installed on the PostgreSQL
-- server. The database role running this migration must be allowed to
-- create the extension if it is not already installed in this database.

CREATE EXTENSION IF NOT EXISTS vector;

--
-- Classification and provenance vocabularies
--

CREATE TYPE help_documentation_purpose AS ENUM (
    'user',
    'developer',
    'installer'
);

COMMENT ON TYPE help_documentation_purpose IS
$$The expected usage of this help entry is by the user, developer, or installer. It is expected that user help will be shown during normal
use of 'login.pl'. Developer and Installer help will only be available from 'Setup.pl'.$$;

CREATE TYPE help_documentation_source AS ENUM (
    'lsmb_manually_generated',
    'lsmb_programmatically_generated',
    'lsmb_translator_provided',
    'local_manually_generated',
    'local_programmatically_generated',
    'local_translator_provided'
);

COMMENT ON TYPE help_documentation_source IS
$$Describes how the xml source was created. The release process may have code to update all help that is marked
'lsmb_programmatically_generated' or 'lsmb_translator_provided'.  The LSMB update process will not touch any other help. 
The local installer may have code that generates the required xml files and updates the database for any help entries
prefixed with 'local_'.$$;

--
-- Help topics
--
-- One row corresponds to one <entry> in help-embeddings.xml.
-- The XML wrapper is not stored. Its scalar attributes and elements are
-- represented by columns; source_text stores the authored source as text
-- in the format identified by source_format.
--

CREATE TABLE help_documentation (
    id                      integer PRIMARY KEY,
    title                   text NOT NULL,
    purpose                 help_documentation_purpose NOT NULL,
    source_format           text NOT NULL,
    source                  help_documentation_source NOT NULL,
    source_text             text NOT NULL,
    embedding_model         text NOT NULL,
    embedding_dimensions    smallint NOT NULL,
    embedding_normalization text NOT NULL,
    segmentation            text NOT NULL,

    CONSTRAINT help_documentation_dimensions_ck
        CHECK (embedding_dimensions = 384),
    CONSTRAINT help_documentation_normalization_ck
        CHECK (embedding_normalization = 'l2')
);

COMMENT ON TABLE help_documentation IS
$$Stores searchable-help topics and their editable source text and metadata.
Each row corresponds to an <entry> in the searchable-help XML interchange file.
The interchange XML itself is not stored in the database.$$;

COMMENT ON COLUMN help_documentation.id IS
$$Stable help-entry identifier taken from the XML entry id attribute.$$;

COMMENT ON COLUMN help_documentation.title IS
$$Human-readable title taken from the XML entry's title element.$$;

COMMENT ON COLUMN help_documentation.purpose IS
$$Primary intended audience/use of this help topic: user, developer, or installer.$$;

COMMENT ON COLUMN help_documentation.source_format IS
$$Format of source_text, for example html, markdown, plain_text, or a template
language identifier. This is free text so additional formats can be introduced
without changing the schema.$$;

COMMENT ON COLUMN help_documentation.source IS
$$Provenance category describing how the source was created. Add enum values
through a schema migration when new provenance categories are required.$$;

COMMENT ON COLUMN help_documentation.source_text IS
$$Human-editable help source in its declared source_format. This is text, not
an XML-typed column; the stored content may be HTML, Markdown, plain text, or
template-language source.$$;

COMMENT ON COLUMN help_documentation.embedding_model IS
$$Model identifier recorded on the XML <passages> element.$$;

COMMENT ON COLUMN help_documentation.embedding_dimensions IS
$$Number of dimensions in the generated passage embeddings. This schema
currently supports the 384-dimensional all-MiniLM-L6-v2 output.$$;

COMMENT ON COLUMN help_documentation.embedding_normalization IS
$$Normalization method recorded by the embedding pipeline; currently l2.$$;

COMMENT ON COLUMN help_documentation.segmentation IS
$$Passage segmentation identifier recorded by the embedding pipeline.$$;

--
-- Searchable passages
--
-- One row corresponds to one <passage> within an entry's <passages>
-- element. Passage IDs are local to their parent help entry.
--

CREATE TABLE help_passage (
    help_id     integer NOT NULL
                REFERENCES help_documentation(id) ON DELETE CASCADE,
    passage_id  integer NOT NULL,
    content     text NOT NULL,
    embedding   vector(384) NOT NULL,

    PRIMARY KEY (help_id, passage_id)
);

COMMENT ON TABLE help_passage IS
$$Stores the independently searchable text passages and their pgvector
embeddings. Each row corresponds to one <passage> in the XML interchange file.$$;

COMMENT ON COLUMN help_passage.help_id IS
$$References the help topic to which this passage belongs.$$;

COMMENT ON COLUMN help_passage.passage_id IS
$$Passage identifier from the XML; unique only within a help topic.$$;

COMMENT ON COLUMN help_passage.content IS
$$Text submitted to the embedding model for this passage. This is not the help text shown as the result of the search
as it may contain the title and other helper information.$$;

COMMENT ON COLUMN help_passage.embedding IS
$$384-dimensional L2-normalized embedding for the passage.$$;

--
-- Approximate nearest-neighbor index for cosine-distance searches.
-- The source embeddings are L2-normalized; cosine and Euclidean distance
-- therefore produce equivalent nearest-neighbor ordering.
--

CREATE INDEX help_passage_embedding_hnsw_idx
    ON help_passage
    USING hnsw (embedding vector_cosine_ops);

COMMENT ON INDEX help_passage_embedding_hnsw_idx IS
$$Approximate nearest-neighbor index for cosine-distance searches.
The source embeddings are L2-normalized; cosine and Euclidean distance
therefore produce equivalent nearest-neighbor ordering.$$;