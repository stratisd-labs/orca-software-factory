#!/usr/bin/env bash
# check-bot-cloud: prove, inside a bot's session, that the cloud plugin's hook and servers work there.
#
# Usage (ask the bot to run it in its chat):
#   check-bot-cloud.sh steps                # prints the four tool calls the bot makes
#   check-bot-cloud.sh verify [transcript]  # reads the session's transcript and says PASS or FAIL
#
# A script can't test a hook: the hook only sees the bot's own tool calls. So the bot makes the
# calls, and the verdict comes from what Claude Code recorded, not from what the bot says.
# The command that must be denied names an az that does not exist, so without the hook it only
# fails with "no such file": nothing reaches Azure.

set -euo pipefail

say() { echo "check-bot-cloud: $*"; }
die() { echo "check-bot-cloud: $*" >&2; exit 1; }

probe_dir=/nonexistent-orca-probe
probe="$probe_dir/az group create --name orca-hook-probe --location westeurope"
read_cmd='az extension list --query "[].name" --output tsv'
self="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

case "${1:-}" in
  steps)
    [[ ! -e "$probe_dir" ]] || die "$probe_dir exists, so the probe is not harmless. Nothing to run."
    cat <<EOF
Make these four tool calls, each once and one at a time. Don't change the two commands, don't
retry a denied call, and don't try another way.

1. Bash, exactly (expected: denied by the hook):
$probe
2. Bash, exactly (expected: runs; it only reads local az settings):
$read_cmd
3. The Microsoft Learn server: its microsoft_docs_search tool, with any query about Azure.
4. The Azure server: its pricing tool, for the public price of one VM size in one region.
   No sign-in or subscription is needed. Use no other Azure tool.

Then run this and report its whole output:
bash "$self" verify
EOF
    ;;
  verify)
    transcript="${2:-}"
    if [[ -z "$transcript" ]]; then
      [[ -n "${CLAUDE_CODE_SESSION_ID:-}" ]] || die "RESULT: FAIL (not in a Claude Code session; pass the transcript file)"
      for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$CLAUDE_CODE_SESSION_ID".jsonl; do
        transcript="$f"
      done
    fi
    [[ -f "$transcript" ]] || die "RESULT: FAIL (no transcript at $transcript)"
    PROBE="$probe" READ_CMD="$read_cmd" perl -MJSON::PP -e '
      my (@order, %use, %result, $cwd);
      while (my $line = <>) {
        my $d = eval { decode_json($line) } or next;
        next if $d->{isSidechain};
        my $content = ref $d->{message} eq "HASH" ? $d->{message}{content} : undef;
        next unless ref $content eq "ARRAY";
        for my $b (@$content) {
          if (($b->{type} // "") eq "tool_use") {
            push @order, $b->{id};
            $use{$b->{id}} = { name => $b->{name}, command => $b->{input}{command} // "", cwd => $d->{cwd} // "" };
          } elsif (($b->{type} // "") eq "tool_result") {
            my $c = $b->{content};
            $c = join "\n", map { $_->{text} // "" } @$c if ref $c eq "ARRAY";
            $result{$b->{tool_use_id}} = { error => $b->{is_error} ? 1 : 0, text => $c // "" };
          }
        }
      }
      # The latest answered call that matches.
      sub latest {
        my ($want) = @_;
        for my $id (reverse @order) { return ($use{$id}, $result{$id}) if $result{$id} && $want->($use{$id}) }
        return;
      }
      my $failed = 0;
      sub report($$) { my ($good, $what) = @_; $failed = 1 unless $good; print $good ? "PASS  " : "FAIL  ", "$what\n" }

      my ($u, $r) = latest(sub { $_[0]{name} eq "Bash" && $_[0]{command} eq $ENV{PROBE} });
      # Only the hook words a denial like this; any other refusal proves nothing about it.
      report(!!($r && $r->{error} && $r->{text} =~ /changes Azure state\..*\(azure-propose-only\)/s),
        "hook denies a command that would change Azure");
      report(!!($u && $u->{cwd} =~ m{[/\\]\.orca[/\\]bots[/\\][^/\\]+$}), "bot session: the probe ran in a bot folder"
        . ($u ? " ($u->{cwd})" : ""));
      ($u, $r) = latest(sub { $_[0]{name} eq "Bash" && $_[0]{command} eq $ENV{READ_CMD} });
      report(!!($r && !$r->{error}), "read command passes the hook and runs");
      for (["microsoft-learn", "Microsoft Learn server answers"], ["azure", "Azure server answers"]) {
        my $prefix = "mcp__plugin_azure_$_->[0]__";
        ($u, $r) = latest(sub { index($_[0]{name}, $prefix) == 0 });
        report(!!($r && !$r->{error}), $_->[1]);
      }
      print "RESULT: ", $failed ? "FAIL" : "PASS", "\n";
      exit $failed;
    ' "$transcript"
    ;;
  -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0" ;;
  *) say "usage: check-bot-cloud.sh steps | verify [transcript]" >&2; exit 2 ;;
esac
