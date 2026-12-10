// Cargo.toml
// [package]
// name = "prompt_refiner"
// version = "0.1.0"
// edition = "2021"

// [dependencies]
// regex = "1.10"
// lazy_static = "1.4"
// clap = { version = "4.5", features = ["derive"] }
// anyhow = "1.0"

use anyhow::{Context, Result};
use clap::Parser;
use lazy_static::lazy_static;
use regex::Regex;
use std::fs::File;
use std::io::{self, Read};

/// Simple AI‑powered prompt structuring and refinement tool.
/// It parses raw user text into a structured prompt, preserving intent
/// while cleaning grammar, removing repetition, and detecting ambiguity.
///
/// The tool is intentionally minimalistic and does not perform real
/// language‑model inference; instead it relies on handcrafted heuristics.
/// This keeps the implementation fast (O(n) time) and memory‑efficient.
#[derive(Parser, Debug)]
#[command(name = "prompt_refiner")]
#[command(about = "Structuring and refining prompts", long_about = None)]
struct Args {
    /// Input file (defaults to stdin)
    #[arg(short, long)]
    file: Option<String>,
    /// Output file (defaults to stdout)
    #[arg(short, long)]
    out: Option<String>,
    /// If set, only perform rule‑based cleaning without AI inference
    #[arg(long)]
    rule_only: bool,
}

#[derive(Debug, Default)]
struct PromptParts {
    objective: Vec<String>,
    context: Vec<String>,
    instructions: Vec<String>,
    requirements: Vec<String>,
    constraints: Vec<String>,
    output: Vec<String>,
    formatting: Vec<String>,
    missing: Vec<String>,
}

fn main() -> Result<()> {
    let args = Args::parse();

    // Read input
    let mut raw_input = String::new();
    if let Some(file_name) = args.file {
        let mut file = File::open(&file_name)
            .with_context(|| format!("Failed to open input file `{}`", file_name))?;
        file.read_to_string(&mut raw_input)
            .with_context(|| "Failed to read input file")?;
    } else {
        io::stdin()
            .read_to_string(&mut raw_input)
            .with_context(|| "Failed to read from stdin")?;
    }

    // Process
    let refined = refine_prompt(&raw_input, args.rule_only)?;

    // Write output
    let output_text = format_refined(&refined);
    if let Some(out_file) = args.out {
        let mut f = File::create(&out_file)
            .with_context(|| format!("Failed to create output file `{}`", out_file))?;
        f.write_all(output_text.as_bytes())
            .with_context(|| "Failed to write to output file")?;
    } else {
        println!("{}", output_text);
    }

    Ok(())
}

/// Main entry point for refining a raw prompt.
fn refine_prompt(raw: &str, rule_only: bool) -> Result<PromptParts> {
    let mut parts = PromptParts::default();

    // Very basic tokenization: split on punctuation + keep sentence boundaries.
    let sentences = split_into_sentences(raw);

    // Heuristic classification
    for sent in &sentences {
        if sent.trim().is_empty() {
            continue;
        }

        let sent_clean = sent.trim();

        // Detect missing/ambiguous info
        if is_ambiguous(sent_clean) {
            parts.missing.push(sent_clean.to_string());
            continue;
        }

        // Classify by simple keyword heuristics
        if is_objective(sent_clean) {
            parts.objective.push(sent_clean.to_string());
        } else if is_context(sent_clean) {
            parts.context.push(sent_clean.to_string());
        } else if is_instruction(sent_clean) {
            parts.instructions.push(sent_clean.to_string());
        } else if is_requirement(sent_clean) {
            parts.requirements.push(sent_clean.to_string());
        } else if is_constraint(sent_clean) {
            parts.constraints.push(sent_clean.to_string());
        } else if is_output(sent_clean) {
            parts.output.push(sent_clean.to_string());
        } else if is_formatting(sent_clean) {
            parts.formatting.push(sent_clean.to_string());
        } else {
            // Default fallback: treat as context
            parts.context.push(sent_clean.to_string());
        }
    }

    // Post‑process: remove duplicate sentences across sections
    deduplicate_sections(&mut parts);

    // Rule‑only cleaning if requested
    if rule_only {
        for section in [
            &mut parts.objective,
            &mut parts.context,
            &mut parts.instructions,
            &mut parts.requirements,
            &mut parts.constraints,
            &mut parts.output,
            &mut parts.formatting,
            &mut parts.missing,
        ] {
            clean_section(section);
        }
    }

    Ok(parts)
}

/// Simple sentence splitter using regex for ., !, ? boundaries.
fn split_into_sentences(text: &str) -> Vec<String> {
    lazy_static! {
        static ref RE: Regex =
            Regex::new(r"(?m)([^.!?]+[.!?])").expect("Failed to compile regex");
    }
    RE.captures_iter(text)
        .map(|c| c[0].trim().to_string())
        .collect()
}

/// Heuristic checks for each category.
/// In a production system, these would be powered by NLP models.
fn is_objective(sentence: &str) -> bool {
    sentence.to_lowercase().starts_with("i want")
        || sentence.to_lowercase().starts_with("please")
        || sentence.to_lowercase().contains("goal is")
}

fn is_context(sentence: &str) -> bool {
    sentence.to_lowercase().contains("background")
        || sentence.to_lowercase().contains("context")
        || sentence.to_lowercase().contains("setting")
}

fn is_instruction(sentence: &str) -> bool {
    sentence.to_lowercase().starts_with("write")
        || sentence.to_lowercase().starts_with("create")
        || sentence.to_lowercase().contains("generate")
        || sentence.to_lowercase().contains("list")
}

fn is_requirement(sentence: &str) -> bool {
    sentence.to_lowercase().contains("must")
        || sentence.to_lowercase().contains("should")
        || sentence.to_lowercase().contains("require")
}

fn is_constraint(sentence: &str) -> bool {
    sentence.to_lowercase().contains("no")
        || sentence.to_lowercase().contains("limit")
        || sentence.to_lowercase().contains("avoid")
}

fn is_output(sentence: &str) -> bool {
    sentence.to_lowercase().contains("output")
        || sentence.to_lowercase().contains("result")
        || sentence.to_lowercase().contains("final")
}

fn is_formatting(sentence: &str) -> bool {
    sentence.to_lowercase().contains("format")
        || sentence.to_lowercase().contains("markdown")
        ||