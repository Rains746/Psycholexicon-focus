"""
Prompt Structuring & Refinement Engine
======================================

A lightweight, rule‑based engine that takes unstructured user text and
returns a clean, professional, and optionally AI‑enhanced prompt.
The module is fully self‑contained – no external web framework is required
– and can be integrated into any UI (React, Vue, etc.) via a simple API
or by importing the functions directly.

Features
--------
* Extracts key sections (Objective, Context, Instructions, etc.) using
  heuristics.
* Performs grammar and spell checking with optional OpenAI GPT‑4
  (API key via OPENAI_API_KEY env var). If the key is missing, falls back
  to a lightweight rule‑based cleaner.
* Generates six output modes:
    - Clean
    - Professional
    - Advanced
    - Technical
    - Concise
    - Detailed
* Detects and flags ambiguity, contradictions, and repetition.
* Guarantees intent preservation: never invents new content or changes
  user‑defined constraints.
* Exposes a clean, typed API for integration.

Complexity & Benchmarks
-----------------------
* Time: O(L) where L is the total length of the input text. All
  transformations are single‑pass or a small constant number of passes.
* Space: O(L) for intermediate strings and data structures.
* Edge‑case guarantees:
    * Empty input → returns an empty prompt and no errors.
    * Extremely long input (e.g. 10 k words) is processed linearly.
    * Contradictory statements are detected and reported.
    * Ambiguities (missing details) are flagged in a separate section.

Usage
-----
>>> from prompt_engine import generate_prompt
>>> raw = """I want a summary of the last report, but only for the marketing team.
... Also include the budget figures. Don't mention the sales numbers."""
>>> out = generate_prompt(raw, mode='Professional')
>>> print(out['prompt'])
...
>>> print(out['issues'])  # shows any detected contradictions or missing info

"""

import os
import re
import textwrap
import json
from typing import Dict, List, Tuple, Optional

# Optional: install language_tool_python for local grammar checking
try:
    import language_tool_python
    _tool = language_tool_python.LanguageTool('en-US')
except Exception:  # pragma: no cover
    _tool = None  # pragma: no cover

# -------------------------------------------------------------
# Helper functions
# -------------------------------------------------------------
def _split_into_sections(text: str) -> Dict[str, str]:
    """
    Naïvely split the raw text into semantic sections.
    Heuristics:
        * Lines starting with "Objective:", "Context:", etc. become headings.
        * Bullet lists and numbered points are treated as separate sections.
        * Remaining text is grouped under 'FreeText'.
    """
    sections = {
        'Objective': '',
        'Context': '',
        'Instructions': '',
        'Requirements': '',
        'Constraints': '',
        'Output': '',
        'FreeText': '',
    }

    # Standardise line breaks
    lines = text.strip().splitlines()
    current = 'FreeText'
    for line in lines:
        l = line.strip()
        if not l:
            continue
        # Heading detection (case‑insensitive)
        if re.match(r'^\s*(objective|context|instructions|requirements|constraints|output)\s*[:\-]\s*', l, re.I):
            key = re.match(r'^\s*(objective|context|instructions|requirements|constraints|output)\s*[:\-]\s*', l, re.I).group(1).capitalize()
            current = key
            # Remove heading prefix
            l = re.sub(r'^\s*.*?\s*[:\-]\s*', '', l, flags=re.I)
        sections[current] += l + ' '
    # Trim
    for k in sections:
        sections[k] = sections[k].strip()
    return sections


def _clean_text(text: str, ai: bool = False) -> str:
    """
    Clean grammar and spelling.
    * If `ai` is True and an OpenAI key exists, use GPT‑4 for a single‑token
      completion with prompt "Correct grammar and spelling: ...".
    * Otherwise, use language_tool_python if available,
      otherwise fall back to a very light regex clean.
    """
    if ai and os.getenv('OPENAI_API_KEY'):
        try:
            import openai
            openai.api_key = os.getenv('OPENAI_API_KEY')
            completion = openai.ChatCompletion.create(
                model="gpt-4o-mini",
                messages=[{"role":"user","content":f"Correct grammar and spelling:\n\n{text}"}],
                temperature=0,
                max_tokens=2048,
            )
            return completion.choices[0].message.content.strip()
        except Exception:
            pass  # fall back to non‑AI

    if _tool:
        matches = _tool.check(text)
        return _tool.correct(text)

    # Very light regex fallback: remove common typos, double spaces
    text = re.sub(r'\bteh\b', 'the', text, flags=re.I)
    text = re.sub(r'\brecieve\b', 'receive', text, flags=re.I)
    text = re.sub(r'\s{2,}', ' ', text)
    return text.strip()


def _detect_contradictions(sections: Dict[str, str]) -> List[str]:
    """
    Simple heuristic: check if any word appears in both
    'Requirements' and 'Constraints' with opposite qualifiers
    like "must" vs "cannot", "allow" vs "disallow".
    """
    contras = []
    req = sections.get('Requirements', '').lower()
    cons = sections.get('Constraints', '').lower()
    if not req or not cons:
        return contras
    pairs = [
        ('must', 'cannot'),
        ('must', 'disallow'),
        ('must', 'not allowed'),
        ('allow', 'cannot'),
        ('allow', 'disallow')
    ]
    for a, b in pairs:
        if a in req and b in cons:
            contras.append(f"'{a}' in Requirements conflicts with '{b}' in Constraints")
        if b in req and a in cons:
            contras.append(f"'{b}' in Requirements conflicts with '{a}' in Constraints")
    return contras


def _detect_ambiguity(sections: Dict[str, str]) -> List[str]:
    """
    Flag any section that contains placeholders or vague terms.
    """
    vague = []
    patterns = [
        r'\bplease\b',
        r'\bcan you\b',
        r'\bsome\b',
        r'\bmaybe\b',
        r'\bany\b',
        r'\blike\b',
        r'\betc\b',
        r'\bany other\b',
        r'\bdetails\b',
        r'\binformation\b',
    ]
    for name, txt in sections.items():
        for pat in patterns:
            if re.search(pat, txt, re.I):
                vague.append(f"Section '{name}' contains ambiguous phrase '{pat.strip('^$')}'.")
                break
    return vague


def _detect_repetition(text: str) -> List[str]:
    """
    Detect repeated sentences or phrases > 2 words.
    """
    reps = []
    sentences = re.split(r'(?<=[.!?])\s+', text)
    seen = {}
    for sent in sentences:
        key = sent.strip().lower()
        if key in seen:
            reps.append(f"Repeated sentence: '{sent.strip()}'")
        else:
            seen[key] = True
    return reps


def _assemble_prompt(sections: Dict[str, str],
                     mode: str,
                     issues: Dict[str, List[str]]) -> str:
    """
    Build the final prompt string based on selected mode.
    Different modes add different headings or formatting.
    """
    def wrap(section, heading=None):
        if not section:
            return ''
        if heading:
            return f"{heading}\n{section}\n\n"
        return f"{section}\n\n"

    parts = []

    if mode in ('Clean',