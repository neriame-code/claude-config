import argparse
import datetime
import glob
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

DIRECTOR_SCHEMA = {
    "type": "object",
    "properties": {
        "decision": {"type": "string", "enum": ["continue", "stop"]},
        "reason": {"type": "string"},
        "step": {"type": "string"},
        "prompt": {"type": "string"},
    },
    "required": ["decision", "reason"],
}

WORKER_SCHEMA = {
    "type": "object",
    "properties": {
        "status": {"type": "string", "enum": ["done", "needs_user", "failed"]},
        "step": {"type": "string"},
        "summary": {"type": "string"},
        "question": {"type": "string"},
        "commits": {"type": "array", "items": {"type": "string"}},
    },
    "required": ["status", "summary"],
}

DIRECTOR_TOOLS = [
    "Read", "Grep", "Glob",
    "Bash(git log:*)", "Bash(git status:*)", "Bash(git diff:*)", "Bash(git show:*)",
]

WORKER_DENY = [
    "Bash(git push:*)", "Bash(git reset:*)", "Bash(git rebase:*)",
    "Bash(git commit --amend:*)", "Bash(git filter-branch:*)", "Bash(git clean:*)",
    "PowerShell(git push:*)", "PowerShell(git reset:*)", "PowerShell(git rebase:*)",
    "PowerShell(git commit --amend:*)", "PowerShell(git filter-branch:*)", "PowerShell(git clean:*)",
]


def find_claude():
    env = os.environ.get("CLAUDE_EXE")
    if env and os.path.isfile(env):
        return env
    on_path = shutil.which("claude")
    if on_path:
        return on_path
    pattern = os.path.join(os.path.expanduser("~"), ".vscode", "extensions",
                           "anthropic.claude-code-*", "resources", "native-binary", "claude.exe")

    def version_key(path):
        m = re.search(r"anthropic\.claude-code-(\d+)\.(\d+)\.(\d+)", path)
        return tuple(int(x) for x in m.groups()) if m else (0, 0, 0)

    found = sorted(glob.glob(pattern), key=version_key)
    if found:
        return found[-1]
    sys.exit("claude の実行ファイルが見つからない。CLAUDE_EXE で場所を指定する")


def read_text(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def git(project, *args):
    r = subprocess.run(["git", *args], cwd=project, capture_output=True, text=True, encoding="utf-8")
    return r.stdout.strip()


def plan_hash(plan_dir):
    return hashlib.sha256(read_text(os.path.join(plan_dir, "plan.md")).encode("utf-8")).hexdigest()


def run_claude(exe, project, prompt, system, schema, extra, budget, model, timeout):
    cmd = [exe, "-p", "--output-format", "json",
           "--json-schema", json.dumps(schema, ensure_ascii=False),
           "--append-system-prompt", system,
           "--max-budget-usd", str(budget)]
    if model:
        cmd += ["--model", model]
    cmd += extra
    try:
        r = subprocess.run(cmd, cwd=project, input=prompt, capture_output=True,
                           text=True, encoding="utf-8", timeout=timeout)
    except subprocess.TimeoutExpired:
        return None, {"error": "timeout"}
    try:
        out = json.loads(r.stdout)
    except json.JSONDecodeError:
        return None, {"error": "出力が JSON でない", "stdout": r.stdout[-2000:], "stderr": r.stderr[-2000:]}
    data = out.get("structured_output")
    if data is None and isinstance(out.get("result"), str):
        try:
            data = json.loads(out["result"])
        except json.JSONDecodeError:
            data = None
    return data, out


def write_round(path, n, director, d_raw, worker, w_raw, head_before, head_after):
    lines = [f"# 周 {n}", ""]
    lines += ["## 指示役", "", "```json", json.dumps(director, ensure_ascii=False, indent=2), "```", ""]
    lines += [f"費用: {float(d_raw.get('total_cost_usd') or 0):.2f} USD", ""]
    if worker is not None or w_raw:
        lines += ["## 実行役", "", "```json", json.dumps(worker, ensure_ascii=False, indent=2), "```", ""]
        lines += [f"費用: {float(w_raw.get('total_cost_usd') or 0):.2f} USD", ""]
        if w_raw.get("error"):
            lines += ["エラー:", "```", json.dumps(w_raw, ensure_ascii=False, indent=2), "```", ""]
    lines += [f"HEAD: {head_before} → {head_after}", ""]
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", required=True)
    ap.add_argument("--project")
    ap.add_argument("--max-rounds", type=int, default=5)
    ap.add_argument("--budget", type=float, default=10.0)
    ap.add_argument("--director-model")
    ap.add_argument("--worker-model")
    ap.add_argument("--timeout-min", type=int, default=120)
    ap.add_argument("--allow-dirty", action="store_true")
    a = ap.parse_args()

    plan_dir = os.path.abspath(a.plan)
    if not os.path.isfile(os.path.join(plan_dir, "plan.md")):
        sys.exit(f"plan.md が無い: {plan_dir}")
    project = os.path.abspath(a.project or os.path.join(plan_dir, "..", "..", ".."))
    if not git(project, "rev-parse", "--is-inside-work-tree") == "true":
        sys.exit(f"git リポジトリではない: {project}")
    if not a.allow_dirty and git(project, "status", "--porcelain"):
        sys.exit("作業ツリーに未コミットの変更がある。片付けてから始めるか --allow-dirty を付ける")

    exe = find_claude()
    director_sys = read_text(os.path.join(HERE, "prompts", "director.md"))
    worker_sys = read_text(os.path.join(HERE, "prompts", "worker.md"))

    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    run_dir = os.path.join(plan_dir, "loop", stamp)
    os.makedirs(run_dir, exist_ok=True)
    start_head = git(project, "rev-parse", "--short", "HEAD")
    total_cost = 0.0
    stalls = 0
    stop_reason = f"周回数の上限（{a.max_rounds}）"
    question = ""
    timeout = a.timeout_min * 60

    for n in range(1, a.max_rounds + 1):
        head_before = git(project, "rev-parse", "--short", "HEAD")
        hash_before = plan_hash(plan_dir)
        d_prompt = (f"計画のディレクトリ: {plan_dir}\n"
                    f"今回のループの記録: {run_dir}\n"
                    f"周: {n} / {a.max_rounds}\n"
                    f"ループ開始時のコミット: {start_head}\n")
        director, d_raw = run_claude(exe, project, d_prompt, director_sys, DIRECTOR_SCHEMA,
                                     ["--permission-mode", "dontAsk", "--allowedTools", *DIRECTOR_TOOLS],
                                     a.budget, a.director_model, timeout)
        total_cost += float(d_raw.get("total_cost_usd") or 0)
        if director is None:
            write_round(os.path.join(run_dir, f"round-{n:02d}.md"), n, {}, d_raw, None, {}, head_before, head_before)
            stop_reason = "指示役の出力を読めなかった"
            break
        if director.get("decision") == "stop" or not director.get("prompt"):
            write_round(os.path.join(run_dir, f"round-{n:02d}.md"), n, director, d_raw, None, {}, head_before, head_before)
            stop_reason = f"指示役が停止: {director.get('reason')}"
            break

        print(f"[周 {n}] ステップ {director.get('step')}: {director.get('reason')}", flush=True)
        worker, w_raw = run_claude(exe, project, director["prompt"], worker_sys, WORKER_SCHEMA,
                                   ["--permission-mode", "auto", "--disallowedTools", *WORKER_DENY],
                                   a.budget, a.worker_model, timeout)
        total_cost += float(w_raw.get("total_cost_usd") or 0)
        head_after = git(project, "rev-parse", "--short", "HEAD")
        write_round(os.path.join(run_dir, f"round-{n:02d}.md"), n, director, d_raw, worker, w_raw, head_before, head_after)

        if worker is None:
            stop_reason = "実行役の出力を読めなかった"
            break
        print(f"[周 {n}] 実行役: {worker.get('status')} / {worker.get('summary')}", flush=True)
        if worker.get("status") == "needs_user":
            stop_reason = "ユーザーの判断が要る"
            question = worker.get("question", "")
            break
        if worker.get("status") == "failed":
            stop_reason = "実行役が失敗を報告"
            question = worker.get("question", "")
            break
        if head_after == head_before and plan_hash(plan_dir) == hash_before:
            stalls += 1
            if stalls >= 2:
                stop_reason = "2周続けて plan.md もコミットも変わらなかった"
                break
        else:
            stalls = 0

    end_head = git(project, "rev-parse", "--short", "HEAD")
    commits = git(project, "log", "--oneline", f"{start_head}..HEAD")
    summary = [
        "# ループの結果", "",
        f"止まった理由: {stop_reason}",
        f"費用の合計: {total_cost:.2f} USD",
        f"コミット: {start_head} → {end_head}（push はしていない）", "",
    ]
    if question:
        summary += ["## ユーザーへの問い", "", question, ""]
    summary += ["## 増えたコミット", "", "```", commits or "（なし）", "```", ""]
    summary += [f"各周の記録: {run_dir}"]
    text = "\n".join(summary)
    with open(os.path.join(run_dir, "summary.md"), "w", encoding="utf-8") as f:
        f.write(text)
    print(text, flush=True)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main()
