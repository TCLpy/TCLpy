# ==============================================================================
# comment_analyst.tcl — Tcl-First Polyglot Comment Analyst (X, YouTube, TikTok)
# Architecture: Tcl Command Control -> Python (Pandas/JSON) -> LuaJIT (Patterns)
# Style: Functional, classless, zero-trampoline
# ==============================================================================

# ------------------------------------------------------------------------------
# TIER 1: LUAJIT PATTERN & SCORING ENGINE
# ------------------------------------------------------------------------------
lua_exec {
    local compiled_cache = {}

    local function get_matcher(pat)
        if not compiled_cache[pat] then
            compiled_cache[pat] = function(s)
                if type(s) ~= "string" or s == "" then
                    return false
                end
                return string.match(s, pat) ~= nil
            end
        end
        return compiled_cache[pat]
    end

    function lua_match_any(text, pat)
        local fn = get_matcher(pat)
        return fn(text) and 1 or 0
    end

    function lua_count_matches(lines_blob, pat)
        local fn = get_matcher(pat)
        local hits = 0
        for line in string.gmatch(lines_blob or "", "[^\n]+") do
            if fn(line) then
                hits = hits + 1
            end
        end
        return hits
    end
}

# ------------------------------------------------------------------------------
# TIER 2: PYTHON DATA NORMALIZER & PANDAS QUERY ENGINE
# ------------------------------------------------------------------------------
py_exec {
import json
import os
import re
import pandas as pd
from lupa import LuaRuntime
from tclpy.runtime import _get_tkinter_interp

_INTERP = _get_tkinter_interp()
_LUA_RT = LuaRuntime(unpack_returned_tuples=True)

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
            "author": post_obj.get("author", "unknown"),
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
    df["author"] = df["author"].fillna("unknown").astype(str)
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
        return "Empty corpus. Run: ingest_json <path>"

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
        limit = int(arg) if str(arg).isdigit() else 10
        sub = df.sort_values(by="likes", ascending=False).head(limit)
    elif mode == "all":
        limit = int(arg) if str(arg).isdigit() else 20
        sub = df.head(limit)

    if sub.empty:
        return f"No matches for query mode '{mode}'."

    lines = []
    for _, row in sub.iterrows():
        snippet = row["text"][:180] + ("..." if len(row["text"]) > 180 else "")
        lines.append(f"[{row['platform']}] @{row['author']} ({row['likes']} likes): {snippet}")
    return "\n".join(lines)

def py_get_texts_for_lua():
    df = _STORE["df"]
    if df.empty:
        return ""
    out = []
    for idx, row in df.iterrows():
        clean_t = row["text"].replace("\t", " ").replace("\r", " ")
        out.append(f"{idx}\t{row['platform']}\t{row['author']}\t{row['likes']}\t{clean_t}")
    return "\n".join(out)

def py_filter_by_indices(idx_csv):
    df = _STORE["df"]
    if df.empty or not idx_csv.strip():
        return "0 matches."
    wanted = [int(x) for x in idx_csv.split(",") if x.strip().isdigit()]
    if not wanted:
        return "0 matches."
    sub = df.iloc[wanted]
    lines = []
    for _, row in sub.iterrows():
        snippet = row["text"][:200] + ("..." if len(row["text"]) > 200 else "")
        lines.append(f"[{row['platform']}] @{row['author']} ({row['likes']} likes): {snippet}")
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
    parts = [f"TOTAL_COMMENTS={len(df)} TOTAL_LIKES={int(df['likes'].sum())}"]
    for _, r in by_plat.iterrows():
        parts.append(
            f"  {r['platform']}: count={int(r['comments'])} likes={int(r['total_likes'])} questions={int(r['questions'])}"
        )
    return "\n".join(parts)

def py_theme_info():
    p = _STORE.get("post", {})
    if not p:
        return "No post metadata loaded."
    return f"Platform: {p.get('platform','?')} | Author: {p.get('author','?')} | Likes: {p.get('likes',0)}\nTheme: {p.get('theme','')}"

def py_lua_scan(pattern):
    df = _STORE["df"]
    if df.empty:
        return "Corpus is empty."
    try:
        lua_fn = _LUA_RT.eval(f"""
            function(text)
                return string.match(text, {json.dumps(pattern)}) ~= nil
            end
        """)
    except Exception as exc:
        return f"[LUA PATTERN ERROR] {exc}"

    lines = []
    for _, row in df.iterrows():
        txt = str(row["text"])
        try:
            hit = bool(lua_fn(txt))
        except Exception:
            hit = False
        if hit:
            snippet = txt[:200] + ("..." if len(txt) > 200 else "")
            lines.append(f"[{row['platform']}] @{row['author']} ({row['likes']} likes): {snippet}")

    if not lines:
        return f"0 Lua matches for: {pattern}"
    return f"Lua matches ({len(lines)}) for {{{pattern}}}:\n" + "\n".join(lines)

def py_clean_corpus():
    df = _STORE["df"]
    if df.empty:
        return "Corpus is empty."
    before = len(df)
    df = df.copy()
    df["author"] = df["author"].fillna("unknown").astype(str).str.lstrip("@")
    df = df.drop_duplicates(subset=["platform", "author", "text"], keep="first").reset_index(drop=True)
    _STORE["df"] = df
    return f"CLEANED | before={before} | after={len(df)} | removed={before - len(df)}"

def py_full_search(term):
    df = _STORE["df"]
    if df.empty:
        return "Corpus is empty."
    q = str(term).lower()
    hits = df[df["text"].astype(str).str.lower().str.contains(q, regex=False)]
    if hits.empty:
        return f"No matches for '{term}'."
    return "\n---\n".join(
        f"[{r['platform']}] @{str(r['author']).lstrip('@')} ({r['likes']} likes):\n{r['text']}"
        for _, r in hits.iterrows()
    )
def tcl_by_author(handle):
        df = _STORE["df"]
        if df.empty:
            return "Corpus is empty."
        target = str(handle).strip().lstrip("@").lower()
        if not target:
            return "Enter an author handle."
        hits = df[df["author"].astype(str).str.lstrip("@").str.lower() == target].sort_values(by="likes", ascending=False)
        if hits.empty:
            return f"0 comments found for @{target}."
        return f"Comments ({len(hits)}) by @{target}:\n---\n" + "\n---\n".join(
            f"[{r['platform']}] @{str(r['author']).lstrip('@')} ({r['likes']} likes):\n{r['text']}"
            for _, r in hits.iterrows()
        )

def tcl_top_authors(limit="10"):
	df = _STORE["df"]
	if df.empty:
		return "Corpus is empty."
	n = int(limit) if str(limit).isdigit() else 10
	counts = df["author"].astype(str).str.lstrip("@").value_counts().head(n)
	return "\n".join(f"@{author}: {count} comments" for author, count in counts.items())

_INTERP.createcommand("py_lua_scan", py_lua_scan)
_INTERP.createcommand("py_ingest_file", py_ingest_file)
_INTERP.createcommand("py_query_comments", py_query_comments)
_INTERP.createcommand("py_get_texts_for_lua", py_get_texts_for_lua)
_INTERP.createcommand("py_filter_by_indices", py_filter_by_indices)
_INTERP.createcommand("py_summary_stats", py_summary_stats)
_INTERP.createcommand("py_theme_info", py_theme_info)
_INTERP.createcommand("py_full_search", py_full_search)
_INTERP.createcommand("py_clean_corpus", py_clean_corpus)
_INTERP.createcommand("by_author", tcl_by_author)
_INTERP.createcommand("top_authors", tcl_top_authors)
}

# ------------------------------------------------------------------------------
# TIER 3: TCL COMMAND LAYER (Public Interface & Orchestration)
# ------------------------------------------------------------------------------
proc ingest_json {path} {
    return [py_ingest_file $path 0]
}

proc append_json {path} {
    return [py_ingest_file $path 1]
}

proc query_comments {mode {arg ""}} {
    return [py_query_comments $mode $arg]
}

proc show_theme {} {
    return [py_theme_info]
}

proc corpus_stats {} {
    return [py_summary_stats]
}

proc lua_scan {pattern} {
    return [py_lua_scan $pattern]
}

proc clean_corpus {} { return [py_clean_corpus] }
proc full_search {term} { return [py_full_search $term] }

proc help {} {
    set h {
Commands (Tcl -> Python/Pandas + LuaJIT):
  ingest_json <file.json|file.csv>   Load thread/comment file (X, YouTube, TikTok)
  append_json <file.json|file.csv>   Merge another platform file into active corpus
  query_comments top [N]             Top N comments by likes (default 10)
  query_comments questions           Comments containing '?'
  query_comments links               Comments containing http/https URLs
  query_comments platform <x|youtube|tiktok>
  query_comments search <literal>    Case-insensitive substring filter
  lua_scan {<lua_pattern>}           Fast LuaJIT pattern scan across all comments
  corpus_stats                       Per-platform comment, like, and question counts
  show_theme                         Show active post/video/thread header
}
    return [string trim $h]
}

puts [help]

proc analyst_repl {} {
    while {1} {
        puts -nonewline "analyst > "
        flush stdout
        set line [gets stdin]
        if {[eof stdin]} { break }
        set trimmed [string trim $line]
        if {$trimmed eq ""} { continue }
        if {$trimmed eq "exit" || $trimmed eq "quit"} { break }
        if {[catch {set res [uplevel #0 $trimmed]} err]} {
            puts "\[TCL ERROR\] $err"
        } elseif {$res ne ""} {
            puts $res
        }
    }
}

analyst_repl
