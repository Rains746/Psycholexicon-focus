#!/usr/bin/env bash
# Prompt‑Refiner – a lightweight Bash utility for AI‑powered prompt cleaning and
# rule‑based post‑processing.  It can:
#   • Call the OpenAI API (if $OPENAI_API_KEY is set) to produce a refined prompt
#     in several styles.
#   • Fall back to a purely rule‑based cleaning mode when no key is available.
#   • Write the refined prompt to stdout and optionally to a file.
#   • Produce a short explanation of the changes (in a separate file if requested).

set -euo pipefail
IFS=$'\n\t'

# ------------------------------------------------------------------
# Configuration
# ------------------------------------------------------------------
OPENAI_API_URL="https://api.openai.com/v1/chat/completions"
DEFAULT_MODE="clean"
VALID_MODES=("clean" "professional" "advanced" "technical" "concise" "detailed" "analyze")
MAX_CHARS_PER_REQUEST=4000   # approximate token limit for a single request
MAX_TOKENS=4096              # OpenAI model limit

# ------------------------------------------------------------------
# Helper Functions
# ------------------------------------------------------------------
usage() {
  cat <<EOF
Usage: $(basename "$0") [-m mode] [-i input_file] [-o output_file] [-e explanation_file] [-h]

Modes:
  ${VALID_MODES[*]}
  * clean          – Basic whitespace & redundancy removal
  * professional   – Add a professional polish
  * advanced       – Deeper instruction hierarchy
  * technical      – Technical specification style
  * concise        – Shorter version (no new info)
  * detailed       – Expand structure
  * analyze        – Summarise intent, detect ambiguity/contradictions

Options:
  -i INPUT   Input file (default: STDIN)
  -o OUTPUT  Write refined prompt to this file (default: STDOUT)
  -e EXPL    Write a brief explanation of changes to this file
  -h         Show this help
EOF
  exit 1
}

# Simple rule‑based cleaning – removes empty lines, trims spaces, collapses
# multiple spaces, removes simple repetitive phrases, and fixes a few
# common punctuation errors.
rule_based_clean() {
  local txt=$1

  # 1. Trim leading/trailing whitespace per line
  txt=$(printf "%s\n" "$txt" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  # 2. Remove empty lines
  txt=$(printf "%s\n" "$txt" | sed '/^$/d')
  # 3. Collapse multiple spaces into one
  txt=$(printf "%s\n" "$txt" | sed 's/  \+/ /g')
  # 4. Remove simple duplicates (naïve implementation)
  txt=$(printf "%s\n" "$txt" | awk '!seen[$0]++')
  # 5. Fix common punctuation issues
  txt=$(printf "%s\n" "$txt" | sed -E 's/([,;:])([A-Za-z])/ \1\2/g')
  # 6. Remove phrases like "I think", "maybe"
  txt=$(printf "%s\n" "$txt" | sed -E 's/\b(I think|maybe|perhaps)\b//g')
  # 7. Trim again after removals
  txt=$(printf "%s\n" "$txt" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  printf "%s\n" "$txt"
}

# Build the system prompt for the chosen mode when using the OpenAI API.
build_system_prompt() {
  local mode=$1
  case $mode in
    clean)
      cat <<'EOF'
You are a concise, accurate AI assistant. Your job is to clean up the raw user text:
- Preserve all user intent and constraints.
- Remove repetitive phrasing and superfluous words.
- Correct grammar and spelling.
- Organize instructions logically without adding new content.
EOF
      ;;
    professional)
      cat <<'EOF'
You are an experienced prompt engineer. Refine the user’s text into a professional,
well‑structured prompt:
- Keep the user’s meaning intact.
- Add clear section headings (Role, Objective, Context, Instructions, Constraints).
- Use formal, polished language but do not fabricate any detail.
EOF
      ;;
    advanced)
      cat <<'EOF'
You are a senior prompt architect. Enhance the prompt’s clarity and depth:
- Identify mandatory vs optional instructions.
- Provide a step‑by‑step workflow if applicable.
- Highlight any ambiguous or contradictory points.
EOF
      ;;
    technical)
      cat <<'EOF'
You are a systems architect. Convert the user’s text into a technical specification:
- Use bullet points and numbered lists.
- Define roles, tasks, and output formats explicitly.
EOF
      ;;
    concise)
      cat <<'EOF'
You are a minimalism advocate. Condense the prompt to essential words:
- Preserve meaning, remove redundancy.
- Do not add any new information.
EOF
      ;;
    detailed)
      cat <<'EOF'
You are a thorough documentation specialist. Expand the prompt’s structure:
- Add sub‑sections, examples, and quality standards.
- Keep the core content unchanged.
EOF
      ;;
    analyze)
      cat <<'EOF'
You are a prompt‑analysis AI. Summarise the user’s intent and identify:
- Missing information.
- Ambiguous statements.
- Contradictions. Return only the analysis, no rewrite.
EOF
      ;;
    *)
      echo "Unsupported mode: $mode" >&2
      exit 1
      ;;
  esac
}

# Call the OpenAI API for the given mode and input text
call_openai() {
  local mode=$1
  local input_txt=$2

  local system_prompt
  system_prompt=$(build_system_prompt "$mode")

  # Prepare JSON payload (escaped for bash)
  local payload
  payload=$(jq -n \
    --arg model "gpt-3.5-turbo" \
    --arg system "$(printf '%s' "$system_prompt")" \
    --arg user "$(printf '%s' "$input_txt")" \
    '{
      model: $model,
      messages: [
        {role: "system", content: $system},
        {role: "user", content: $user}
      ],
      temperature: 0.0
    }')

  # Make the request
  local response
  response=$(curl -sS -X POST "$OPENAI_API_URL" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $OPENAI_API_KEY" \
    -d "$payload")

  local err
  err=$(echo "$response" | jq -r '.error.message // empty')
  if [[ -n $err ]]; then
    echo "OpenAI API error: $err" >&2
    exit 1
  fi

  echo "$response" | jq -r '.choices[0].message.content'
}

# ------------------------------------------------------------------
# Main Script
# ------------------------------------------------------------------
# Parse arguments
INPUT_FILE="/dev/stdin"
OUTPUT_FILE="/