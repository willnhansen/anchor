"""Copy App sources, stripping Xcode-only macros so they typecheck against Shim.swift."""
import pathlib, re, shutil, sys
src, dst = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
shutil.rmtree(dst, ignore_errors=True)
for f in src.rglob("*.swift"):
    text = f.read_text()
    text = text.replace("import SwiftData\n", "")
    text = re.sub(r"^\s*@Model\s*$", "", text, flags=re.M)
    text = re.sub(r"^\s*@Relationship\(.*\)\s*$", "", text, flags=re.M)
    text = re.sub(r"#Predicate<(\w+)>", r"Shim.predicate(\1.self)", text)
    while (i := text.find("#Preview")) != -1:  # drop brace-matched #Preview blocks
        j = text.index("{", i); depth = 0
        for k in range(j, len(text)):
            depth += {"{": 1, "}": -1}.get(text[k], 0)
            if depth == 0: break
        text = text[:i] + text[k + 1:]
    out = dst / f.relative_to(src); out.parent.mkdir(parents=True, exist_ok=True); out.write_text(text)
