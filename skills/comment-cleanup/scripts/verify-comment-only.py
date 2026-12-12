import os
import sys

SUPPORTED = {
    ".cs", ".js", ".mjs", ".cjs", ".jsx", ".ts", ".tsx",
    ".c", ".h", ".cc", ".cpp", ".hpp", ".java",
    ".shader", ".hlsl", ".cginc", ".compute", ".glsl",
}
BACKTICK_STRINGS = {".js", ".mjs", ".cjs", ".jsx", ".ts", ".tsx"}


def read_text(path):
    with open(path, "rb") as f:
        return f.read().decode("utf-8-sig", errors="replace")


def scan_quoted(text, i, quote, line):
    out = []
    n = len(text)
    out.append((text[i], line))
    i += 1
    while i < n:
        c = text[i]
        if c == "\\" and i + 1 < n:
            out.append((c, line))
            out.append((text[i + 1], line))
            if text[i + 1] == "\n":
                line += 1
            i += 2
            continue
        out.append((c, line))
        i += 1
        if c == "\n":
            line += 1
            if quote != "`":
                break
        if c == quote:
            break
    return out, i, line


def scan_verbatim(text, i, line):
    out = []
    n = len(text)
    out.append((text[i], line))
    i += 1
    while i < n:
        c = text[i]
        if c == '"':
            if i + 1 < n and text[i + 1] == '"':
                out.append((c, line))
                out.append((c, line))
                i += 2
                continue
            out.append((c, line))
            i += 1
            break
        out.append((c, line))
        if c == "\n":
            line += 1
        i += 1
    return out, i, line


def scan_raw(text, i, count, line):
    out = []
    n = len(text)
    fence = '"' * count
    for _ in range(count):
        out.append(('"', line))
    i += count
    while i < n:
        if text.startswith(fence, i):
            for _ in range(count):
                out.append(('"', line))
            i += count
            break
        c = text[i]
        out.append((c, line))
        if c == "\n":
            line += 1
        i += 1
    return out, i, line


def code_stream(text, ext):
    out = []
    n = len(text)
    i = 0
    line = 1
    backtick = ext in BACKTICK_STRINGS
    while i < n:
        c = text[i]
        if c == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if c == "/" and i + 1 < n and text[i + 1] == "*":
            end = text.find("*/", i + 2)
            end = n if end == -1 else end + 2
            line += text.count("\n", i, end)
            i = end
            continue
        if c == '"':
            count = 0
            while i + count < n and text[i + count] == '"':
                count += 1
            if count >= 3 and ext == ".cs":
                part, i, line = scan_raw(text, i, count, line)
            elif ext == ".cs" and "@" in text[max(0, i - 2):i]:
                part, i, line = scan_verbatim(text, i, line)
            else:
                part, i, line = scan_quoted(text, i, '"', line)
            out.extend(part)
            continue
        if c == "'" or (c == "`" and backtick):
            part, i, line = scan_quoted(text, i, c, line)
            out.extend(part)
            continue
        if c == "\n":
            line += 1
        if not c.isspace():
            out.append((c, line))
        i += 1
    return out


def first_mismatch(a, b):
    for k in range(min(len(a), len(b))):
        if a[k][0] != b[k][0]:
            return k
    if len(a) != len(b):
        return min(len(a), len(b))
    return None


def context(stream, k):
    return "".join(ch for ch, _ in stream[max(0, k - 30):k + 30]).replace("\n", "\\n")


def main(argv):
    if len(argv) != 3:
        print("usage: verify-comment-only.py <before> <after>", file=sys.stderr)
        return 2
    before, after = argv[1], argv[2]
    ext = os.path.splitext(after)[1].lower()
    if ext not in SUPPORTED:
        print(f"REFUSED: {after}: extension '{ext}' is not supported "
              f"(supported: {' '.join(sorted(SUPPORTED))})", file=sys.stderr)
        return 2
    a = code_stream(read_text(before), ext)
    b = code_stream(read_text(after), ext)
    k = first_mismatch(a, b)
    if k is None:
        print(f"OK: {after}: only comments and whitespace outside strings changed")
        return 0
    la = a[k][1] if k < len(a) else "EOF"
    lb = b[k][1] if k < len(b) else "EOF"
    print(f"CODE CHANGED: {after}")
    print(f"  before line {la}: ...{context(a, k)}...")
    print(f"  after  line {lb}: ...{context(b, k)}...")
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
