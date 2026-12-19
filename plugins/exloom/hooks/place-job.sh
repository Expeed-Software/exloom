#!/usr/bin/env bash
# exloom — PreToolUse(Bash and the file tools). An agent of a job that runs in its own worktree
# works there: its commands start in the job's folder and a path into the session's checkout is
# moved to the same file in the job's folder. The session and agents of other runs are untouched.
set -u
IN=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' IN || true; fi
[[ "$IN" == *'"agent_id"'* ]] || exit 0
_DIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_DIR" == "${BASH_SOURCE[0]}" ]] && _DIR=.
case "$_DIR" in /*|[A-Za-z]:*) ;; *) _DIR="$PWD/$_DIR" ;; esac
# shellcheck source=/dev/null
. "$_DIR/lib.sh" 2>/dev/null || exit 0
root="$(exloom_agent_root "$IN")"; [[ -n "$root" ]] || exit 0
desk="$(git rev-parse --show-toplevel 2>/dev/null | tr -d '\r')"
_deny() { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$1"; exit 0; }
[[ -d "$root" ]] || _deny "exloom: this job's folder is gone: ${root//[\\\"]/ }. Stop and say so."
ci=0; [[ "$root" =~ ^[A-Za-z]: ]] && ci=1
jqf='def norm: gsub("\\\\"; "/");
def key: if $ci == "1" then (norm | ascii_downcase) else norm end;
def trim: sub("/+$"; "");
def under($b): ($b | length) > 0 and (key == ($b | key) or (key | startswith(($b | key | trim) + "/")));
def move: if type != "string" or length == 0 then .
  elif (test("^([A-Za-z]:[\\\\/]|/)") | not) then ($root | trim) + "/" + norm
  elif under($root) then .
  elif under($desk) then ($root | trim) + (norm | .[($desk | norm | trim | length):])
  else . end;
def esc: gsub("(?<c>[.^$|?*+(){}\\[\\]\\\\])"; "\\\(.c)");
def forms: (norm | trim) as $p | [$p, ($p | gsub("/"; "\\")), ($p | gsub("/"; "\\\\"))]
  + (if ($p | test("^[A-Za-z]:/")) then ["/" + ($p[0:1] | ascii_downcase) + $p[2:]] else [] end);
.tool_name as $t | (.tool_input // {}) as $ti
| if $t == "Bash" then
    ($desk | forms) as $df | ($root | forms) as $rf
    | (if ($desk | length) > 0 and ($desk | key) != ($root | key) then
         reduce range(0; $df | length) as $i (($ti.command // "");
           ($rf[[$i, ($rf | length) - 1] | min]) as $x
           | gsub(($df[$i] | esc) + "(?![A-Za-z0-9._~+-])"; $x; (if $ci == "1" then "i" else "" end)))
       else ($ti.command // "") end) as $c
    | $ti + {command: ("cd \u0027" + ($root | gsub("\u0027"; "\u0027\\\u0027\u0027")) + "\u0027 && {\n" + $c + "\n}")}
  elif $t == "Grep" or $t == "Glob" then $ti + {path: (($ti.path // $root) | if . == "" then $root else . end | move)}
  elif $t == "NotebookEdit" then $ti + {notebook_path: ($ti.notebook_path | move)}
  elif ($ti | has("file_path")) then $ti + {file_path: ($ti.file_path | move)}
  else empty end
| {hookSpecificOutput: {hookEventName: "PreToolUse", updatedInput: .}}'
py='import json,os,re,sys
d=json.load(sys.stdin); root=os.environ["XL_ROOT_DIR"]; desk=os.environ["XL_DESK"]; ci=os.environ["XL_CI"]=="1"
t=d.get("tool_name",""); ti=dict(d.get("tool_input") or {})
def norm(p): return p.replace("\\","/")
def key(p): return norm(p).lower() if ci else norm(p)
def under(p,base): return bool(base) and (key(p)==key(base) or key(p).startswith(key(base).rstrip("/")+"/"))
def move(p):
    if not isinstance(p,str) or not p: return p
    if not re.match(r"^([A-Za-z]:[\\/]|/)",p): return root.rstrip("/")+"/"+norm(p)
    if under(p,root): return p
    if under(p,desk): return root.rstrip("/")+norm(p)[len(norm(desk).rstrip("/")):]
    return p
def forms(p):
    p=norm(p).rstrip("/"); out=[p,p.replace("/","\\"),p.replace("/","\\\\")]
    m=re.match(r"^([A-Za-z]):(/.*)$",p)
    if m: out.append("/"+m.group(1).lower()+m.group(2))
    return out
if t=="Bash":
    c=ti.get("command") or ""
    if desk and key(desk)!=key(root):
        r=forms(root)
        for i,f in enumerate(forms(desk)):
            c=re.sub(re.escape(f)+r"(?![A-Za-z0-9._~+-])",lambda m,x=r[min(i,len(r)-1)]:x,c,flags=re.I if ci else 0)
    Q=chr(39); ti["command"]="cd "+Q+root.replace(Q,Q+"\\"+Q+Q)+Q+" && {\n"+c+"\n}"
elif t in("Grep","Glob"): ti["path"]=move(ti.get("path") or root)
elif t=="NotebookEdit": ti["notebook_path"]=move(ti.get("notebook_path"))
elif "file_path" in ti: ti["file_path"]=move(ti.get("file_path"))
else: sys.exit(0)
print(json.dumps({"hookSpecificOutput":{"hookEventName":"PreToolUse","updatedInput":ti}}))'
if command -v jq >/dev/null 2>&1; then
  printf '%s' "$IN" | jq -c --arg root "$root" --arg desk "$desk" --arg ci "$ci" "$jqf" 2>/dev/null \
    || _deny "exloom: could not place this call in the job's folder. Stop and say so."
elif python3 -I -c '' >/dev/null 2>&1; then
  printf '%s' "$IN" | XL_ROOT_DIR="$root" XL_DESK="$desk" XL_CI="$ci" python3 -I -c "$py" 2>/dev/null \
    || _deny "exloom: could not place this call in the job's folder. Stop and say so."
else _deny "exloom: jq or python3 is needed to run a job in its own folder. Stop and say so."; fi
exit 0
