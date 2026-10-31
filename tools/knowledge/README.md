Knowledge tools

This folder contains small utilities to build a local retrieval layer from the curated corpus.

1) build_vector_store.py
   - Reads a JSONL corpus (`data/knowledge_corpus/*.jsonl`)
   - Chunks long texts
   - Produces embeddings (prefers local `sentence-transformers`, falls back to OpenAI `Embeddings`)
   - Builds a FAISS index and writes metadata JSON

2) query_vector_store.py
   - Query the FAISS index and returns top-k passages

Quick start (recommended in a venv):

```bash
python3 -m venv .venv
. .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install sentence-transformers faiss-cpu numpy
# If you prefer OpenAI instead of local models:
# python -m pip install openai

# Build index
python tools/knowledge/build_vector_store.py --input data/knowledge_corpus/financial_mgmt_full.jsonl --index data/knowledge_corpus/faiss.index --meta data/knowledge_corpus/faiss_meta.json

# Query
python tools/knowledge/query_vector_store.py --query "How do I start saving for emergency fund?" --k 5
```

Notes:
- Local `sentence-transformers` is preferred for privacy/offline use.
- If using OpenAI embeddings, set `OPENAI_API_KEY` in the environment.
- The scripts are intentionally simple and can be extended to store vectors in other DBs (Annoy, Milvus, Weaviate, etc.).
