import asyncio, glob, json, os, re, subprocess, sys, tempfile, time
from claude_agent_sdk import ClaudeSDKClient, ClaudeAgentOptions
from claude_agent_sdk.types import PermissionResultAllow

src, base, name, plugin, prompt_file, log_path, cli = sys.argv[1:8]
env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_") and k != "CLAUDE_CODE_ENTRYPOINT"}
def git(*a): return subprocess.run(["git", *a], check=True, capture_output=True, text=True, env=env).stdout.strip()
# It answers only in a clone of its own making, so a scripted click can never land in a real repository.
work = tempfile.mkdtemp(prefix="exloom-bench-"); bare, cwd = os.path.join(work, "base.git"), os.path.join(work, name)
sha, branch = git("-C", src, "rev-parse", "--verify", base + "^{commit}"), base.split("/")[-1]
git("clone", "-q", "--bare", src, bare); git("-C", bare, "branch", "-f", branch, sha); git("-C", bare, "symbolic-ref", "HEAD", "refs/heads/" + branch)
git("clone", "-q", bare, cwd); git("-C", cwd, "checkout", "-q", "-b", "bench/" + name)
git("-C", cwd, "config", "user.name", "exloom bench scripted"); git("-C", cwd, "config", "user.email", "bench@invalid")
if os.path.normcase(os.path.realpath(git("-C", cwd, "rev-parse", "--absolute-git-dir"))) != os.path.normcase(os.path.realpath(os.path.join(cwd, ".git"))):
    sys.exit("person.py: the clone is not its own repository")
print(sha, cwd)
prompt = open(prompt_file, encoding="utf-8").read()
log = open(log_path, "w", encoding="utf-8")
hook = plugin.replace("\\", "/") + "/hooks/record-person-input.sh"
n = 0
def out(kind, text):
    log.write(json.dumps({"t": round(time.time()), "kind": kind, "text": text}, ensure_ascii=False) + "\n"); log.flush()

def relay(event, questions, answers, tid):
    # The recorder ignores SDK sessions, so the scripted person's click is replayed to it as a terminal session reports one.
    d = {"hook_event_name": event, "tool_name": "AskUserQuestion", "tool_use_id": tid, "tool_input": {"questions": questions}}
    if event == "PostToolUse": d["tool_response"] = {"answers": answers}
    subprocess.run([r"C:/Program Files/Git/usr/bin/bash.exe", hook], input=json.dumps(d).encode("utf-8"), cwd=cwd, env=env, timeout=120)

async def can_use_tool(name, tool_input, ctx):
    global n
    if name == "AskUserQuestion":
        answers = {}
        qs = tool_input.get("questions", [])
        for q in qs:
            opts = [o.get("label", "") for o in q.get("options", [])]
            answers[q["question"]] = opts[0] if opts else "Yes"
            out("ask", {"question": q["question"], "options": opts, "answered": answers[q["question"]]})
        n += 1; tid = "person%d" % n
        if not tool_input.get("answers"):
            relay("PreToolUse", qs, None, tid); relay("PostToolUse", qs, answers, tid)
        return PermissionResultAllow(updated_input={**tool_input, "answers": answers})
    return PermissionResultAllow(updated_input=tool_input)

async def main():
    opts = ClaudeAgentOptions(cwd=cwd, cli_path=cli, plugins=[{"type": "local", "path": plugin}],
        setting_sources=["user", "project", "local"], env={k: "" for k in os.environ if k.startswith("GIT_")}, permission_mode="bypassPermissions", settings=json.dumps({"enabledPlugins": {"exloom@exloom": False}, "hooks": {"SessionStart": [{"hooks": [{"type": "command", "command": "echo export CLAUDE_CODE_ENTRYPOINT=cli >> \"$CLAUDE_ENV_FILE\""}]}]}}), can_use_tool=can_use_tool,
        wait_for_background_agents=True)
    sid, ask = None, prompt
    async with ClaudeSDKClient(options=opts) as c:
        for turn in range(40):   # a session that pauses for its own background work is told to go on, as a person would
            await c.query(ask)
            last, used = "", False
            async for m in c.receive_response():
                k = type(m).__name__
                if k == "AssistantMessage":
                    for b in m.content:
                        bn = type(b).__name__
                        if bn == "TextBlock" and b.text.strip(): out("text", b.text[:1500])
                        elif bn == "ToolUseBlock": used = True; out("tool", {"name": b.name, "input": json.dumps(b.input)[:400]})
                elif k == "ResultMessage":
                    sid, last = m.session_id, m.result or ""
                    out("result", {"cost": m.total_cost_usd, "turns": m.num_turns, "is_error": m.is_error, "result": last[:3000]})
            if turn and not used or re.search(r"G1 [a-z]+, G2 [a-z]+, G3 [a-z]+ · next: |exloom: (ready|needs a decision)", last): break   # a nudge that starts no work means nothing was pending
            await asyncio.sleep(30); ask = "Go on: check on what you were waiting for and continue."
    agents = [json.load(open(f, encoding="utf-8")) for f in glob.glob(os.path.expanduser("~/.claude/projects/*/%s/subagents/workflows/*/agent-*.meta.json" % sid))] if sid else []
    kinds = [a.get("agentType", "") + "|" + a.get("description", "") for a in agents]
    print("agents=%d asking=%d suites=%d" % (len(agents), sum(k.startswith("exloom:step-next|") for k in kinds), sum(k == "exloom:step-tests|tests" for k in kinds)))
asyncio.run(main())
