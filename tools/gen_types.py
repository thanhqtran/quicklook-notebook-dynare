"""Write the extension's QLSupportedContentTypes into Support/Extension-Info.plist.

Quick Look matches by type, and an extension that no app declares gets a generated
"dyn.…" type that depends only on the extension. We claim both the named types apps
usually declare and the dyn types, so files open whatever else is installed.
Run:  python3 tools/gen_types.py
"""
import pathlib, plistlib

# Broad families (everything conforming to these is accepted too).
FAMILIES = ["public.source-code", "public.script", "public.plain-text", "public.json", "public.yaml"]

# Named types declared by macOS or common apps.
NAMED = [
    "org.jupyter.ipynb", "org.dynare.mod", "org.iris.model",
    # EViews and SPSS (.sps is declared as Scheme source by some apps, so claim that name too)
    "com.eviews.program", "com.eviews.workfile", "com.ibm.spss.sav", "com.ibm.spss.zsav", "org.n8gray.scheme-source",
    # research
    "public.python-script", "com.apple.rez-source", "org.julialang.julia", "public.objective-c-source",
    "com.stata.stata.do", "com.stata.stata.ado", "com.stata.source", "com.sas.source",
    "org.tug.tex", "org.tug.tex.bibtex", "org.tug.sty", "org.tug.cls", "public.tex", "org.latex-project.latex",
    "public.fortran-source", "public.fortran-90-source",
    # web / general programming
    "com.netscape.javascript-source", "org.nodejs.cjs", "com.adobe.jsx", "public.tsx", "public.css", "org.w3.css",
    "com.barebones.bbedit.scss-source", "org.lesscss.less", "org.vuejs.vue", "dev.svelte.source",
    "org.go.source", "org.rust-lang.rust", "org.kotlinlang.kotlin-source", "org.kotlinlang.source",
    "com.microsoft.csharp-source", "com.sun.java-source", "public.swift-source", "public.ruby-script",
    "public.php-script", "public.perl-script", "org.tug.lua", "org.n8gray.structured-query-language-source",
    "org.scala.source", "org.haskell.haskell-source", "org.sbarex.dart", "org.elixir-lang.source",
    "org.clojure.script", "org.codehaus.groovy-source", "dev.nix.source", "org.erlang.erlang-source",
    "public.protobuf-source", "org.n8gray.bat", "org.sbarex.ms-powershell", "org.vim.vim-script",
    "public.shell-script", "public.zsh-script", "public.bash-script",
    # data / config
    "org.json5.json5", "org.json.jsonc", "org.jsonlines.jsonl", "public.toml", "public.properties",
    "org.n8gray.ini-source", "com.barebones.bbedit.ini-configuration", "com.macromates.textmate.config-file", "org.sbarex.conf",
    "com.docker.dockerfile", "org.cmake.cmake", "org.gradle.source", "io.terraform.tfvars", "com.apple.log",
    "public.comma-separated-values-text", "public.tab-separated-values-text",
]

# Extensions we also claim through their generated dyn type.
DYN_EXTS = """
ipynb mod model prg wf1 wf2 sav zsav sps sbs dat do ado sas gms jl r rmd qmd m tex bib sty cls f90 f95
py pyi py3 js mjs cjs jsx tsx css scss sass less vue svelte go rs kt kts cs java swift rb php pl pm lua sql
scala sc hs dart ex exs clj cljs groovy nix erl zig proto graphql gql bat cmd ps1 psm1 vim
sh bash zsh fish json5 jsonc jsonl toml ini cfg conf properties env editorconfig gitignore gitattributes
dockerfile makefile mk cmake gradle tf tfvars hcl log rprofile renviron yml yaml
""".split()

A = "abcdefghkmnpqrstuvwxyz0123456789"

def dyn(ext: str) -> str:
    bits = "".join(format(b, "08b") for b in f"?0=6:1={ext}".encode())
    bits += "0" * (-len(bits) % 5)
    return "dyn.a" + "".join(A[int(bits[i:i + 5], 2)] for i in range(0, len(bits), 5))

assert dyn("do") == "dyn.ah62d4rv4ge80k52" and dyn("mod") == "dyn.ah62d4rv4ge80455e"

types = list(dict.fromkeys(FAMILIES + NAMED + [dyn(e) for e in DYN_EXTS]))
p = pathlib.Path(__file__).resolve().parent.parent / "Support/Extension-Info.plist"
d = plistlib.loads(p.read_bytes())
d["NSExtension"]["NSExtensionAttributes"]["QLSupportedContentTypes"] = types
p.write_bytes(plistlib.dumps(d))
print(f"{len(types)} types written to {p.name}")
