# app.py
"""
A minimal, production‑ready AI‑powered Prompt Structuring & Refinement
application built with Flask (Python) and vanilla JavaScript.

Features:
- Raw text input with word/character counters.
- Multiple output modes (Clean, Professional, Advanced, Technical,
  Concise, Detailed).
- AI processing via OpenAI API (fallback to rule‑based cleaning if key
  missing).
- Dark/Light theme toggle, responsive layout.
- Copy‑to‑clipboard, download as TXT/Markdown.
- Before‑and‑after comparison, loading indicator, error handling.
"""

import os
import re
import json
from flask import Flask, request, jsonify, render_template_string
import openai

app = Flask(__name__)

# ----------------------------------------------------------------------
# Configuration
# ----------------------------------------------------------------------
OPENAI_API_KEY = os.getenv("OPENAI_API_KEY")
if OPENAI_API_KEY:
    openai.api_key = OPENAI_API_KEY

# ----------------------------------------------------------------------
# Helper functions
# ----------------------------------------------------------------------
def rule_based_clean(raw: str) -> str:
    """
    Very simple rule‑based cleaning:
    - Remove duplicate consecutive words.
    - Trim whitespace.
    - Ensure sentences end with a period.
    - Remove excessive punctuation.
    """
    # Remove duplicate words (case‑insensitive)
    raw = re.sub(r'\b(\w+)\s+\1\b', r'\1', raw, flags=re.IGNORECASE)

    # Replace multiple punctuation marks with a single one
    raw = re.sub(r'([.!?]){2,}', r'\1', raw)

    # Ensure each sentence ends with a period
    sentences = re.split(r'(?<=[.!?])\s+', raw.strip())
    cleaned = ' '.join([s if s.endswith(('.', '!', '?')) else s + '.' for s in sentences])

    # Collapse multiple spaces
    cleaned = re.sub(r'\s+', ' ', cleaned).strip()
    return cleaned

def generate_prompt(raw_text: str, mode: str) -> dict:
    """
    Generate a refined prompt using OpenAI or rule‑based fallback.
    Returns a dict with keys: refined_prompt, explanation.
    """
    if OPENAI_API_KEY:
        # Construct system prompt
        system_prompt = (
            "You are a Prompt Architect. Your job is to transform raw, "
            "unstructured user input into a clear, logically organized, "
            "professional prompt suitable for AI models. Follow these rules:\n"
            "1. Preserve the user's original intent and meaning.\n"
            "2. Do not add new information or invent requirements.\n"
            "3. Correct grammar, spelling, and punctuation.\n"
            "4. Remove repetition and redundant wording.\n"
            "5. Organize content into logical sections: Role, Objective, "
            "Context, Instructions, Requirements, Constraints, Output Format, "
            "Quality Standards.\n"
            "6. Highlight any ambiguous or contradictory parts in a separate "
            "section called 'Ambiguities' or 'Contradictions'.\n"
            f"7. Produce the output in the requested style: {mode}.\n"
            "8. Return a JSON object with keys 'refined_prompt' and "
            "'explanation'."
        )

        # User message
        user_msg = f"Raw input:\n{raw_text}"

        try:
            response = openai.ChatCompletion.create(
                model="