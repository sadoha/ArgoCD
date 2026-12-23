#!/usr/bin/env bash
#
# argocd-html-report.sh - read-only Argo CD deployment status report.
# Lists Argo CD Applications (argocd CLI or kubectl) and writes one
# self-contained HTML file (inline CSS and JS, no external resources).
# Only list/get commands run. Nothing is synced, refreshed or changed.

set -euo pipefail
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin"

readonly SCRIPT_NAME="${0##*/}"
readonly DEFAULT_NAMESPACE="argocd"

MODE="argocd"
OUTPUT=""
SELECTOR=""
PROJECT=""
NAMESPACE="$DEFAULT_NAMESPACE"
NAMESPACE_SET=0
CONTEXT=""
OPEN_REPORT=0
OPEN_CMD=""
JQ_PROGRAM=""
TMP_HTML=""

trap '[[ -z "${TMP_HTML:-}" ]] || rm -f -- "$TMP_HTML"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

log() {
  printf '%s\n' "$*" >&2
}

fail() {
  printf '%s: error: %s\n' "$SCRIPT_NAME" "$*" >&2
  exit 1
}

show_help() {
  cat <<EOF
Usage: ${SCRIPT_NAME} [options]

Read-only. Builds a self-contained HTML status report of Argo CD Applications.
Commands used: 'argocd app list -o json' or 'kubectl get applications.argoproj.io -o json'.

Options:
  -o, --output FILE     Output HTML file (default: argocd-report-YYYYMMDD-HHMMSS.html).
                        An existing regular file is replaced atomically.
  -l, --selector EXPR   Label selector, for example env=prod (default: none).
  -p, --project NAME    Argo CD project filter (argocd mode only).
  -n, --namespace NS    Argo CD namespace (kubectl mode only, default: ${DEFAULT_NAMESPACE}).
  -c, --context NAME    argocd mode: Argo CD CLI context (--argocd-context).
                        kubectl mode: kubeconfig context (default: current context).
      --mode MODE       Data source: argocd or kubectl (default: argocd).
      --open            Open the report in the default browser (open or xdg-open).
  -h, --help            Show this help.

Requires: jq, and argocd (argocd mode) or kubectl (kubectl mode).
Stdout: path of the report. Messages go to stderr.

Examples:
  ./${SCRIPT_NAME}
  ./${SCRIPT_NAME} -p team-a -l env=dev -o dev.html --open
  ./${SCRIPT_NAME} --mode kubectl -n argocd -c my-cluster -l env=prod
EOF
}

require_value() {
  local option=$1
  local value=${2:-}
  [[ -n "$value" ]] || fail "option ${option} requires a value"
  [[ "$value" != -* ]] || fail "option ${option} requires a value (got: ${value})"
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "required command not found: $1"
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -o | --output)
        require_value "$1" "${2:-}"
        OUTPUT=$2
        shift 2
        ;;
      -l | --selector)
        require_value "$1" "${2:-}"
        SELECTOR=$2
        shift 2
        ;;
      -p | --project)
        require_value "$1" "${2:-}"
        PROJECT=$2
        shift 2
        ;;
      -n | --namespace)
        require_value "$1" "${2:-}"
        NAMESPACE=$2
        NAMESPACE_SET=1
        shift 2
        ;;
      -c | --context)
        require_value "$1" "${2:-}"
        CONTEXT=$2
        shift 2
        ;;
      --mode)
        require_value "$1" "${2:-}"
        MODE=$2
        shift 2
        ;;
      --open)
        OPEN_REPORT=1
        shift
        ;;
      *)
        fail "unknown option: $1 (see --help)"
        ;;
    esac
  done
}

validate_options() {
  local ns_regex='^[a-z0-9]([-a-z0-9]*[a-z0-9])?$'

  case "$MODE" in
    argocd | kubectl) ;;
    *) fail "invalid --mode '${MODE}' (use argocd or kubectl)" ;;
  esac

  if [[ "$MODE" == "kubectl" ]]; then
    [[ -z "$PROJECT" ]] || fail "--project works only with --mode argocd"
    [[ ${#NAMESPACE} -le 63 && "$NAMESPACE" =~ $ns_regex ]] || fail "invalid namespace: ${NAMESPACE}"
  elif ((NAMESPACE_SET)); then
    log "warning: --namespace is ignored with --mode argocd"
  fi

  if [[ -z "$OUTPUT" ]]; then
    OUTPUT="argocd-report-$(date +%Y%m%d-%H%M%S).html"
  fi
}

check_prerequisites() {
  require_command jq
  if [[ "$MODE" == "argocd" ]]; then
    require_command argocd
  else
    require_command kubectl
  fi

  if ((OPEN_REPORT)); then
    case "$(uname -s)" in
      Darwin) OPEN_CMD="open" ;;
      Linux) OPEN_CMD="xdg-open" ;;
      *) fail "--open is not supported on this OS" ;;
    esac
    require_command "$OPEN_CMD"
  fi
}

# Resolve the output path to an absolute one and check it before any live call.
prepare_output() {
  local out_dir base
  out_dir=$(dirname -- "$OUTPUT")
  base=$(basename -- "$OUTPUT")
  [[ -d "$out_dir" ]] || fail "output directory does not exist: ${out_dir}"
  [[ -w "$out_dir" ]] || fail "output directory is not writable: ${out_dir}"
  out_dir=$(cd -- "$out_dir" && pwd -P) || fail "cannot resolve output directory"
  OUTPUT="${out_dir}/${base}"
  [[ ! -d "$OUTPUT" ]] || fail "output path is a directory: ${OUTPUT}"
  [[ ! -e "$OUTPUT" || -f "$OUTPUT" ]] || fail "output path exists and is not a regular file: ${OUTPUT}"
}

# Always pass an explicit kubectl context; never rely on the default one.
resolve_context() {
  if [[ "$MODE" == "kubectl" && -z "$CONTEXT" ]]; then
    CONTEXT=$(kubectl config current-context 2>/dev/null) || true
    [[ -n "$CONTEXT" ]] || fail "no current kubectl context; pass --context"
  fi
  log "Source: ${MODE}${CONTEXT:+, context: ${CONTEXT}}${SELECTOR:+, selector: ${SELECTOR}}"
}

# Prints the Applications as JSON. Read-only: list/get only.
fetch_apps() {
  local -a cmd
  if [[ "$MODE" == "kubectl" ]]; then
    cmd=(kubectl get applications.argoproj.io --namespace "$NAMESPACE" --context "$CONTEXT" --output json)
    [[ -z "$SELECTOR" ]] || cmd+=(--selector "$SELECTOR")
  else
    cmd=(argocd)
    [[ -z "$CONTEXT" ]] || cmd+=(--argocd-context "$CONTEXT")
    cmd+=(app list --output json)
    [[ -z "$SELECTOR" ]] || cmd+=(--selector "$SELECTOR")
    [[ -z "$PROJECT" ]] || cmd+=(--project "$PROJECT")
  fi
  "${cmd[@]}"
}

# jq program: JSON in, HTML body out. Every dynamic value goes through @html.
load_jq_program() {
  IFS= read -r -d '' JQ_PROGRAM <<'JQ' || true
def apps_list: if type == "array" then . elif type == "object" then (.items // []) else [] end;
def pick: map(select(. != null and . != "")) | (.[0] // "-");
def nz(d): if . == null or . == "" then d else . end;
def norm: ascii_downcase | gsub("[^a-z]"; "");
def count(f): map(select(f)) | length;
def short_rev: if type == "string" and test("^[0-9a-f]{40,64}$") then .[0:7] else . end;

def image_info:
  . as $ref
  | ($ref | split("@")) as $at
  | ($at[0] | split("/") | (last // "") | split(":")) as $nt
  | {
      ref: $ref,
      name: ($nt[0] | nz("-")),
      tag: (
        if ($nt | length) > 1 then $nt[1]
        elif ($at | length) > 1 then ($at[1] | split(":") | (.[0] + ":" + ((.[1] // "") | .[0:7])))
        else "latest" end
      )
    };

def app_row:
  ((.spec.source // (.spec.sources // [])[0]) // {}) as $src
  | ([.status.sync.revision, (.status.sync.revisions // [])[0]] | pick) as $rev
  | ((.status.summary.images // []) | map(select(type == "string")) | unique | map(image_info)) as $imgs
  | {
      name: (.metadata.name | nz("-")),
      env: ([.metadata.labels.env, .metadata.labels.environment] | pick),
      cluster: ([.spec.destination.name, .spec.destination.server] | pick),
      namespace: (.spec.destination.namespace | nz("-")),
      target: ($src.targetRevision | nz("-")),
      rev: $rev,
      images: $imgs,
      sync: (.status.sync.status | nz("Unknown")),
      health: (.status.health.status | nz("Unknown"))
    };

def search_text:
  ([.name, .env, .cluster, .namespace, .target, .rev, .sync, .health] + (.images | map(.ref)))
  | join(" ") | ascii_downcase;

def badge(prefix): @html "<span class='badge \(prefix)-\(. | norm)'>\(.)</span>";
def chip: @html "<span class='chip' title='\(.ref)'><span class='cn'>\(.name)</span> <b>\(.tag)</b></span>";
def card(cls; title; n): @html "<div class='card \(cls)'><div class='n'>\(n)</div><div class='l'>\(title)</div></div>";
def meta_item(k; v): @html "<span><b>\(k):</b> \(v)</span>";

def row_html:
  (@html "<tr data-sync='\(.sync | norm)' data-health='\(.health | norm)' data-search='\(search_text)'><td class='name'>\(.name)</td><td>\(.env)</td><td>\(.cluster)</td><td>\(.namespace)</td><td class='mono'>\(.target)</td><td class='mono' title='\(.rev)'>\(.rev | short_rev)</td><td>")
  + (if (.images | length) == 0 then "-" else (.images | map(chip) | join(" ")) end)
  + "</td><td>" + (.sync | badge("s"))
  + "</td><td>" + (.health | badge("h"))
  + "</td></tr>";

(apps_list | map(app_row) | sort_by(.name | ascii_downcase)) as $rows
| ($rows | length) as $total
| ($rows | count(.sync == "Synced")) as $synced
| ($rows | count(.health == "Healthy")) as $healthy
| ($rows | count(.health == "Degraded" or .health == "Missing")) as $broken
| (
    [
      meta_item("Source"; $mode),
      (if $context != "" then meta_item("Context"; $context) else empty end),
      (if $mode == "kubectl" then meta_item("Namespace"; $namespace) else empty end),
      (if $project != "" then meta_item("Project"; $project) else empty end),
      (if $selector != "" then meta_item("Selector"; $selector) else empty end),
      meta_item("Generated"; $generated)
    ] | join(" ")
  ) as $meta
| [
    "<h1>Argo CD deployment report</h1>",
    "<p class='meta'>" + $meta + "</p>",
    "<section class='cards'>",
    card("total"; "Total Apps"; $total),
    card("ok"; "Synced"; $synced),
    card("warn"; "OutOfSync / Other"; ($total - $synced)),
    card("ok"; "Healthy"; $healthy),
    card("bad"; "Degraded / Missing"; $broken),
    "</section>",
    "<section class='toolbar'>",
    "<input id='q' type='search' placeholder='Search app, env, namespace, revision or image' aria-label='Search applications' autocomplete='off'>",
    "<select id='f' aria-label='Status filter'>",
    "<option value='all'>All</option>",
    "<option value='issues'>Issues only</option>",
    "<option value='outofsync'>OutOfSync</option>",
    "<option value='degraded'>Degraded/Missing</option>",
    "</select>",
    "<span id='count' aria-live='polite'></span>",
    "</section>",
    "<div class='wrap'><table id='apps'>",
    "<thead><tr><th>Application</th><th>Env</th><th>Cluster</th><th>Namespace</th><th>Target revision</th><th>Deployed revision</th><th>Images</th><th>Sync</th><th>Health</th></tr></thead>",
    "<tbody>",
    (if $total == 0 then "<tr class='empty'><td colspan='9'>No applications found.</td></tr>" else ($rows | map(row_html) | join("\n")) end),
    "</tbody></table></div>"
  ]
| join("\n")
JQ
}

html_head() {
  cat <<'HTML'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
<title>Argo CD deployment report</title>
<style>
:root{--bg:#f6f7f9;--fg:#1c2330;--muted:#5d6877;--card:#fff;--line:#d9dee5;--ok:#1a7f4b;--okbg:#e3f4ea;--warn:#8a5a00;--warnbg:#fff1d6;--bad:#b3261e;--badbg:#fde7e5;--neu:#4a5565;--neubg:#e9ecf1;--accent:#2457c5}
@media (prefers-color-scheme:dark){:root{--bg:#12161c;--fg:#e6e9ee;--muted:#9aa5b4;--card:#1b212a;--line:#2c3541;--ok:#5fd397;--okbg:#14301f;--warn:#f0b955;--warnbg:#3a2c0d;--bad:#ff8a80;--badbg:#3d1815;--neu:#b3bdca;--neubg:#252d38;--accent:#7ea6ff}}
*{box-sizing:border-box}
[hidden]{display:none!important}
body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.45 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
main{max-width:1500px;margin:0 auto;padding:24px 20px 48px}
h1{margin:0 0 6px;font-size:22px}
.meta{margin:0 0 18px;color:var(--muted)}
.meta span{margin-right:14px;white-space:nowrap}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:12px;margin-bottom:18px}
.card{background:var(--card);border:1px solid var(--line);border-left-width:4px;border-radius:8px;padding:12px 14px}
.card .n{font-size:28px;font-weight:700}
.card .l{color:var(--muted)}
.card.total{border-left-color:var(--accent)}
.card.ok{border-left-color:var(--ok)}
.card.warn{border-left-color:var(--warn)}
.card.bad{border-left-color:var(--bad)}
.toolbar{display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin-bottom:12px}
.toolbar input,.toolbar select{padding:8px 10px;border:1px solid var(--line);border-radius:6px;background:var(--card);color:var(--fg);font:inherit}
.toolbar input{flex:1 1 320px;min-width:200px}
#count{color:var(--muted)}
.wrap{overflow-x:auto;background:var(--card);border:1px solid var(--line);border-radius:8px}
table{width:100%;border-collapse:collapse}
th,td{padding:8px 10px;text-align:left;vertical-align:top;border-bottom:1px solid var(--line)}
th{position:sticky;top:0;background:var(--card);color:var(--muted);font-weight:600;white-space:nowrap}
tbody tr:hover{background:var(--neubg)}
tbody tr:last-child td{border-bottom:0}
.name{font-weight:600}
.mono,.chip{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12.5px}
.chip{display:inline-block;margin:0 4px 4px 0;padding:1px 7px;border:1px solid var(--line);border-radius:10px;background:var(--neubg)}
.chip .cn{color:var(--muted)}
.badge{display:inline-block;padding:1px 8px;border-radius:10px;font-size:12px;font-weight:600;background:var(--neubg);color:var(--neu)}
.s-synced,.h-healthy{background:var(--okbg);color:var(--ok)}
.s-outofsync,.h-progressing,.h-suspended{background:var(--warnbg);color:var(--warn)}
.h-degraded,.h-missing{background:var(--badbg);color:var(--bad)}
.empty td{text-align:center;color:var(--muted);padding:24px}
</style>
</head>
<body>
<main>
HTML
}

html_tail() {
  cat <<'HTML'
</main>
<script>
(function () {
  var q = document.getElementById('q');
  var f = document.getElementById('f');
  var count = document.getElementById('count');
  var rows = document.querySelectorAll('#apps tbody tr[data-sync]');

  function statusOk(row, mode) {
    var s = row.getAttribute('data-sync');
    var h = row.getAttribute('data-health');
    if (mode === 'issues') { return s !== 'synced' || h !== 'healthy'; }
    if (mode === 'outofsync') { return s === 'outofsync'; }
    if (mode === 'degraded') { return h === 'degraded' || h === 'missing'; }
    return true;
  }

  function apply() {
    var term = q.value.trim().toLowerCase();
    var mode = f.value;
    var shown = 0;
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i];
      var textOk = term === '' || row.getAttribute('data-search').indexOf(term) !== -1;
      var show = textOk && statusOk(row, mode);
      row.hidden = !show;
      if (show) { shown++; }
    }
    count.textContent = shown + ' of ' + rows.length + ' shown';
  }

  q.addEventListener('input', apply);
  q.addEventListener('search', apply);
  f.addEventListener('change', apply);
  apply();
})();
</script>
</body>
</html>
HTML
}

# Render to a temp file in the target directory, then move it over the output.
write_report() {
  local body=$1
  local out_dir base
  out_dir=$(dirname -- "$OUTPUT")
  base=$(basename -- "$OUTPUT")
  TMP_HTML=$(mktemp "${out_dir}/.${base}.XXXXXX") || fail "cannot create a temp file in ${out_dir}"
  {
    html_head
    printf '%s\n' "$body"
    html_tail
  } >"$TMP_HTML" || fail "cannot write the report"
  mv -f -- "$TMP_HTML" "$OUTPUT" || fail "cannot move the report to ${OUTPUT}"
  TMP_HTML=""
}

main() {
  local arg apps_json body generated

  for arg in "$@"; do
    case "$arg" in
      -h | --help)
        show_help
        return 0
        ;;
    esac
  done

  parse_args "$@"
  validate_options
  check_prerequisites
  prepare_output
  resolve_context

  apps_json=$(fetch_apps) || fail "cannot read Applications (check the login or context)"
  jq empty <<<"$apps_json" 2>/dev/null || fail "the response is not valid JSON"

  load_jq_program
  generated=$(date -u '+%Y-%m-%d %H:%M:%S UTC')
  body=$(jq -r \
    --arg mode "$MODE" \
    --arg context "$CONTEXT" \
    --arg namespace "$NAMESPACE" \
    --arg project "$PROJECT" \
    --arg selector "$SELECTOR" \
    --arg generated "$generated" \
    "$JQ_PROGRAM" <<<"$apps_json") || fail "cannot build the report with jq"

  write_report "$body"
  log "Report written: ${OUTPUT}"
  printf '%s\n' "$OUTPUT"

  if ((OPEN_REPORT)); then
    "$OPEN_CMD" "$OUTPUT" >/dev/null 2>&1 || log "warning: could not open ${OUTPUT}"
  fi
}

main "$@"
