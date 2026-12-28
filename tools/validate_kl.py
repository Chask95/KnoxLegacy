#!/usr/bin/env python3
"""
Standalone zero-dependency audit validator for Knox Legacy (Project Zomboid B42).

Checks:
  1. All 32 Lua files:
     - Pure ASCII
     - Balanced Lua delimiters & block keywords (comments/strings skipped)
     - 0 global next( calls
     - 0 Lua 5.2+ syntax (goto, ::label::, //, <<, >>, &, |, bitwise ~, \\x/\\z/\\u)
     - Kahlua locvars < 150 per chunk / function prototype
     - 0 raw getPlayer() outside KL_Core.lua
  2. Translate/EN/ 100% key/value parity between JSON and _EN.txt
     (ContextMenu, IG_UI, Sandbox, UI) + valid ItemName.json / Recipes.json
  3. KL_Items.txt (24 items + 24 existing PNG icons in 42/media/textures/)
  4. KL_Recipes.txt (20 recipes)
  5. sandbox-options.txt (16 options matching Sandbox.json + KL_Core.lua)
  6. mod.info == 42/mod.info consistency and metadata sanity
"""

import json
import re
import sys
from pathlib import Path

EXPECTED_LUA_COUNT = 32
EXPECTED_ITEM_COUNT = 24
EXPECTED_RECIPE_COUNT = 20
EXPECTED_SANDBOX_COUNT = 16
MAX_KAHLUA_LOCVARS = 150

LUA_KEYWORDS = {
    "and", "break", "do", "else", "elseif", "end", "false", "for",
    "function", "if", "in", "local", "nil", "not", "or", "repeat",
    "return", "then", "true", "until", "while",
}

PNG_MAGIC = b"\x89PNG\r\n\x1a\n"


def _match_long_bracket_open(src, pos):
    """If src[pos:] starts with [=[ (0 or more '='), return (equals_count, end_pos)."""
    if pos >= len(src) or src[pos] != "[":
        return None
    j = pos + 1
    while j < len(src) and src[j] == "=":
        j += 1
    if j < len(src) and src[j] == "[":
        return (j - pos - 1, j + 1)
    return None


def tokenize_lua(src):
    """
    Tokenize Lua 5.1 source into a list of (kind, value, line) tuples,
    skipping comments and returning lex_errors for unterminated constructs or
    Lua 5.2+ string escapes.
    """
    tokens = []
    lex_errors = []
    n = len(src)
    i = 0
    line = 1

    while i < n:
        ch = src[i]

        # Whitespace
        if ch in " \t\r\f\v":
            i += 1
            continue
        if ch == "\n":
            line += 1
            i += 1
            continue

        # Comments
        if ch == "-" and i + 1 < n and src[i + 1] == "-":
            i += 2
            lb = _match_long_bracket_open(src, i)
            if lb is not None:
                eqs, i = lb
                start_line = line
                close_seq = "]" + ("=" * eqs) + "]"
                end_idx = src.find(close_seq, i)
                if end_idx == -1:
                    lex_errors.append(f"line {start_line}: unterminated long comment")
                    break
                line += src.count("\n", i, end_idx)
                i = end_idx + len(close_seq)
            else:
                nl = src.find("\n", i)
                if nl == -1:
                    break
                i = nl
            continue

        # Long string literal [=[...]=]
        if ch == "[":
            lb = _match_long_bracket_open(src, i)
            if lb is not None:
                eqs, i = lb
                start_line = line
                close_seq = "]" + ("=" * eqs) + "]"
                end_idx = src.find(close_seq, i)
                if end_idx == -1:
                    lex_errors.append(f"line {start_line}: unterminated long string")
                    break
                val = src[i:end_idx]
                line += val.count("\n")
                i = end_idx + len(close_seq)
                tokens.append(("STRING", val, start_line))
                continue

        # Quoted string literal
        if ch in ("'", '"'):
            quote = ch
            start_line = line
            i += 1
            buf = []
            closed = False
            while i < n:
                c = src[i]
                if c == "\\":
                    if i + 1 < n:
                        nxt = src[i + 1]
                        if nxt in ("x", "z", "u"):
                            lex_errors.append(
                                f"line {line}: Lua 5.2+ string escape '\\{nxt}'"
                            )
                        if nxt == "\n":
                            line += 1
                        buf.append(c)
                        buf.append(nxt)
                        i += 2
                        continue
                    else:
                        break
                if c == "\n":
                    lex_errors.append(f"line {start_line}: unterminated string literal")
                    line += 1
                    i += 1
                    closed = True
                    break
                if c == quote:
                    i += 1
                    closed = True
                    break
                buf.append(c)
                i += 1
            if not closed:
                lex_errors.append(f"line {start_line}: unterminated string literal")
            tokens.append(("STRING", "".join(buf), start_line))
            continue

        # Number literal
        if ch.isdigit() or (ch == "." and i + 1 < n and src[i + 1].isdigit()):
            start = i
            if ch == "0" and i + 1 < n and src[i + 1] in ("x", "X"):
                i += 2
                while i < n and (src[i].isdigit() or src[i] in "abcdefABCDEF"):
                    i += 1
            else:
                while i < n and src[i].isdigit():
                    i += 1
                if i < n and src[i] == "." and (i + 1 >= n or src[i + 1] != "."):
                    i += 1
                    while i < n and src[i].isdigit():
                        i += 1
                if i < n and src[i] in ("e", "E"):
                    i += 1
                    if i < n and src[i] in ("+", "-"):
                        i += 1
                    while i < n and src[i].isdigit():
                        i += 1
            tokens.append(("NUMBER", src[start:i], line))
            continue

        # Identifier or keyword
        if ch.isalpha() or ch == "_":
            start = i
            i += 1
            while i < n and (src[i].isalnum() or src[i] == "_"):
                i += 1
            word = src[start:i]
            kind = "KW" if word in LUA_KEYWORDS else "IDENT"
            tokens.append((kind, word, line))
            continue

        # Multi-character operators
        if i + 2 < n and src[i:i + 3] == "...":
            tokens.append(("SYM", "...", line))
            i += 3
            continue
        if i + 1 < n and src[i:i + 2] in (
            "..", "==", "~=", "<=", ">=", "::", "//", "<<", ">>"
        ):
            tokens.append(("SYM", src[i:i + 2], line))
            i += 2
            continue

        # Single-character symbols
        tokens.append(("SYM", ch, line))
        i += 1

    return tokens, lex_errors


def analyze_lua_file(path, rel_path):
    """Run all Lua static checks on a single file. Returns (errors, max_locvars)."""
    errors = []
    raw = path.read_bytes()

    # 1. Pure ASCII check
    non_ascii = [(idx, b) for idx, b in enumerate(raw) if b >= 128]
    if non_ascii:
        first_idx, first_b = non_ascii[0]
        line_num = raw[:first_idx].count(b"\n") + 1
        errors.append(
            f"{rel_path}:{line_num}: non-ASCII byte 0x{first_b:02X} ({len(non_ascii)} total)"
        )

    src = raw.decode("utf-8", errors="replace")

    tokens, lex_errors = tokenize_lua(src)
    for err in lex_errors:
        errors.append(f"{rel_path}: {err}")

    # 2. Delimiter balance, block keyword balance, global next(, Lua 5.2+, getPlayer(), locvars
    delim_pairs = {"(": ")", "[": "]", "{": "}"}
    delim_close = {")": "(", "]": "[", "}": "{"}
    delim_stack = []
    block_stack = []  # list of (block_kind, line, is_fn)
    expect_loop_do = 0

    # Each entry in fn_stack: {"name": str, "line": int, "locals": int}
    fn_stack = [{"name": "<chunk>", "line": 1, "locals": 0}]
    max_locvars = 0
    max_locvars_info = ("<chunk>", 1)

    ntok = len(tokens)
    idx = 0
    while idx < ntok:
        kind, val, lineno = tokens[idx]
        prev_tok = tokens[idx - 1] if idx > 0 else (None, None, 0)
        next_tok = tokens[idx + 1] if idx + 1 < ntok else (None, None, 0)
        is_member_access = prev_tok[0] == "SYM" and prev_tok[1] in (".", ":")

        # Delimiters
        if kind == "SYM" and val in delim_pairs:
            delim_stack.append((val, lineno))
        elif kind == "SYM" and val in delim_close:
            if not delim_stack or delim_stack[-1][0] != delim_close[val]:
                got = delim_stack[-1][0] if delim_stack else "EOF"
                errors.append(
                    f"{rel_path}:{lineno}: unmatched closing '{val}' (open stack top: {got})"
                )
            else:
                delim_stack.pop()

        # Lua 5.2+ syntax checks
        if kind == "SYM" and val in ("::", "//", "<<", ">>", "&", "|", "~"):
            errors.append(f"{rel_path}:{lineno}: Lua 5.2+ syntax operator '{val}'")
        if kind == "IDENT" and val == "goto" and not is_member_access:
            if next_tok[0] == "IDENT":
                errors.append(
                    f"{rel_path}:{lineno}: Lua 5.2+ 'goto {next_tok[1]}' syntax"
                )

        # Global next( check
        if (
            kind == "IDENT"
            and val == "next"
            and next_tok[0] == "SYM"
            and next_tok[1] == "("
            and not is_member_access
            and not (prev_tok[0] == "KW" and prev_tok[1] == "function")
        ):
            errors.append(f"{rel_path}:{lineno}: forbidden global next() call")

        # Raw getPlayer() outside KL_Core.lua
        if (
            path.name != "KL_Core.lua"
            and kind == "IDENT"
            and val == "getPlayer"
            and next_tok[0] == "SYM"
            and next_tok[1] == "("
            and not is_member_access
            and not (prev_tok[0] == "KW" and prev_tok[1] == "function")
        ):
            errors.append(
                f"{rel_path}:{lineno}: raw getPlayer() outside KL_Core.lua "
                f"(use KL.Util.getLocalPlayer())"
            )

        # Block keywords & local variable tracking
        if kind == "KW" and not is_member_access:
            if val == "if":
                block_stack.append(("if", lineno, False))
            elif val in ("for", "while"):
                expect_loop_do += 1
                if val == "for":
                    # Count loop variable names up to '=' or 'in'
                    j = idx + 1
                    loop_vars = 0
                    while j < ntok:
                        jk, jv, _ = tokens[j]
                        if jk == "IDENT":
                            loop_vars += 1
                        elif jk == "SYM" and jv == ",":
                            pass
                        else:
                            break
                        j += 1
                    fn_stack[-1]["locals"] += loop_vars
            elif val == "do":
                if expect_loop_do > 0:
                    expect_loop_do -= 1
                    block_stack.append(("loop_do", lineno, False))
                else:
                    block_stack.append(("do", lineno, False))
            elif val == "repeat":
                block_stack.append(("repeat", lineno, False))
            elif val == "until":
                if not block_stack or block_stack[-1][0] != "repeat":
                    errors.append(
                        f"{rel_path}:{lineno}: 'until' without matching 'repeat'"
                    )
                else:
                    block_stack.pop()
            elif val == "local":
                # local function name(...) OR local a, b, c ...
                if next_tok[0] == "KW" and next_tok[1] == "function":
                    fn_stack[-1]["locals"] += 1
                else:
                    j = idx + 1
                    loc_count = 0
                    while j < ntok:
                        jk, jv, _ = tokens[j]
                        if jk == "IDENT":
                            loc_count += 1
                            j += 1
                            if j < ntok and tokens[j][0] == "SYM" and tokens[j][1] == ",":
                                j += 1
                                continue
                            break
                        else:
                            break
                    fn_stack[-1]["locals"] += loc_count
            elif val == "function":
                block_stack.append(("function", lineno, True))
                # Determine optional function name and method flag
                j = idx + 1
                fn_name_parts = []
                is_method = False
                while j < ntok and (
                    tokens[j][0] == "IDENT"
                    or (tokens[j][0] == "SYM" and tokens[j][1] in (".", ":"))
                ):
                    if tokens[j][0] == "SYM" and tokens[j][1] == ":":
                        is_method = True
                    fn_name_parts.append(tokens[j][1])
                    j += 1
                fn_name = "".join(fn_name_parts) if fn_name_parts else "<anon>"
                param_count = 1 if is_method else 0
                if j < ntok and tokens[j][0] == "SYM" and tokens[j][1] == "(":
                    j += 1
                    while j < ntok and not (
                        tokens[j][0] == "SYM" and tokens[j][1] == ")"
                    ):
                        if tokens[j][0] == "IDENT":
                            param_count += 1
                        j += 1
                fn_stack.append(
                    {"name": fn_name, "line": lineno, "locals": param_count}
                )
            elif val == "end":
                if not block_stack:
                    errors.append(f"{rel_path}:{lineno}: unexpected 'end'")
                else:
                    bkind, _, is_fn = block_stack.pop()
                    if bkind == "repeat":
                        errors.append(
                            f"{rel_path}:{lineno}: 'end' closed 'repeat' block (expected 'until')"
                        )
                    if is_fn and len(fn_stack) > 1:
                        finished = fn_stack.pop()
                        if finished["locals"] > max_locvars:
                            max_locvars = finished["locals"]
                            max_locvars_info = (finished["name"], finished["line"])
                        if finished["locals"] >= MAX_KAHLUA_LOCVARS:
                            errors.append(
                                f"{rel_path}:{finished['line']}: function '{finished['name']}' "
                                f"has {finished['locals']} locals (limit < {MAX_KAHLUA_LOCVARS})"
                            )

        idx += 1

    # Check top-level chunk locvars
    chunk = fn_stack[0]
    if chunk["locals"] > max_locvars:
        max_locvars = chunk["locals"]
        max_locvars_info = (chunk["name"], chunk["line"])
    if chunk["locals"] >= MAX_KAHLUA_LOCVARS:
        errors.append(
            f"{rel_path}:1: top-level chunk has {chunk['locals']} locals "
            f"(limit < {MAX_KAHLUA_LOCVARS})"
        )

    for dch, dline in delim_stack:
        errors.append(f"{rel_path}:{dline}: unclosed delimiter '{dch}'")
    for bkind, bline, _ in block_stack:
        errors.append(f"{rel_path}:{bline}: unclosed '{bkind}' block")
    if expect_loop_do > 0:
        errors.append(f"{rel_path}: unclosed 'for'/'while' missing 'do'")

    return errors, max_locvars, max_locvars_info


def parse_en_txt(path):
    """Parse a PZ *_EN.txt translation table into a dict of key -> value."""
    text = path.read_text(encoding="utf-8")
    entries = {}
    errors = []
    line_re = re.compile(r'^\s*([A-Za-z0-9_]+)\s*=\s*"((?:\\.|[^"\\])*)"\s*,?\s*$')
    for lineno, raw_line in enumerate(text.splitlines(), 1):
        stripped = raw_line.strip()
        if (
            not stripped
            or stripped.startswith("--")
            or stripped.endswith("= {")
            or stripped == "}"
        ):
            continue
        m = line_re.match(raw_line)
        if not m:
            errors.append(f"{path.name}:{lineno}: unparseable translation line: {stripped}")
            continue
        k = m.group(1)
        v = json.loads('"' + m.group(2) + '"')
        if k in entries:
            errors.append(f"{path.name}:{lineno}: duplicate key '{k}'")
        entries[k] = v
    return entries, errors


def check_translations(mod_root):
    """Check 100% key/value parity for ContextMenu, IG_UI, Sandbox, UI."""
    errors = []
    trans_dir = mod_root / "42" / "media" / "lua" / "shared" / "Translate" / "EN"
    pairs = ["ContextMenu", "IG_UI", "Sandbox", "UI"]
    sandbox_json_data = {}

    for name in pairs:
        jpath = trans_dir / f"{name}.json"
        tpath = trans_dir / f"{name}_EN.txt"
        if not jpath.is_file():
            errors.append(f"Missing translation file: {jpath.relative_to(mod_root)}")
            continue
        if not tpath.is_file():
            errors.append(f"Missing translation file: {tpath.relative_to(mod_root)}")
            continue

        for p in (jpath, tpath):
            raw = p.read_bytes()
            if any(b >= 128 for b in raw):
                errors.append(f"{p.relative_to(mod_root)}: contains non-ASCII bytes")

        try:
            jdata = json.loads(jpath.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"{jpath.relative_to(mod_root)}: invalid JSON ({exc})")
            continue

        tdata, perrs = parse_en_txt(tpath)
        for pe in perrs:
            errors.append(f"Translate/EN/{pe}")

        if name == "Sandbox":
            sandbox_json_data = jdata

        jkeys = set(jdata.keys())
        tkeys = set(tdata.keys())
        for missing in sorted(jkeys - tkeys):
            errors.append(
                f"Translate/EN/{name}: key '{missing}' in {name}.json missing from {name}_EN.txt"
            )
        for extra in sorted(tkeys - jkeys):
            errors.append(
                f"Translate/EN/{name}: key '{extra}' in {name}_EN.txt missing from {name}.json"
            )
        for k in sorted(jkeys & tkeys):
            if jdata[k] != tdata[k]:
                errors.append(
                    f"Translate/EN/{name}: value mismatch for '{k}' "
                    f"(json={jdata[k]!r} vs txt={tdata[k]!r})"
                )

    # Validate additional JSON translation files
    for extra_json in ("ItemName.json", "Recipes.json"):
        ep = trans_dir / extra_json
        if not ep.is_file():
            errors.append(f"Missing translation file: {ep.relative_to(mod_root)}")
        else:
            try:
                data = json.loads(ep.read_text(encoding="utf-8"))
                if not isinstance(data, dict) or not data:
                    errors.append(f"Translate/EN/{extra_json}: expected non-empty JSON object")
            except Exception as exc:
                errors.append(f"Translate/EN/{extra_json}: invalid JSON ({exc})")

    return errors, sandbox_json_data


def check_items_and_icons(mod_root):
    """Verify 24 items in KL_Items.txt and 24 valid PNG icons in 42/media/textures/."""
    errors = []
    items_path = mod_root / "42" / "media" / "scripts" / "KL_Items.txt"
    tex_dir = mod_root / "42" / "media" / "textures"

    if not items_path.is_file():
        return [f"Missing script file: {items_path.relative_to(mod_root)}"], 0, 0

    text = items_path.read_text(encoding="utf-8")
    item_blocks = re.findall(r"\bitem\s+(KL_[A-Za-z0-9_]+)\s*\{([^}]*)\}", text, re.S)
    item_count = len(item_blocks)
    if item_count != EXPECTED_ITEM_COUNT:
        errors.append(
            f"KL_Items.txt: expected {EXPECTED_ITEM_COUNT} items, found {item_count}"
        )

    valid_icons = 0
    seen_items = set()
    for item_id, body in item_blocks:
        if item_id in seen_items:
            errors.append(f"KL_Items.txt: duplicate item '{item_id}'")
        seen_items.add(item_id)
        m = re.search(r"\bIcon\s*=\s*([A-Za-z0-9_]+)\s*,", body)
        if not m:
            errors.append(f"KL_Items.txt: item '{item_id}' missing Icon field")
            continue
        icon_name = m.group(1)
        png_path = tex_dir / f"Item_{icon_name}.png"
        if not png_path.is_file():
            errors.append(
                f"KL_Items.txt: missing icon texture {png_path.relative_to(mod_root)} "
                f"for item '{item_id}'"
            )
        else:
            head = png_path.read_bytes()[:8]
            if head != PNG_MAGIC:
                errors.append(
                    f"{png_path.relative_to(mod_root)}: invalid PNG header"
                )
            else:
                valid_icons += 1

    return errors, item_count, valid_icons


def check_recipes(mod_root):
    """Verify 20 craftRecipe definitions in KL_Recipes.txt."""
    errors = []
    recipes_path = mod_root / "42" / "media" / "scripts" / "KL_Recipes.txt"
    if not recipes_path.is_file():
        return [f"Missing script file: {recipes_path.relative_to(mod_root)}"], 0

    text = recipes_path.read_text(encoding="utf-8")
    recipes = re.findall(r"\bcraftRecipe\s+(KL_[A-Za-z0-9_]+)\b", text)
    if len(recipes) != EXPECTED_RECIPE_COUNT:
        errors.append(
            f"KL_Recipes.txt: expected {EXPECTED_RECIPE_COUNT} recipes, found {len(recipes)}"
        )
    if len(set(recipes)) != len(recipes):
        errors.append("KL_Recipes.txt: duplicate craftRecipe IDs detected")
    return errors, len(recipes)


def check_sandbox_options(mod_root, sandbox_json):
    """Verify 16 sandbox options match Sandbox.json and KL_Core.lua DEFAULTS."""
    errors = []
    sb_path = mod_root / "42" / "media" / "sandbox-options.txt"
    core_path = mod_root / "42" / "media" / "lua" / "shared" / "KL_Core.lua"

    if not sb_path.is_file():
        return [f"Missing file: {sb_path.relative_to(mod_root)}"], 0

    sb_text = sb_path.read_text(encoding="utf-8")
    blocks = re.findall(
        r"\boption\s+KnoxLegacy\.(KL_[A-Za-z0-9_]+)\s*\{([^}]*)\}", sb_text, re.S
    )
    opt_count = len(blocks)
    if opt_count != EXPECTED_SANDBOX_COUNT:
        errors.append(
            f"sandbox-options.txt: expected {EXPECTED_SANDBOX_COUNT} options, found {opt_count}"
        )

    sb_short_keys = set()
    for opt_id, body in blocks:
        short_key = opt_id[3:]  # strip 'KL_'
        sb_short_keys.add(short_key)

        tm = re.search(r"\btranslation\s*=\s*([A-Za-z0-9_]+)\s*,", body)
        trans_id = tm.group(1) if tm else opt_id
        for req_key in (f"Sandbox_{trans_id}", f"Sandbox_{trans_id}_tooltip"):
            if req_key not in sandbox_json:
                errors.append(
                    f"Sandbox.json: missing key '{req_key}' required by {opt_id}"
                )

        type_m = re.search(r"\btype\s*=\s*([A-Za-z0-9_]+)\s*,", body)
        if type_m and type_m.group(1) == "enum":
            nv_m = re.search(r"\bnumValues\s*=\s*(\d+)\s*,", body)
            if nv_m:
                for idx in range(1, int(nv_m.group(1)) + 1):
                    ek = f"Sandbox_{trans_id}_option{idx}"
                    if ek not in sandbox_json:
                        errors.append(
                            f"Sandbox.json: missing enum key '{ek}' required by {opt_id}"
                        )

    # Cross-check KL.Config.DEFAULTS in KL_Core.lua
    core_text = core_path.read_text(encoding="utf-8")
    m_def = re.search(r"KL\.Config\.DEFAULTS\s*=\s*\{([^}]*)\}", core_text, re.S)
    if not m_def:
        errors.append("KL_Core.lua: could not locate KL.Config.DEFAULTS table")
    else:
        default_keys = set(
            re.findall(r"^\s*([A-Za-z0-9_]+)\s*=", m_def.group(1), re.M)
        )
        for missing in sorted(sb_short_keys - default_keys):
            errors.append(
                f"KL_Core.lua: KL.Config.DEFAULTS missing sandbox key '{missing}'"
            )
        for extra in sorted(default_keys - sb_short_keys):
            errors.append(
                f"KL_Core.lua: KL.Config.DEFAULTS key '{extra}' not in sandbox-options.txt"
            )

    return errors, opt_count


def check_mod_info_and_docs(mod_root):
    """Verify mod.info == 42/mod.info and ASCII encoding across metadata & README."""
    errors = []
    root_info = mod_root / "mod.info"
    b42_info = mod_root / "42" / "mod.info"
    readme = mod_root / "README.md"

    if not root_info.is_file():
        errors.append("Missing mod.info")
    if not b42_info.is_file():
        errors.append("Missing 42/mod.info")

    if root_info.is_file() and b42_info.is_file():
        r_bytes = root_info.read_bytes()
        b_bytes = b42_info.read_bytes()
        if any(b >= 128 for b in r_bytes):
            errors.append("mod.info: contains non-ASCII bytes")
        if any(b >= 128 for b in b_bytes):
            errors.append("42/mod.info: contains non-ASCII bytes")
        if r_bytes.strip() != b_bytes.strip():
            errors.append("mod.info and 42/mod.info do not match")

        r_text = r_bytes.decode("utf-8", errors="replace")
        kv = {}
        for line in r_text.splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                kv[k.strip()] = v.strip()
        if kv.get("id") != "KnoxLegacy":
            errors.append(f"mod.info: unexpected id={kv.get('id')!r}")
        if kv.get("author") != "KnoxLegacyDev":
            errors.append(f"mod.info: unexpected author={kv.get('author')!r}")
        if kv.get("modversion") != "2.2.0":
            errors.append(f"mod.info: unexpected modversion={kv.get('modversion')!r}")

    if readme.is_file():
        rm_raw = readme.read_bytes()
        if any(b >= 128 for b in rm_raw):
            errors.append("README.md: contains non-ASCII bytes")

    return errors


def main():
    mod_root = Path(__file__).resolve().parent.parent
    lua_root = mod_root / "42" / "media" / "lua"
    all_errors = []

    # 1. Lua checks
    lua_files = sorted(lua_root.rglob("*.lua"))
    if len(lua_files) != EXPECTED_LUA_COUNT:
        all_errors.append(
            f"Expected {EXPECTED_LUA_COUNT} Lua files, found {len(lua_files)}"
        )

    peak_locvars = 0
    peak_locvars_where = ""
    for lf in lua_files:
        rel = str(lf.relative_to(mod_root))
        errs, file_max_loc, info = analyze_lua_file(lf, rel)
        all_errors.extend(errs)
        if file_max_loc > peak_locvars:
            peak_locvars = file_max_loc
            peak_locvars_where = f"{lf.name}:{info[1]} ({info[0]})"

    # 2. Translations
    trans_errors, sandbox_json = check_translations(mod_root)
    all_errors.extend(trans_errors)

    # 3. Items & PNG icons
    item_errors, item_count, icon_count = check_items_and_icons(mod_root)
    all_errors.extend(item_errors)

    # 4. Recipes
    recipe_errors, recipe_count = check_recipes(mod_root)
    all_errors.extend(recipe_errors)

    # 5. Sandbox options
    sandbox_errors, sandbox_count = check_sandbox_options(mod_root, sandbox_json)
    all_errors.extend(sandbox_errors)

    # 6. mod.info & README
    meta_errors = check_mod_info_and_docs(mod_root)
    all_errors.extend(meta_errors)

    print("=== Knox Legacy Audit Validator ===")
    print(
        f"Lua files       : {len(lua_files)}/{EXPECTED_LUA_COUNT} "
        f"(peak locvars: {peak_locvars} < {MAX_KAHLUA_LOCVARS} in {peak_locvars_where})"
    )
    print(f"Translations    : 4 EN JSON/_EN.txt pairs + ItemName/Recipes JSON")
    print(
        f"Items & Icons   : {item_count}/{EXPECTED_ITEM_COUNT} items, "
        f"{icon_count}/{EXPECTED_ITEM_COUNT} PNG icons"
    )
    print(f"Recipes         : {recipe_count}/{EXPECTED_RECIPE_COUNT} craftRecipes")
    print(
        f"Sandbox options : {sandbox_count}/{EXPECTED_SANDBOX_COUNT} "
        f"(synced with Sandbox.json & KL_Core.lua)"
    )
    print(f"Metadata & Docs : mod.info == 42/mod.info, README.md")

    if all_errors:
        print(f"\nFAILED with {len(all_errors)} error(s):")
        for err in all_errors:
            print(f"  - {err}")
        return 1

    print("\nALL CHECKS PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
