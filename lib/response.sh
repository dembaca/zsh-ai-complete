#!/usr/bin/env bash
# Model-response normalization. Source from bin/ai-complete / tests.
#
# ai_complete_extract_command <raw-message-content>
#   stdout: the command — or, when flagged, whatever the model actually said
#   exit 0: looks like a command
#   exit 3: emitted, but it does not look like a command (reason on stderr)
#   exit 1: nothing to emit at all (reason on stderr)
#
# Unwrap what the model wrapped, then say so when the result still doesn't look
# like a command. Nothing is hidden: a suggestion is never auto-executed, so
# seeing the model's actual output is more useful than an error message.

ai_complete_trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

# Words a chatty model opens with; no shell command starts with these.
ai_complete_prose_openers=(
  We I The This That Okay Sure Here Now So But First Then Also Note
  Let Need User To You Your It Based Looking Since Maybe Perhaps
)

ai_complete_is_prose() {
  local text="$1" first opener
  [[ -z "$text" ]] && return 1
  first="${text%%[[:space:]]*}"
  first="${first%[,.:;]}"
  for opener in "${ai_complete_prose_openers[@]}"; do
    [[ "$first" == "$opener" ]] && return 0
  done
  # Long multi-sentence text is an explanation, not a one-liner.
  [[ ${#text} -gt 300 && "$text" =~ [a-z][.!?][[:space:]]+[A-Za-z] ]]
}

ai_complete_extract_command() {
  local text="$1" tag suspect=""

  # Reasoning models are not the target (see README), but their chat template
  # prefills the opening <think>, so content can start *inside* the trace with
  # only the closing tag emitted — drop everything through the last one.
  for tag in '</think>' '</thinking>'; do
    case "$text" in *"$tag"*) text="${text##*"$tag"}" ;; esac
  done
  # A surviving opening tag means the trace was never closed: what follows is
  # thinking, not an answer. Show it anyway — flagged.
  for tag in '<think>' '<thinking>'; do
    case "$text" in
      *"$tag"*) suspect="unterminated reasoning trace" ;;
    esac
  done

  text="$(ai_complete_trim "$text")"

  # Fenced block anywhere in the reply, not just at the start.
  if [[ "$text" == *'```'* ]]; then
    local block="${text#*'```'}"
    block="${block%%'```'*}"
    case "$block" in
      $'\n'*) block="${block#$'\n'}" ;;
      *$'\n'*) block="${block#*$'\n'}" ;; # drop the language tag line
    esac
    block="$(ai_complete_trim "$block")"
    [[ -n "$block" ]] && text="$block"
  fi

  # Bare language tag from a model that opened a fence but never closed it.
  case "$text" in
    bash$'\n'*|sh$'\n'*|zsh$'\n'*) text="$(ai_complete_trim "${text#*$'\n'}")" ;;
  esac

  if [[ -z "$text" ]]; then
    echo "response contained no command" >&2
    return 1
  fi

  # Commentary after the command: keep the first line, unless it is a continued
  # shell line. Skipped for a flagged reply — never hide part of that.
  if [[ -z "$suspect" && "$text" == *$'\n'* ]]; then
    local head_line rest
    head_line="$(ai_complete_trim "${text%%$'\n'*}")"
    rest="$(ai_complete_trim "${text#*$'\n'}")"
    case "$head_line" in
      ''|*\\|*'&&'|*'||'|*'|'|*'&'|*';') ;;
      *) ai_complete_is_prose "$rest" && text="$head_line" ;;
    esac
  fi

  if [[ -z "$suspect" ]] && ai_complete_is_prose "$text"; then
    suspect="looks like prose, not a command"
  fi

  printf '%s' "$text"
  if [[ -n "$suspect" ]]; then
    printf '%s\n' "$suspect" >&2
    return 3
  fi
}
