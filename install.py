#!/usr/bin/env python3
"""Clone or update the project repositories listed in projects.json under projects/.

armada-tools works on several other git repositories (armada, armor, Machlator,
vela and reference checkouts) without vendoring them and without git submodules.
The manifest (projects.json) describes each one; this installer creates the
working layout:

    ./install.py                 # clone/refresh every project with auto != false
    ./install.py --list          # manifest + clone status
    ./install.py --only armada,armor
    ./install.py --update        # fetch + fast-forward a clean checkout
    ./install.py --ssh           # use git@<host>: URLs (needs an SSH key/agent)
    ./install.py --dry-run       # print what would happen, change nothing
    ./install.py --workspace     # also write armada-tools.code-workspace

Projects land in projects/<name> (override with --projects-dir or PROJECTS_DIR).
Existing clones are never deleted or reset; --update only fast-forwards a clean
checkout on its current branch. Nothing outside the projects directory is touched
(except an optional .code-workspace file at the repo root).
"""
import argparse
import json
import os
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parent
DEFAULT_MANIFEST = REPO / "projects.json"
DEFAULT_PROJECTS_DIR = REPO / "projects"
DEFAULT_WORKSPACE = REPO / "armada-tools.code-workspace"


def load_manifest(path):
    with open(path, encoding="utf-8") as fh:
        data = json.load(fh)
    if data.get("schema") != 1 or not isinstance(data.get("projects"), dict):
        raise SystemExit(f"{path}: unsupported manifest schema")
    return data["projects"]


def git(args, cwd=None, capture=False, check=True):
    cmd = ["git", *args]
    if capture:
        res = subprocess.run(cmd, cwd=cwd, text=True, capture_output=True)
        if check and res.returncode != 0:
            raise SystemExit(f"{' '.join(cmd)}: {res.stderr.strip()}")
        return res
    if check:
        subprocess.run(cmd, cwd=cwd, check=True)
        return None
    return subprocess.run(cmd, cwd=cwd)


def ssh_url(url):
    """https://<host>/<path> -> git@<host>:<path> (any host, e.g. git.eden-emu.dev)."""
    prefix = "https://"
    if url and url.startswith(prefix):
        host, sep, path = url[len(prefix):].partition("/")
        if host and sep and path:
            return f"git@{host}:{path}"
    return url


def url_for(spec, key, use_ssh):
    url = spec.get(key)
    return ssh_url(url) if (url and use_ssh) else url


def branch_of(path):
    res = git(["rev-parse", "--abbrev-ref", "HEAD"], cwd=path, capture=True, check=False)
    return res.stdout.strip() if res.returncode == 0 else "?"


def head_short(path):
    res = git(["rev-parse", "--short", "HEAD"], cwd=path, capture=True, check=False)
    return res.stdout.strip() if res.returncode == 0 else "?"


def is_dirty(path):
    res = git(["status", "--porcelain"], cwd=path, capture=True, check=False)
    return bool(res.stdout.strip()) if res.returncode == 0 else True


def has_branch(path, ref):
    return git(["rev-parse", "--verify", "--quiet", ref], cwd=path,
               capture=True, check=False).returncode == 0


def checkout_branch(path, spec, log):
    branch = spec.get("branch")
    if not branch:
        return
    if has_branch(path, f"refs/heads/{branch}"):
        log(f"    checkout {branch}")
        git(["checkout", "-q", branch], cwd=path)
        return
    for ref in (f"origin/{branch}", spec.get("from")):
        if ref and has_branch(path, f"refs/remotes/{ref}"):
            log(f"    create branch {branch} tracking {ref}")
            git(["checkout", "-q", "-b", branch, "--track", ref], cwd=path)
            return
    if spec.get("upstream") and has_branch(path, f"refs/remotes/upstream/{branch}"):
        log(f"    create branch {branch} tracking upstream/{branch}")
        git(["checkout", "-q", "-b", branch, "--track", f"upstream/{branch}"], cwd=path)
        return
    log(f"    note: branch {branch} not found; staying on {branch_of(path)}")


def clone_project(name, spec, path, args, log):
    kind = spec.get("kind", "upstream")
    if kind == "fork":
        fork = url_for(spec, "fork", args.ssh)
        upstream = url_for(spec, "upstream", args.ssh)
        if not fork or not upstream:
            raise SystemExit(f"{name}: kind=fork needs fork and upstream URLs")
        log(f"  clone fork {fork}")
        if not args.dry_run:
            cmd = ["clone", "-q"]
            if spec.get("depth"):
                cmd += ["--depth", str(spec["depth"])]
            cmd += [fork, str(path)]
            git(cmd)
            git(["remote", "add", "upstream", upstream], cwd=path)
            git(["fetch", "-q", "upstream"], cwd=path)
    else:
        upstream = url_for(spec, "upstream", args.ssh)
        if not upstream:
            raise SystemExit(f"{name}: kind=upstream needs an upstream URL")
        log(f"  clone {upstream}")
        if not args.dry_run:
            cmd = ["clone", "-q"]
            if spec.get("depth"):
                cmd += ["--depth", str(spec["depth"])]
            cmd += [upstream, str(path)]
            git(cmd)
    if not args.dry_run:
        checkout_branch(path, spec, log)


def update_project(name, spec, path, args, log):
    log("  fetch")
    if args.dry_run:
        return
    git(["fetch", "-q", "origin"], cwd=path, check=False)
    remotes = git(["remote"], cwd=path, capture=True, check=False).stdout.split()
    if "upstream" in remotes:
        git(["fetch", "-q", "upstream"], cwd=path, check=False)
    if not args.update:
        return
    if is_dirty(path):
        log("    note: working tree has changes; skipping fast-forward")
        return
    branch = branch_of(path)
    if branch in ("?", "HEAD"):
        log("    note: detached HEAD; skipping fast-forward")
        return
    tracking = git(["rev-parse", "--abbrev-ref", "--symbolic-full-name", f"{branch}@{{u}}"],
                   cwd=path, capture=True, check=False)
    if tracking.returncode != 0:
        log(f"    note: {branch} has no upstream branch; skipping fast-forward")
        return
    res = git(["merge", "--ff-only", "-q", tracking.stdout.strip()], cwd=path, check=False)
    if res.returncode == 0:
        log(f"    fast-forwarded {branch} to {head_short(path)}")
    else:
        log(f"    note: {branch} is not a fast-forward of {tracking.stdout.strip()}; left as is")


def workspace_folders(projects_dir, selected):
    folders = [{"path": "."}]
    for name in selected:
        if (projects_dir / name / ".git").exists():
            folders.append({"name": name, "path": f"projects/{name}"})
    return folders


def select_projects(manifest, only, include_all):
    if only:
        names = [n.strip() for n in only.split(",") if n.strip()]
        unknown = [n for n in names if n not in manifest]
        if unknown:
            raise SystemExit("unknown project(s): " + ", ".join(unknown))
        return names
    return [n for n, s in manifest.items() if include_all or s.get("auto", True)]


def print_list(manifest, projects_dir, selected=None):
    print(f"projects dir: {projects_dir}")
    for name, spec in manifest.items():
        path = projects_dir / name
        kind = spec.get("kind", "upstream")
        branch = spec.get("branch", "-")
        if (path / ".git").exists():
            state = f"{branch_of(path)} @ {head_short(path)}" + (" (dirty)" if is_dirty(path) else "")
        else:
            state = "not installed"
        mark = " " if selected is None or name in selected else "!"
        print(f" {mark} {name:<22} {kind:<8} branch={branch:<22} {state}")
        if spec.get("notes"):
            print(f"      {spec['notes']}")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--manifest", default=str(DEFAULT_MANIFEST))
    ap.add_argument("--projects-dir", default=None,
                    help="where clones live (default: $PROJECTS_DIR or ./projects)")
    ap.add_argument("--only", default="", help="comma-separated project names")
    ap.add_argument("--update", action="store_true",
                    help="fetch and fast-forward clean checkouts")
    ap.add_argument("--ssh", action="store_true",
                    help="use git@<host>: URLs instead of https")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--workspace", action="store_true",
                    help="write armada-tools.code-workspace listing the clones")
    ap.add_argument("--list", action="store_true", help="show manifest and clone status")
    ap.add_argument("--all", action="store_true",
                    help="include projects marked auto=false (e.g. mesa)")
    args = ap.parse_args(argv)

    manifest = load_manifest(Path(args.manifest))
    projects_dir = Path(args.projects_dir or os.environ.get("PROJECTS_DIR")
                        or DEFAULT_PROJECTS_DIR).expanduser()
    selected = select_projects(manifest, args.only, args.all)

    def log(msg):
        print(msg, flush=True)

    if args.list:
        print_list(manifest, projects_dir, selected)
        return 0

    if not args.dry_run:
        projects_dir.mkdir(parents=True, exist_ok=True)
    log(f"projects dir: {projects_dir}")
    for name in selected:
        spec = manifest[name]
        path = projects_dir / name
        log(f"== {name} ({spec.get('kind', 'upstream')})")
        if (path / ".git").exists():
            log(f"  present on {branch_of(path)} @ {head_short(path)}"
                + (" (dirty)" if is_dirty(path) else ""))
            update_project(name, spec, path, args, log)
        elif path.exists() and any(path.iterdir()):
            log(f"  error: {path} exists but is not a git clone; leaving it alone")
            continue
        else:
            clone_project(name, spec, path, args, log)
            if not args.dry_run:
                log(f"  ready on {branch_of(path)} @ {head_short(path)}")

    if args.workspace:
        import json as _json
        ws = {"folders": workspace_folders(projects_dir, selected),
              "settings": {"git.repositoryScanMaxDepth": 3}}
        if args.dry_run:
            log(f"would write {DEFAULT_WORKSPACE}")
        else:
            DEFAULT_WORKSPACE.write_text(_json.dumps(ws, indent=2) + "\n", encoding="utf-8")
            log(f"wrote {DEFAULT_WORKSPACE}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

