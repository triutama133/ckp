#!/usr/bin/env python3
"""
query_vector_store.py

Query the FAISS vector store created by `build_vector_store.py`.
Usage:
  python tools/knowledge/query_vector_store.py --query "How to save for emergency fund?" --k 5

"""
import argparse
import json
import os
import sys


def load_meta(path: str):
    with open(path, 'r', encoding='utf-8') as f:
        return json.load(f)


def get_embedding(texts, model_name_local='all-MiniLM-L6-v2'):
    try:
        from sentence_transformers import SentenceTransformer
        model = SentenceTransformer(model_name_local)
        embs = model.encode(texts, show_progress_bar=False, convert_to_numpy=True)
        return embs.tolist()
    except Exception:
        try:
            import openai
            key = os.environ.get('OPENAI_API_KEY')
            if not key:
                raise RuntimeError('OPENAI_API_KEY not set and sentence-transformers unavailable')
            openai.api_key = key
            resp = openai.Embeddings.create(input=texts, model='text-embedding-3-small')
            return [r['embedding'] for r in resp['data']]
        except Exception as e:
            raise RuntimeError('No embedding provider available: %s' % e)


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--index', default='data/knowledge_corpus/faiss.index')
    p.add_argument('--meta', default='data/knowledge_corpus/faiss_meta.json')
    p.add_argument('--query', required=True)
    p.add_argument('--k', type=int, default=5)
    args = p.parse_args()

    try:
        import faiss
        import numpy as np
    except Exception as e:
        print('faiss / numpy required:', e, file=sys.stderr)
        sys.exit(1)

    if not os.path.exists(args.index) or not os.path.exists(args.meta):
        print('Index or meta not found. Run build_vector_store.py first.')
        sys.exit(1)

    # load index
    try:
        index = faiss.read_index(args.index)
    except Exception as e:
        print('Failed to read index:', e, file=sys.stderr)
        sys.exit(1)

    meta = load_meta(args.meta)

    q_emb = get_embedding([args.query])[0]
    xb = np.array([q_emb], dtype='float32')
    D, I = index.search(xb, args.k)
    D = D[0].tolist()
    I = I[0].tolist()

    results = []
    for score, idx in zip(D, I):
        if idx < 0 or idx >= len(meta):
            continue
        m = meta[idx]
        results.append({'score': float(score), 'meta': m})

    print(json.dumps({'query': args.query, 'results': results}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
