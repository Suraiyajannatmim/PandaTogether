#!/usr/bin/env python3
"""Lightweight structural check for Swift sources (no compiler needed):
balanced () [] {} outside strings/comments, string interpolation nesting,
and a few known pitfalls. The real compile check is the GitHub Actions macOS build."""
import os, re, sys
root = os.path.join(os.path.dirname(__file__), "..")
problems = 0
PITFALLS = [
    (re.compile(r"\blet\s+(\w+)\s*=\s*(?:try\??\s+)?(?:await\s+)?\1\("), "variable initialised by calling a function of the same name"),
    (re.compile(r"\?\?\s*NSNull\(\)"), "?? NSNull() mixes types"),
    (re.compile(r"\bstruct\s+Expression\b"), "type name collides with Foundation.Expression (iOS 18)"),
]
for dirpath, _, files in os.walk(root):
    for f in sorted(files):
        if not f.endswith(".swift"): continue
        p = os.path.join(dirpath, f); s = open(p).read()
        stack = []; i = 0; line = 1; mode = ["code"]; interp = []
        while i < len(s):
            c = s[i]; two = s[i:i+2]; three = s[i:i+3]
            if c == "\n": line += 1
            m = mode[-1]
            if m == "code":
                if two == "//":
                    j = s.find("\n", i); i = len(s) if j < 0 else j; continue
                if two == "/*":
                    j = s.find("*/", i); line += s[i:j].count("\n"); i = j + 2; continue
                if three == '"""': mode.append("ml"); i += 3; continue
                if c == '"': mode.append("str"); i += 1; continue
                if c in "([{": stack.append((c, line))
                elif c in ")]}":
                    if not stack: print(f"{p}:{line}: unexpected {c}"); problems += 1
                    else:
                        o, l = stack.pop()
                        if "([{".index(o) != ")]}".index(c): print(f"{p}:{line}: {c} closes {o} from line {l}"); problems += 1
                        if interp and interp[-1] == len(stack) and c == ")":
                            interp.pop(); mode.pop(); i += 1; continue
                i += 1; continue
            if m in ("str", "ml"):
                if c == "\\" and s[i+1] == "(":
                    stack.append(("(", line)); interp.append(len(stack) - 1); mode.append("code"); i += 2; continue
                if c == "\\": i += 2; continue
                if m == "str" and c == '"': mode.pop(); i += 1; continue
                if m == "ml" and three == '"""': mode.pop(); i += 3; continue
                if m == "str" and c == "\n": print(f"{p}:{line}: unterminated string"); problems += 1; mode.pop()
                i += 1; continue
        for o, l in stack: print(f"{p}:{l}: unclosed {o}"); problems += 1
        if len(mode) != 1: print(f"{p}: unterminated string/interpolation"); problems += 1
        for rx, msg in PITFALLS:
            for mm in rx.finditer(s):
                print(f"{p}:{s[:mm.start()].count(chr(10))+1}: {msg}"); problems += 1
print("swift structure: %s" % ("OK" if not problems else f"{problems} problem(s)"))
sys.exit(1 if problems else 0)
