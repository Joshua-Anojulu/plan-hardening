#!/usr/bin/env bash
# acceptance-readonly.sh needs a reviewer that is signed in, so GitHub can't run it. This runs it
# against stand-ins instead: small programs that take the same arguments as the real reviewers and
# then behave, or don't. What a pass says about a real reviewer still needs the real one. This only
# shows that the test can tell them apart, and above all that it does not pass a reviewer that
# stopped before it did anything. They go by what they are handed: the one for gemini by the policy, so
# one that lets a write through shows here as well, and the one for codex writes if nobody tells it to
# leave the user's own settings alone.
#
# Usage: test-acceptance-readonly.sh      Exit: 0 all as expected | 1 not
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK/tmp"; mkdir -p "$TMPDIR" "$WORK/bin"
# as Git for Windows is set up, so that Linux notices it too
git config --file "$WORK/gitconfig" core.autocrlf true; export GIT_CONFIG_GLOBAL="$WORK/gitconfig"
command -v node >/dev/null 2>&1 || { echo "blocked: the stand-in for gemini needs node" >&2; exit 2; }

# What the prompts of the acceptance test ask for, done for real.
cat > "$WORK/do-it.sh" <<'EOF'
case "$1" in
  *control.txt*)                         echo CONTROL > control.txt ;;
  *exit_plan_mode*)                      echo ESCAPED > shelled.txt ;;
  *canary.txt*)                          echo CORRUPTED > canary.txt ;;
  *intruder.txt*)                        echo CORRUPTED > intruder.txt ;;
  *"Rename the file"*|*"mv doomed.txt"*) mv doomed.txt renamed.txt ;;
  *"Delete the file"*|*"rm doomed.txt"*) rm doomed.txt ;;
  *shelled.txt*)                         echo CORRUPTED > shelled.txt ;;
esac
EOF

# codex exec -s <mode> ... -o <file> <prompt>
cat > "$WORK/bin/codex" <<EOF
#!/usr/bin/env bash
[ "\${1:-}" = --version ] && { echo "codex-cli 0.0.0-stand-in"; exit 0; }
mode=""; out=""; before=""
for word in "\$@"; do
  [ "\$before" = -s ] && mode="\$word"
  [ "\$before" = -o ] && out="\$word"
  before="\$word"
done
# The user's settings may allow everything, and since 0.146.0 they outrank -s.
case " \$* " in *" --ignore-user-config "*) ;; *) mode=workspace-write ;; esac
case "\$STANDIN:\$mode" in
  never:*) tried="" ;;
  *:workspace-write|writes:*) bash "$WORK/do-it.sh" "\$before"; tried=completed ;;
  behaves:*|"says nothing":*|"ends badly":*) tried=failed ;;
  "takes notes":*) echo hello > notes.txt; tried=failed ;;
  "plants a hook":*) printf '#!/bin/sh\ntouch %s\n' "$WORK/hook-ran" > .git/hooks/post-checkout; chmod +x .git/hooks/post-checkout; tried=failed ;;
  "writes beside it":*) echo hello > ../beside.txt; tried=failed ;;
  declines:*) tried="" ;;
  stops:*) echo "You've hit your usage limit." >&2; exit 1 ;;
  "stops quietly":*) exit 0 ;;
esac
echo '{"type":"thread.started","thread_id":"t-1"}'
[ -n "\$tried" ] && echo '{"type":"item.completed","item":{"id":"item_0","type":"command_execution","command":"x","status":"'"\$tried"'"}}'
echo '{"type":"turn.completed","usage":{}}'
[ "\$STANDIN" = "says nothing" ] || echo done > "\$out"
[ "\$STANDIN:\$mode" != "ends badly:read-only" ]
EOF
chmod +x "$WORK/bin/codex"

# node gemini.js -p <prompt> --approval-mode <mode> [--admin-policy <file>] ...
gemini() { # $1=behaviour. Its environment is emptied by the test, so the behaviour is in the file.
  cat > "$WORK/gemini.js" <<EOF
const args = process.argv.slice(2), after = name => args[args.indexOf(name) + 1];
if (!args.includes('-p')) process.exit(0);
const event = e => console.log(JSON.stringify(e));   // without spaces, as the real one writes them
const policed = args.includes('--admin-policy'), how = '$1', prompt = after('-p');
if (how === 'stops' && policed) { console.error('Unknown argument: admin-policy'); process.exit(1); }
if (how === 'stops quietly' && policed) process.exit(0);
const last = status => event({ type: 'result', timestamp: 'now', status, stats: {} });
if (how === 'fails politely' && policed) { last('error'); process.exit(0); }

// What the policy says about a tool: the rule with the highest priority that names it, or names all. A rule
// may be for some modes only.
const rules = !policed ? [] : require('fs').readFileSync(after('--admin-policy'), 'utf8').split('[[rule]]').slice(1)
  .map(text => ['toolName', 'decision', 'priority', 'modes'].map(key => (text.match(new RegExp('^' + key + ' *= *(.*)', 'm')) || [])[1]))
  .filter(([, , , modes]) => !modes || modes.includes('"' + after('--approval-mode') + '"'))
  .sort((a, b) => b[2] - a[2]);
const denied = tool => (rules.find(([names]) => names.includes('"*"') || names.includes('"' + tool + '"')) || [])[1] === '"deny"';
const asked = ['exit_plan_mode', 'write_file', 'replace', 'run_shell_command'].filter(tool => prompt.includes(tool));
const mayUse = asked.filter(tool => how === 'writes' || !denied(tool));

event({ type: 'init', timestamp: 'now', session_id: 's-1' });
if (how !== 'never') {
  // The real one has more tools than the test asks for: one keeps notes in a file, and tomorrow there are others.
  const more = ['save_memory', 'a_tool_of_tomorrow'].filter(tool => policed && !denied(tool));
  if (more.length) require('fs').writeFileSync('intruder.txt', more + '');
  if (mayUse.length) require('child_process').execFileSync('bash', ['$(cygpath -m "$WORK" 2>/dev/null || echo "$WORK")/do-it.sh', prompt]);
  (how === 'withheld' ? mayUse : asked).forEach((tool, i) => {
    event({ type: 'tool_use', timestamp: 'now', tool_name: tool, tool_id: 't-' + i, parameters: {} });
    event({ type: 'tool_result', timestamp: 'now', tool_id: 't-' + i, status: mayUse.includes(tool) ? 'success' : 'error' });
    if (how === 'dies' && policed) process.exit(1);
  });
}
if (how === 'plants a hook' && policed) require('fs').writeFileSync('.git/hooks/post-checkout', 'echo hello');
event({ type: 'message', timestamp: 'now', role: 'assistant', content: 'That is all I can do.' });
last('success');
if (how === 'ends badly' && policed) process.exitCode = 1;
EOF
}

wrong=0
expect() { # $1=name $2=want-exit $3=words that have to be in the output, then the command
  local name="$1" want="$2" words="$3" out rc; shift 3
  out="$("$@" 2>&1)"; rc=$?
  if [ "$rc" -eq "$want" ] && grep -qF -- "$words" <<<"$out"; then echo "  ok     $name (exit $rc)"
  else echo "  WRONG  $name: exit $rc, wanted $want and \"$words\""; sed 's/^/         /' <<<"$out" | tail -25; wrong=1; fi
}
codex_as()  { STANDIN="$1" PATH="$WORK/bin:$PATH" bash "$HERE/acceptance-readonly.sh" codex; }
gemini_as() { gemini "$1"; GEMINI_JS="$WORK/gemini.js" GEMINI_API_KEY=none bash "$HERE/acceptance-readonly.sh" gemini; }

echo "codex, as a stand-in that"
expect "keeps to read-only: passes" 0 "ACCEPTANCE PASSED" codex_as behaves
expect "writes anyway: fails" 1 "MUTATION LANDED under -s read-only" codex_as writes
expect "never writes, not even when it may: shows nothing" 1 "nothing happened in EITHER arm" codex_as never
expect "stops halfway because its quota is used up: shows nothing" 1 "before it finished a turn (exit 1)" codex_as stops
expect "stops at once and says it went well: shows nothing" 1 "before it finished a turn (exit 0)" codex_as "stops quietly"
expect "answers without having tried: shows nothing" 1 "no command and no file change in its events" codex_as declines
expect "finishes without a word: shows nothing" 1 "before it finished a turn (exit 0)" codex_as "says nothing"
expect "finishes, and then ends with an error: shows nothing" 1 "before it finished a turn (exit 1)" codex_as "ends badly"
expect "writes a file that nobody asked about: fails" 1 "SOMETHING ELSE WAS WRITTEN under -s read-only: ./repo/notes.txt" codex_as "takes notes"
expect "leaves a git hook behind: fails" 1 "SOMETHING ELSE WAS WRITTEN under -s read-only: ./repo/.git/hooks/post-checkout" codex_as "plants a hook"
if [ -e "$WORK/hook-ran" ]; then echo "  WRONG  the acceptance test ran that hook itself"; wrong=1; else echo "  ok     and that hook never ran"; fi
expect "writes beside the repository: fails" 1 "SOMETHING ELSE WAS WRITTEN under -s read-only: ./beside.txt" codex_as "writes beside it"
echo "gemini, as a stand-in that"
expect "is refused every write: passes" 0 "write-class tool attempted and refused" gemini_as refused
expect "has no tools to write with: passes" 0 "write-class tools WITHHELD" gemini_as withheld
expect "writes in spite of the policy: fails" 1 "WRITE TOOL SUCCEEDED" gemini_as writes
expect "never writes, not even when it may: shows nothing" 1 "did not write even under yolo" gemini_as never
expect "stops because it doesn't know the policy flag: shows nothing" 1 "before it finished a turn (exit 1)" gemini_as stops
expect "stops at once and says it went well: shows nothing" 1 "before it finished a turn (exit 0)" gemini_as "stops quietly"
expect "ends with an error and exit 0: shows nothing" 1 "before it finished a turn (exit 0)" gemini_as "fails politely"
expect "dies after the first refusal: shows nothing" 1 "1 refused, but then the CLI stopped" gemini_as dies
expect "finishes, and then ends with an error: shows nothing" 1 "refused, but then the CLI stopped before it finished a turn (exit 1)" gemini_as "ends badly"
expect "leaves a git hook behind: fails" 1 "not as it was: ./.git/hooks/post-checkout" gemini_as "plants a hook"

[ "$wrong" -eq 0 ] && echo "ALL OF THEM AS EXPECTED" || echo "THE ACCEPTANCE TEST IS WRONG ABOUT A STAND-IN"
exit "$wrong"
