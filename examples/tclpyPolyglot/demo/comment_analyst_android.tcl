# ==============================================================================
# comment_analyst_android.tcl — Android Mobile Tcl/Tk Polyglot Comment Analyst
# Architecture: Tcl/Tk (UI & Control) -> Python (Pandas/JSON) -> LuaJIT (Patterns)
# Style: Functional, classless, zero-trampoline
# ==============================================================================

package require Tk

# ------------------------------------------------------------------------------
# TIER 1: PYTHON DATA NORMALIZER, PANDAS ENGINE & LUA BRIDGE
# ------------------------------------------------------------------------------
py_exec {
import json
import os
import re
import pandas as pd
from tclpy.runtime import _get_tkinter_interp

_INTERP = _get_tkinter_interp()

try:
    from lupa import LuaRuntime
    _LUA_RT = LuaRuntime(unpack_returned_tuples=True)
except Exception:
    _LUA_RT = None

_STORE = {
    "df": pd.DataFrame(columns=["platform", "author", "likes", "text", "is_question", "has_link", "char_len"]),
    "post": {}
}

def _parse_metric(val):
    if val is None:
        return 0
    if isinstance(val, (int, float)):
        return int(val)
    s = str(val).strip().upper().replace(",", "")
    if not s:
        return 0
    mult = 1
    if s.endswith("K"):
        mult = 1000
        s = s[:-1]
    elif s.endswith("M"):
        mult = 1000000
        s = s[:-1]
    try:
        return int(float(s) * mult)
    except ValueError:
        return 0

def _detect_platform(raw, filename):
    fname = os.path.basename(filename).lower()
    if isinstance(raw, dict):
        if "platform" in raw and raw["platform"]:
            return str(raw["platform"]).lower()
        if "post" in raw and "comments" in raw:
            return "x"
        if "items" in raw or "videoId" in raw:
            return "youtube"
        if "aweme_id" in raw or "itemList" in raw:
            return "tiktok"
    if "yt" in fname or "youtube" in fname:
        return "youtube"
    if "tt" in fname or "tiktok" in fname:
        return "tiktok"
    return "x"

def _extract_records(raw, platform):
    if isinstance(raw, dict) and "comments" in raw and isinstance(raw["comments"], list):
        post_obj = raw.get("post", {})
        theme_info = {
            "platform": platform,
            "author": str(post_obj.get("author", "unknown")).lstrip("@"),
            "theme": post_obj.get("theme", post_obj.get("text", "")),
            "likes": _parse_metric(post_obj.get("likes", 0)),
            "retweets": _parse_metric(post_obj.get("retweets", 0))
        }
        rows = []
        for c in raw["comments"]:
            rows.append({
                "platform": platform,
                "author": c.get("author", c.get("user", "unknown")),
                "likes": _parse_metric(c.get("likes", 0)),
                "text": c.get("text", "")
            })
        return theme_info, rows

    if isinstance(raw, dict):
        items = raw.get("comments") or raw.get("items") or raw.get("data") or []
    elif isinstance(raw, list):
        items = raw
    else:
        items = []

    rows = []
    for item in items:
        if not isinstance(item, dict):
            continue
        author = (
            item.get("author")
            or item.get("authorDisplayName")
            or item.get("uniqueId")
            or item.get("user")
            or "unknown"
        )
        text = (
            item.get("text")
            or item.get("textOriginal")
            or item.get("comment")
            or item.get("content")
            or ""
        )
        likes = (
            item.get("likes")
            if "likes" in item
            else item.get("likeCount", item.get("diggCount", 0))
        )
        rows.append({
            "platform": item.get("platform", platform),
            "author": str(author),
            "likes": _parse_metric(likes),
            "text": str(text)
        })

    theme_info = {
        "platform": platform,
        "author": "feed",
        "theme": f"{platform.upper()} comment export ({len(rows)} items)",
        "likes": 0,
        "retweets": 0
    }
    return theme_info, rows

def _normalize_df(rows):
    if not rows:
        return pd.DataFrame(columns=["platform", "author", "likes", "text", "is_question", "has_link", "char_len"])
    df = pd.DataFrame(rows)
    df["text"] = df["text"].fillna("").astype(str).str.replace(r"\s+", " ", regex=True).str.strip()
    df["author"] = df["author"].fillna("unknown").astype(str).str.lstrip("@")
    df["likes"] = pd.to_numeric(df["likes"], errors="coerce").fillna(0).astype(int)
    df["platform"] = df["platform"].fillna("x").astype(str).str.lower()
    df["is_question"] = df["text"].str.contains(r"\?", regex=True)
    df["has_link"] = df["text"].str.contains(r"https?://", regex=True)
    df["char_len"] = df["text"].str.len()
    return df

def py_ingest_file(filepath, append_mode="0"):
    filepath = filepath.strip().strip('"').strip("'")
    if not os.path.exists(filepath):
        return f"ERROR: File not found -> {filepath}"
    ext = os.path.splitext(filepath)[1].lower()
    try:
        if ext == ".csv":
            raw_df = pd.read_csv(filepath)
            plat = _detect_platform(None, filepath)
            rows = []
            for _, r in raw_df.iterrows():
                rows.append({
                    "platform": r.get("platform", plat),
                    "author": r.get("author", r.get("user", "unknown")),
                    "likes": _parse_metric(r.get("likes", r.get("likeCount", r.get("diggCount", 0)))),
                    "text": r.get("text", r.get("comment", ""))
                })
            post_info = {"platform": plat, "author": "csv", "theme": os.path.basename(filepath), "likes": 0, "retweets": 0}
        else:
            with open(filepath, "r", encoding="utf-8") as f:
                raw = json.load(f)
            plat = _detect_platform(raw, filepath)
            post_info, rows = _extract_records(raw, plat)

        new_df = _normalize_df(rows)
        _STORE["post"] = post_info
        if str(append_mode) == "1" and not _STORE["df"].empty:
            _STORE["df"] = pd.concat([_STORE["df"], new_df], ignore_index=True)
        else:
            _STORE["df"] = new_df

        total = len(_STORE["df"])
        return f"OK | platform={plat} | loaded={len(new_df)} | corpus_total={total} | file={os.path.basename(filepath)}"
    except Exception as exc:
        return f"ERROR: {exc}"

def py_query_comments(mode="top", arg=""):
    df = _STORE["df"]
    if df.empty:
        return "Empty corpus. Tap 'Load JSON' first."

    mode = (mode or "top").strip().lower()
    sub = df
    if mode == "questions":
        sub = df[df["is_question"]]
    elif mode == "links":
        sub = df[df["has_link"]]
    elif mode == "platform" and arg:
        sub = df[df["platform"] == arg.strip().lower()]
    elif mode == "search" and arg:
        sub = df[df["text"].str.contains(arg, case=False, regex=False)]
    elif mode == "top":
        limit = int(arg) if str(arg).isdigit() else 12
        sub = df.sort_values(by="likes", ascending=False).head(limit)
    elif mode == "all":
        limit = int(arg) if str(arg).isdigit() else 25
        sub = df.head(limit)

    if sub.empty:
        return f"No matches for '{mode}'."

    lines = []
    for _, row in sub.iterrows():
        snippet = row["text"][:220] + ("..." if len(row["text"]) > 220 else "")
        lines.append(f"[{row['platform']}] @{row['author']} ({row['likes']} likes):\n  {snippet}\n")
    return "\n".join(lines)

def py_summary_stats():
    df = _STORE["df"]
    if df.empty:
        return "Corpus is empty."
    by_plat = df.groupby("platform").agg(
        comments=("text", "count"),
        total_likes=("likes", "sum"),
        questions=("is_question", "sum")
    ).reset_index()
    parts = [f"TOTAL COMMENTS: {len(df)} | TOTAL LIKES: {int(df['likes'].sum())}"]
    for _, r in by_plat.iterrows():
        parts.append(
            f"  • {r['platform'].upper()}: count={int(r['comments'])} | likes={int(r['total_likes'])} | questions={int(r['questions'])}"
        )
    return "\n".join(parts)

def py_theme_info():
    p = _STORE.get("post", {})
    if not p:
        return "No post metadata loaded."
    return f"Platform: {p.get('platform','?')} | Author: @{p.get('author','?')} | Likes: {p.get('likes',0)}\nTheme: {p.get('theme','')}"

def py_lua_scan(pattern):
    df = _STORE["df"]
    if df.empty:
        return "Corpus is empty."

    engine = "LuaJIT"
    if _LUA_RT is not None:
        try:
            lua_fn = _LUA_RT.eval(f"""
                function(text)
                    return string.match(text, {json.dumps(pattern)}) ~= nil
                end
            """)
            matcher = lambda t: bool(lua_fn(t))
        except Exception as exc:
            return f"[LUA PATTERN ERROR] {exc}"
    else:
        # Fallback if lupa is unavailable on mobile ARM build
        engine = "Regex-Fallback"
        py_pat = pattern.replace("%u", "[A-Z]").replace("%l", "[a-z]").replace("%d", r"\d").replace("%s", r"\s").replace("%.", r"\.")
        try:
            rx = re.compile(py_pat)
            matcher = lambda t: bool(rx.search(t))
        except Exception as exc:
            return f"[PATTERN ERROR] {exc}"

    lines = []
    for _, row in df.iterrows():
        txt = str(row["text"])
        try:
            hit = matcher(txt)
        except Exception:
            hit = False
        if hit:
            snippet = txt[:220] + ("..." if len(txt) > 220 else "")
            lines.append(f"[{row['platform']}] @{row['author']} ({row['likes']} likes):\n  {snippet}\n")

    if not lines:
        return f"0 {engine} matches for: {pattern}"
    return f"{engine} matches ({len(lines)}) for {{{pattern}}}:\n\n" + "\n".join(lines)

def py_engine_status():
    return "LuaJIT Active" if _LUA_RT is not None else "Regex Fallback (no lupa)"

_INTERP.createcommand("py_ingest_file", py_ingest_file)
_INTERP.createcommand("py_query_comments", py_query_comments)
_INTERP.createcommand("py_summary_stats", py_summary_stats)
_INTERP.createcommand("py_theme_info", py_theme_info)
_INTERP.createcommand("py_lua_scan", py_lua_scan)
_INTERP.createcommand("py_engine_status", py_engine_status)
}

# ------------------------------------------------------------------------------
# TIER 2: TCL CONTROL & ANDROID MOBILE TK UI
# ------------------------------------------------------------------------------
wm title . "Comment Analyst (Mobile)"
. configure -bg #121212

set ::status_text "Ready ([py_engine_status])"
set ::scan_pattern "%u%u%u%u%u+"
set ::search_term ""

proc default_download_dir {} {
    if {[file isdirectory "/storage/emulated/0/Download"]} {
        return "/storage/emulated/0/Download"
    }
    return [pwd]
}

proc ui_log {header body} {
    .out.txt configure -state normal
    .out.txt delete 1.0 end
    if {$header ne ""} {
        .out.txt insert end "=== $header ===\n\n" hdr
    }
    .out.txt insert end "$body\n"
    .out.txt configure -state disabled
    .out.txt see 1.0
}

proc ui_pick_file {append_mode} {
    set init_dir [default_download_dir]
    set path [tk_getOpenFile \
        -title [expr {$append_mode ? "Append JSON / CSV" : "Load JSON / CSV"}] \
        -initialdir $init_dir \
        -filetypes {{"JSON & CSV" {.json .csv}} {"All Files" *}}]
    if {$path eq ""} { return }

    set res [py_ingest_file $path $append_mode]
    set ::status_text $res
    ui_log "INGEST RESULT" "$res\n\n[py_summary_stats]\n\n[py_theme_info]"
}

proc ui_run_query {mode {arg ""}} {
    set res [py_query_comments $mode $arg]
    set title [string toupper "$mode $arg"]
    ui_log [string trim $title] $res
}

proc ui_run_stats {} {
    ui_log "CORPUS STATS" "[py_summary_stats]\n\n[py_theme_info]"
}

proc ui_run_scan {} {
    set pat [string trim $::scan_pattern]
    if {$pat eq ""} { return }
    set res [py_lua_scan $pat]
    ui_log "PATTERN SCAN" $res
}

proc ui_run_search {} {
    set q [string trim $::search_term]
    if {$q eq ""} { return }
    ui_log "SEARCH: $q" [py_query_comments search $q]
}

# --- HEADER & STATUS ---
frame .hdr -bg #1e1e1e -padx 8 -pady 6
pack .hdr -side top -fill x

label .hdr.title -text "POLYGLOT COMMENT ANALYST" -font {Sans 11 bold} -fg #4ec9b0 -bg #1e1e1e
pack .hdr.title -side top -anchor w

label .hdr.status -textvariable ::status_text -font {Sans 8} -fg #dcdcaa -bg #1e1e1e -wraplength 380 -justify left
pack .hdr.status -side top -anchor w -pady 2

# --- ROW 1: FILE INGESTION ---
frame .r1 -bg #121212 -padx 6 -pady 4
pack .r1 -side top -fill x

button .r1.load -text "Load JSON" -bg #007acc -fg #ffffff -font {Sans 9 bold} -relief flat -pady 6 \
    -command {ui_pick_file 0}
pack .r1.load -side left -expand true -fill x -padx 2

button .r1.append -text "+ Append" -bg #2d6a4f -fg #ffffff -font {Sans 9 bold} -relief flat -pady 6 \
    -command {ui_pick_file 1}
pack .r1.append -side left -expand true -fill x -padx 2

button .r1.stats -text "Stats" -bg #333333 -fg #ffffff -font {Sans 9 bold} -relief flat -pady 6 \
    -command {ui_run_stats}
pack .r1.stats -side left -expand true -fill x -padx 2

# --- ROW 2: QUICK FILTERS ---
frame .r2 -bg #121212 -padx 6 -pady 2
pack .r2 -side top -fill x

button .r2.top -text "Top" -bg #252526 -fg #d4d4d4 -font {Sans 9} -relief flat -pady 5 \
    -command {ui_run_query top 15}
pack .r2.top -side left -expand true -fill x -padx 2

button .r2.q -text "Questions" -bg #252526 -fg #d4d4d4 -font {Sans 9} -relief flat -pady 5 \
    -command {ui_run_query questions}
pack .r2.q -side left -expand true -fill x -padx 2

button .r2.links -text "Links" -bg #252526 -fg #d4d4d4 -font {Sans 9} -relief flat -pady 5 \
    -command {ui_run_query links}
pack .r2.links -side left -expand true -fill x -padx 2

# --- ROW 3: PLATFORM FILTERS ---
frame .r3 -bg #121212 -padx 6 -pady 2
pack .r3 -side top -fill x

button .r3.x -text "X" -bg #1f2937 -fg #93c5fd -font {Sans 9 bold} -relief flat -pady 4 \
    -command {ui_run_query platform x}
pack .r3.x -side left -expand true -fill x -padx 2

button .r3.yt -text "YouTube" -bg #3b1d1e -fg #fca5a5 -font {Sans 9 bold} -relief flat -pady 4 \
    -command {ui_run_query platform youtube}
pack .r3.yt -side left -expand true -fill x -padx 2

button .r3.tt -text "TikTok" -bg #16302b -fg #6ee7b7 -font {Sans 9 bold} -relief flat -pady 4 \
    -command {ui_run_query platform tiktok}
pack .r3.tt -side left -expand true -fill x -padx 2

# --- ROW 4: LUA PATTERN SCANNER ---
frame .r4 -bg #1e1e1e -padx 6 -pady 4
pack .r4 -side top -fill x -pady 3

label .r4.lbl -text "Lua:" -fg #4ec9b0 -bg #1e1e1e -font {Consolas 9 bold}
pack .r4.lbl -side left

entry .r4.ent -textvariable ::scan_pattern -bg #252526 -fg #ffffff -insertbackground #ffffff -font {Consolas 9} -relief flat
pack .r4.ent -side left -expand true -fill x -padx 4 -ipady 4

button .r4.go -text "Scan" -bg #4caf50 -fg #ffffff -font {Sans 9 bold} -relief flat -padx 10 -pady 4 \
    -command {ui_run_scan}
pack .r4.go -side left

# --- ROW 5: TEXT SEARCH ---
frame .r5 -bg #1e1e1e -padx 6 -pady 4
pack .r5 -side top -fill x

label .r5.lbl -text "Find:" -fg #569cd6 -bg #1e1e1e -font {Consolas 9 bold}
pack .r5.lbl -side left

entry .r5.ent -textvariable ::search_term -bg #252526 -fg #ffffff -insertbackground #ffffff -font {Consolas 9} -relief flat
pack .r5.ent -side left -expand true -fill x -padx 4 -ipady 4

button .r5.go -text "Find" -bg #007acc -fg #ffffff -font {Sans 9 bold} -relief flat -padx 10 -pady 4 \
    -command {ui_run_search}
pack .r5.go -side left

# --- OUTPUT CONSOLE ---
frame .out -bg #121212 -padx 6 -pady 6
pack .out -side top -fill both -expand true

scrollbar .out.sb -command {.out.txt yview}
pack .out.sb -side right -fill y

text .out.txt -wrap word -bg #181818 -fg #d4d4d4 -font {Consolas 9} -relief flat -padx 6 -pady 6 \
    -yscrollcommand {.out.sb set}
pack .out.txt -side left -fill both -expand true

.out.txt tag configure hdr -foreground #4ec9b0 -font {Consolas 9 bold}

ui_log "MOBILE ANALYST READY" "1. Capture threads/comments in mobile Chrome via your bookmarklet.\n2. Tap 'Load JSON' (opens Download folder) to load the first file.\n3. Tap '+ Append' to merge X, YouTube, or TikTok exports.\n4. Use Top, Questions, Platform buttons, or Lua Scan."

vwait forever
