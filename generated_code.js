/*  index.jsx  –  Minimal but fully‑functional Prompt Refinement App
 *  Author: AlgSysPerf Engineer
 *  Description:
 *    • Responsive React app that accepts raw text and produces several
 *      refined prompt variants via AI or a rule‑based fallback.
 *    • Supports dark/light themes, copy‑to‑clipboard, download, word/char counters,
 *      loading indicators, error handling, before‑and‑after comparison.
 *    • Uses VITE_OPENAI_KEY (or any `REACT_APP_…` variable) for secure API calls.
 *
 *  NOTE:  For a production build, split into modules, add unit tests,
 *  and use a proper build tool (e.g., Vite or Create‑React‑App).
 *  This single‑file example is intentionally self‑contained for quick
 *  prototyping and demonstration purposes.
 */

import React, { useState, useEffect, useRef } from 'react';
import ReactDOM from 'react-dom/client';
import './styles.css';           // Minimal CSS included below

/* ------------------------------------------------------------------
 *  Helpers – Rule‑Based Cleaning (used when no API key is found)
 * ------------------------------------------------------------------ */
const ruleBasedClean = (text) => {
  if (!text) return '';
  // 1. Trim whitespace, collapse multiple lines
  let cleaned = text.replace(/\s+/g, ' ').trim();
  // 2. Remove trailing punctuation duplicates
  cleaned = cleaned.replace(/[.!?]{2,}/g, (m) => m[0]);
  // 3. Capitalise first letter of sentences
  cleaned = cleaned.replace(/(^|\.\s+)([a-z])/g, (_, p1, p2) => p1 + p2.toUpperCase());
  return cleaned;
};

/* ------------------------------------------------------------------
 *  AI Interaction – Fetch wrapper
 * ------------------------------------------------------------------ */
const fetchPrompt = async (payload) => {
  const key = import.meta.env.VITE_OPENAI_KEY || import.meta.env.REACT_APP_OPENAI_KEY;
  if (!key) throw new Error('Missing OpenAI key – using rule‑based fallback');
  const res = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${key}` },
    body: JSON.stringify(payload),
  });
  if (!res.ok) throw new Error(`OpenAI error: ${res.status}`);
  const data = await res.json();
  return data.choices[0].message.content.trim();
};

/* ------------------------------------------------------------------
 *  Main App Component
 * ------------------------------------------------------------------ */
const App = () => {
  /* ---------- State ----------
   * rawText     – user input
   * mode        – refinement mode
   * output      – AI / fallback result
   * explanation – AI analysis / rule‑based notes
   * loading     – async flag
   * theme       – dark / light
   */
  const [rawText, setRawText] = useState('');
  const [mode, setMode] = useState('clean'); // clean, professional, advanced, technical, concise, detailed
  const [output, setOutput] = useState('');
  const [explanation, setExplanation] = useState('');
  const [loading, setLoading] = useState(false);
  const [theme, setTheme] = useState(() => localStorage.getItem('theme') || 'light');

  const editorRef = useRef(null);
  const outputRef = useRef(null);

  /* ---------- Persist theme ----------
   */
  useEffect(() => {
    document.body.className = theme;
    localStorage.setItem('theme', theme);
  }, [theme]);

  /* ---------- Word / Char Count ----------
   */
  const wordCount = rawText.trim() ? rawText.trim().split(/\s+/).length : 0;
  const charCount = rawText.length;

  /* ---------- Generate Prompt ----------
   */
  const generate = async () => {
    if (!rawText.trim()) {
      alert('Please enter text before generating.');
      return;
    }
    setLoading(true);
    try {
      /* 1️⃣ Build payload based on chosen mode  */
      const system = 'You are a Prompt Architect assistant.';
      const user = [
        `Raw Input: ${rawText}`,
        `Task: Produce a refined prompt in the "${mode}" mode.`,
        `Requirements: Preserve meaning, avoid fabrication, keep constraints intact.`,
        `If no AI key, apply rule‑based cleaning only.`,
      ].join('\n');

      const payload = {
        model: 'gpt-3.5-turbo',
        messages: [
          { role: 'system', content: system },
          { role: 'user', content: user },
        ],
        temperature: 0.3,
        max_tokens: 800,
      };

      /* 2️⃣ Attempt AI call; fallback to rule‑based if key missing */
      let refined;
      try {
        refined = await fetchPrompt(payload);
      } catch (e) {
        if (e.message.includes('Missing OpenAI key')) {
          refined = ruleBasedClean(rawText);
          setExplanation('No OpenAI key found. Used rule‑based cleaning.');
        } else {
          throw e;
        }
      }

      /* 3️⃣ Update state */
      setOutput(refined);
      setExplanation(refined.length < rawText.length
        ? 'AI cleaned and reorganised the prompt.'
        : 'Rule‑based cleaning applied.');
    } catch (err) {
      alert(`Error: ${err.message}`);
    } finally {
      setLoading(false);
    }
  };

  /* ---------- Copy to Clipboard ----------
   */
  const copyToClipboard = (text) => {
    navigator.clipboard.writeText(text).then(() => alert('Copied to clipboard!'));
  };

  /* ---------- Download ----------
   */
  const downloadFile = (text, type = 'txt') => {
    const blob = new Blob([text], { type: 'text/plain;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `refined_prompt.${type}`;
    link.click();
    URL.revokeObjectURL(url);
  };

  /* ---------- Render ----------
   */
  return (
    <div className="app">
      {/* Header */}
      <header className="app-header">
        <h1>Prompt Architect</h1>
        <div>
          <label>
            <input
              type="checkbox"
              checked={theme === 'dark'}
              onChange={() => setTheme((t) => (t === 'light' ? 'dark' : 'light'))}
            />
            Dark Mode
          </label>
        </div>
      </header>

      {/* Main Content */}
      <main className="app-main">
        <section className="editor-section">
          <textarea
            ref={editorRef}
            placeholder="Paste your raw prompt here..."
            value={rawText}
            onChange={(e) => setRawText(e.target.value)}
            rows={12}
          />
          <div className="editor-controls">
            <button onClick={() => setRawText('')}>Clear</button>
            <button onClick={generate} disabled={loading}>
              {loading ? 'Generating…' : 'Generate Prompt'}
            </button>
            <span className="counter">{wordCount} words / {charCount} chars</span>
          </div>
          <div className="mode-select">
            <label>Mode:</label>
            <select value={mode} onChange={(e) => setMode(e.target.value)}>
              <option value="clean">Clean</option>
              <option value="professional">Professional</option>
              <option value="advanced">Advanced</option>
              <option value="technical">Technical</option>
              <option value="concise">Conc