#!/usr/bin/env python3
"""
build_vector_store.py

Build a local FAISS vector store from JSONL documents.
Usage examples:
  python tools/knowledge/build_vector_store.py --input data/knowledge_corpus/financial_mgmt_full.jsonl

Requirements:
  - Prefer: sentence-transformers, faiss-cpu, numpy
  - Fallback: openai (requires OPENAI_API_KEY) + numpy + faiss-cpu

The script will:
  - Read JSONL input (each line is a JSON object with `text` and `id`)
  - Chunk long texts into passages (~500 chars)
  - Create embeddings using local sentence-transformers model or OpenAI
  - Store FAISS index at `--index` and metadata (JSON) at `--meta`

"""
import argparse
import json
import math
import os
import sys
from typing import List, Dict


def load_jsonl(path: str) -> List[Dict]:
    out = []
    with open(path, 'r', encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if not line: continue
            out.append(json.loads(line))
    return out


def chunk_text(text: str, max_chars: int = 500) -> List[str]:
    # naive chunk by sentences / approximate split
    if len(text) <= max_chars:
        return [text.strip()]
    parts = []
    cur = ''
    for sent in text.replace('\n', ' ').split('. '):
        if cur and len(cur) + len(sent) + 1 > max_chars:
            parts.append(cur.strip())
            cur = sent
        else:
            cur = (cur + '. ' + sent) if cur else sent
    if cur:
        parts.append(cur.strip())
    # final fallback to ensure chunks < max_chars
    final = []
    for p in parts:
        if len(p) <= max_chars:
            final.append(p)
        else:
            for i in range(0, len(p), max_chars):
                final.append(p[i:i+max_chars].strip())
    return final


def get_embeddings_texts(texts: List[str], model_name_local='all-MiniLM-L6-v2') -> List[List[float]]:
    """
    Try local sentence-transformers; otherwise fall back to OpenAI (requires OPENAI_API_KEY).
    """
    try:
        from sentence_transformers import SentenceTransformer
        model = SentenceTransformer(model_name_local)
        embs = model.encode(texts, show_progress_bar=True, convert_to_numpy=True)
        return embs.tolist()
    except Exception as e:
        print('Local sentence-transformers unavailable or failed:', e, file=sys.stderr)
        print('Falling back to OpenAI embeddings. Make sure OPENAI_API_KEY is set.', file=sys.stderr)
        try:
            import openai
            key = os.environ.get('OPENAI_API_KEY')
            if not key:
                raise RuntimeError('OPENAI_API_KEY env var not set')
            openai.api_key = key
            # use text-embedding-3-small or text-embedding-3-large depending on account
            model = 'text-embedding-3-small'
            batch = 32
            embs = []
            for i in range(0, len(texts), batch):
                chunk = texts[i:i+batch]
                resp = openai.Embeddings.create(input=chunk, model=model)
                for r in resp['data']:
                    embs.append(r['embedding'])
            return embs
        except Exception as oe:
            print('OpenAI embeddings failed:', oe, file=sys.stderr)
            raise RuntimeError('No embedding provider available')


def build_index(embeddings, dim: int):
    try:
        import faiss
    except Exception as e:
        raise RuntimeError('faiss not installed: %s' % e)
    import numpy as np
    xb = np.array(embeddings, dtype='float32')
    index = faiss.IndexFlatL2(dim)
    index.add(xb)
    return index


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--input', default='data/knowledge_corpus/financial_mgmt_full.jsonl')
    p.add_argument('--index', default='data/knowledge_corpus/faiss.index')
    p.add_argument('--meta', default='data/knowledge_corpus/faiss_meta.json')
    p.add_argument('--max-chars', type=int, default=600)
    p.add_argument('--model-local', default='all-MiniLM-L6-v2')
    args = p.parse_args()

    docs = load_jsonl(args.input)
    passages = []
    meta = []
    for d in docs:
        text = d.get('text') or d.get('content') or ''
        if not text: continue
        chunks = chunk_text(text, max_chars=args.max_chars)
        for i, c in enumerate(chunks):
            pid = f"{d.get('id','doc')}_{i}"
            passages.append(c)
            meta.append({
                'id': pid,
                'source_id': d.get('id'),
                'source': d.get('source'),
                'label': d.get('label'),
                'text': c,
            })

    if not passages:
        print('No passages found, aborting.')
        return

    print(f'Creating embeddings for {len(passages)} passages...')
    embs = get_embeddings_texts(passages, model_name_local=args.model_local)
    dim = len(embs[0])
    print('Embedding dimension:', dim)

    print('Building FAISS index...')
    index = build_index(embs, dim)

    # persist
    try:
        import faiss
        faiss.write_index(index, args.index)
        print('Index saved to', args.index)
    except Exception as e:
        print('Failed to save FAISS index:', e, file=sys.stderr)

    with open(args.meta, 'w', encoding='utf-8') as f:
        json.dump(meta, f, ensure_ascii=False, indent=2)
    print('Metadata saved to', args.meta)
    print('Done.')


if __name__ == '__main__':
    main()
