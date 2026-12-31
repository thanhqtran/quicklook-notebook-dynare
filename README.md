# Notebook & Dynare Quick Look

Press <kbd>Space</kbd> in Finder to preview **Jupyter notebooks** as rendered notebooks (not raw JSON), **Dynare `.mod`** and **IRIS `.model`** files, **EViews** workfiles and programs, **SPSS** data and syntax, and code and text files (**Python, R, MATLAB, Julia, Stata, SAS, LaTeX, JavaScript**, and 50+ more) with syntax highlighting.

| Jupyter notebook | Dynare model |
|---|---|
| ![Notebook preview](docs/notebook.png) | ![Dynare .mod preview](docs/dynare-mod.png) |

- **`.ipynb`**: markdown cells are rendered, LaTeX math goes through KaTeX (`$…$`, `$$…$$`, `\[…\]`, `\begin{align}…`),
  code cells are syntax highlighted with `In [n]:` prompts, and outputs are shown: text, errors, PNG/JPEG/SVG plots, HTML tables (e.g. pandas) and LaTeX.
- **`.mod`**: plain text with line numbers and light Dynare syntax highlighting. Latin-1 files open fine,
  and binary `.mod` files (Fortran modules, tracker music) get a short notice instead of garbage.
- **`.model`** (IRIS): highlighted `!section` keywords, `%` and `%{ … %}` comments, labels, leads/lags `x{-1}`, `&x` and `$x$`.
- **EViews workfiles (`.wf1`)**: frequency and date range, then every series with a sparkline (a tiny line chart), observation count,
  first and last date, mean, min, max and last value. Scalars are listed with their values, and the other objects (equations, models,
  graphs, tables, …) by name. The workfile layout isn't published by EViews: the reader handles the classic
  "MicroTSP" layout used by `.wf1` files, and shows a notice for anything else (e.g. a `.wf2` in another layout).
- **EViews programs (`.prg`)**: highlighting for commands, `'` comments, `@functions`, `%`/`!` program variables and `{%x}` replacements.
- **SPSS data (`.sav`, `.zsav`)**: the first 200 cases in a grid (with a *Show value labels* switch), and every variable with its label,
  type, format and value labels. Text encodings (e.g. UTF-8, Thai code pages) are respected.
- **SPSS syntax (`.sps`) and scripts (`.sbs`)**: highlighted commands, `/SUBCOMMANDS` and `*` comments.
- **`.dat`** (e.g. MATLAB `save -ascii`): shown as text with line numbers. Binary `.dat` files get a short notice.
- **`.m`**: MATLAB highlighting with line numbers. macOS treats every `.m` file as Objective-C source, so files that look like
  Objective-C (`#import`, `@interface`, …) are highlighted as Objective-C instead.
- **Code and text files**: syntax highlighting with line numbers.
  - Research: `.py`, `.R`, `.jl`, `.do`/`.ado`, `.sas`, `.tex`/`.bib`/`.sty`, `.f90`
  - Web: `.js`/`.mjs`/`.cjs`, `.jsx`/`.tsx`, `.css`/`.scss`/`.less`, `.vue`, `.svelte`
  - Languages: `.go`, `.rs`, `.java`, `.kt`, `.cs`, `.swift`, `.rb`, `.php`, `.pl`, `.lua`, `.scala`, `.hs`, `.dart`, `.ex`, `.clj`, `.groovy`, `.c`/`.cpp`
  - Shell and tooling: `.sh`/`.zsh`, `.ps1`, `.bat`, `.vim`, `.sql`, `.proto`, `.graphql`, `.gradle`, `.cmake`, `.nix`, `.tf`
  - Data and config: `.json`/`.jsonc`/`.jsonl`, `.yaml`, `.toml`, `.ini`, `.cfg`, `.conf`, `.env`, `.properties`, `.log`

  Other plain-text files are shown as plain text. SPSS output (`.spv`) and MATLAB `.mat` files aren't supported. (`.ts` isn't included: macOS treats it as an MPEG transport-stream video.)
- **Markdown / R Markdown / Quarto** (`.md`, `.Rmd`, `.qmd`) are rendered with math, and **CSV/TSV** files are shown as tables.
  These are used only if no other viewer on your Mac handles them (e.g. QLMarkdown, or macOS's own CSV preview).
- Files over 4 MB are cut off, and very large files aren't highlighted, so Quick Look stays fast.
- Follows light/dark mode. Everything is bundled, so it works offline. The preview makes no network requests,
  and scripts in notebook HTML are stripped.

Requires macOS 12 Monterey or later (Apple silicon or Intel). It's a modern Quick Look *extension*, not a legacy `.qlgenerator`, so it keeps working on macOS 15+.

## Install

### Option A: download the app

1. Download `NotebookDynareQuickLook.zip` from the [latest release](../../releases/latest), unzip it, and move
   **Notebook & Dynare Quick Look.app** to `/Applications`.
2. The app isn't notarized by Apple, so clear the download quarantine flag and register the extension in Terminal:
   ```sh
   APP="/Applications/Notebook & Dynare Quick Look.app"
   xattr -dr com.apple.quarantine "$APP"
   /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R "$APP"
   pluginkit -a "$APP/Contents/PlugIns/NotebookModPreview.appex"
   pluginkit -e use -i io.github.thanhqtran.NotebookModQuickLook.Preview
   qlmanage -r
   pkill -KILL -f QuickLookUIService.xpc   # restarts Finder's Quick Look service (macOS relaunches it)
   ```
3. Select a notebook, `.mod`, `.py`, `.R`, `.m` or `.tex` file in Finder and press <kbd>Space</kbd>.

### Option B: build from source

You need Xcode or just the Command Line Tools (`xcode-select --install`). The build calls `swiftc` directly, so there's no Xcode project.

```sh
git clone https://github.com/thanhqtran/quicklook-notebook-dynare.git
cd quicklook-notebook-dynare
./build.sh install        # builds, copies to /Applications, registers the extension
# INSTALL_DIR=~/Applications ./build.sh install   to install somewhere else
```

## Troubleshooting

**Notebooks or code files show raw JSON, a white page, or another viewer.** When several Quick Look extensions accept the same file type, macOS picks one,
and you can't set a priority. Extensions that accept notebooks, JSON or "any file" can win over this one,
for example **Syntax Highlight** (sbarex) and **iPreview**. Turn those off under
System Settings → Privacy & Security → Extensions → Quick Look, or in Terminal:

```sh
pluginkit -mAvvv -p com.apple.quicklook.preview | grep -E '^\s*[+-]? +[a-z]'   # list Quick Look extensions (+ = enabled)
pluginkit -e ignore -i org.sbarex.SourceCodeSyntaxHighlight.QuickLookExtension
pluginkit -e ignore -i com.findergg.iPreview.Preview
# undo with:  pluginkit -e use -i <same id>
```

Code files can be caught the same way (Syntax Highlight also accepts them). `.mod` files can't: this is the only extension that accepts `org.dynare.mod`.
Legacy `.qlgenerator` plugins (e.g. *Jupyter Notebook Viewer*) don't get in the way, because extensions take priority over them.

**"Not found", a blank preview, or the old viewer right after installing or updating.** Finder's Quick Look service caches extensions
and can keep pointing at an old copy. Restart it (macOS relaunches it automatically):

```sh
qlmanage -r && pkill -KILL -f QuickLookUIService.xpc
```

**Previews worked, then stopped.** Make sure only one copy of the app exists on your Mac (e.g. not also in Downloads
or in a `build/` folder). Two copies with the same ID can make macOS drop the extension. Delete the extra copy and register again
with the `lsregister`/`pluginkit` commands from *Install → Option A*.

**Nothing happens at all.** Check the extension is enabled (`pluginkit -m -i io.github.thanhqtran.NotebookModQuickLook.Preview`
should print a line starting with `+`), then run `qlmanage -r` and relaunch Finder (<kbd>Option</kbd>+right-click its Dock icon → Relaunch).

**`.mod` files aren't recognized.** The app declares the `.mod` extension as *Dynare Model File* (`org.dynare.mod`).
If another app on your Mac also claims `.mod` (e.g. a music tracker), macOS may prefer that one.

## Uninstall

```sh
pluginkit -r "/Applications/Notebook & Dynare Quick Look.app/Contents/PlugIns/NotebookModPreview.appex"
rm -rf "/Applications/Notebook & Dynare Quick Look.app"
qlmanage -r
```

## How it works

The host app only carries the extension and the `.mod` type declaration. The extension (`NotebookModPreview.appex`) builds a self-contained HTML page
and shows it in a WKWebView, and the rendering itself happens in JavaScript.

| Path | What it does |
|---|---|
| `Sources/Shared/PageBuilder.swift` | Reads the file, detects the encoding, inlines JS/CSS/fonts into one HTML page |
| `Sources/Extension/PreviewViewController.swift` | The Quick Look controller (WKWebView) |
| `Sources/HostApp/main.swift` | Minimal host app (it shows an "installed" message) |
| `Resources/viewer.js`, `viewer.css` | Notebook and `.mod` rendering, plus the Dynare highlighter |
| `Resources/*.min.js`, `katex*`, `hl-*`, `fonts/` | Bundled [marked](https://marked.js.org), [KaTeX](https://katex.org), [highlight.js](https://highlightjs.org) |
| `Support/` | Info.plists and entitlements |
| `tools/` | Test helpers: `snapshot.swift` renders a page in WebKit to PNG; `build/render-page <resources> <file> <out.html>` writes the page the extension would show |

The list of accepted file types is generated by `tools/gen_types.py`. It claims each type by its declared name *and* by the `dyn.…` ID
macOS generates for extensions no app declares, so previews work whichever apps are installed. Edit the lists there and rerun it.

`./build.sh dist` builds `build/NotebookDynareQuickLook.zip` for a release. The app is ad-hoc signed. Building with
`EXTRA_SWIFT_FLAGS="-D DEBUG_SNAPSHOT"` makes the extension log to, and save a PNG of each preview in, its sandbox container.

## License

MIT, see [LICENSE](LICENSE). Bundled third-party libraries keep their own licenses, see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
