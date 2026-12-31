/* Renders a Jupyter notebook or a Dynare .mod file from the JSON payload embedded in the page. */
(function () {
  "use strict";

  const root = document.getElementById("root");
  const meta = JSON.parse(document.getElementById("meta").textContent);
  const raw = JSON.parse(document.getElementById("data").textContent); // a string

  // ---------- helpers ----------
  const esc = (s) =>
    String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const joinSrc = (s) => (Array.isArray(s) ? s.join("") : s == null ? "" : String(s));
  const stripAnsi = (s) => s.replace(/\x1b\[[0-9;?]*[ -\/]*[@-~]/g, "").replace(/\x1b\][^\x07]*\x07/g, "");
  const el = (tag, cls, html) => {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (html != null) e.innerHTML = html;
    return e;
  };

  // Remove anything that could run code or load remote content from untrusted HTML.
  function sanitize(html) {
    const t = document.createElement("template");
    t.innerHTML = html;
    t.content.querySelectorAll("script,iframe,object,embed,link,meta,base,form").forEach((n) => n.remove());
    t.content.querySelectorAll("*").forEach((n) => {
      for (const a of Array.from(n.attributes)) {
        const name = a.name.toLowerCase();
        const v = a.value.trim().toLowerCase();
        if (name.startsWith("on")) n.removeAttribute(a.name);
        else if ((name === "href" || name === "src" || name === "xlink:href") && v.startsWith("javascript:"))
          n.removeAttribute(a.name);
      }
    });
    return t.innerHTML;
  }

  // ---------- Dynare language for highlight.js ----------
  if (window.hljs) {
    hljs.registerLanguage("dynare", function (hljs) {
      const BLOCKS =
        "model initval endval histval shocks mshocks steady_state_model estimated_params " +
        "estimated_params_init estimated_params_bounds observation_trends optim_weights " +
        "homotopy_setup conditional_forecast_paths svar_identification moment_calibration " +
        "irf_calibration ramsey_constraints planner_objective verbatim end";
      const DECLS =
        "var varexo varexo_det parameters predetermined_variables trend_var log_trend_var " +
        "change_type model_local_variable";
      const COMMANDS =
        "steady check stoch_simul simul perfect_foresight_setup perfect_foresight_solver " +
        "estimation varobs resid model_diagnostics identification dynare_sensitivity " +
        "shock_decomposition realtime_shock_decomposition forecast calib_smoother " +
        "osr osr_params ramsey_model ramsey_policy discretionary_policy evaluate_planner_objective " +
        "write_latex_dynamic_model write_latex_static_model write_latex_original_model " +
        "write_latex_parameter_table write_latex_definitions model_info save_params_and_steady_state " +
        "load_params_and_steady_state set_dynare_seed options_ dsample extended_path " +
        "conditional_forecast plot_conditional_forecast bvar_density bvar_forecast sbvar ms_estimation " +
        "markov_switching occbin_setup occbin_solver smoother2histval histval_file initval_file " +
        "var_model pac_model trend_component_model method_of_moments";
      const FUNCS = "exp log ln log10 sqrt abs sign sin cos tan asin acos atan normcdf normpdf erf min max steady_state expectation diff adl";
      return {
        name: "Dynare",
        aliases: ["mod"],
        keywords: { keyword: BLOCKS + " " + DECLS, built_in: COMMANDS + " " + FUNCS, literal: "inf nan" },
        contains: [
          { className: "meta", begin: /^\s*@#/, end: /$/ },
          hljs.COMMENT("//", "$"),
          hljs.COMMENT("%", "$"),
          hljs.C_BLOCK_COMMENT_MODE,
          hljs.QUOTE_STRING_MODE,
          hljs.APOS_STRING_MODE,
          { className: "number", begin: /\b\d+(\.\d*)?([eE][-+]?\d+)?\b|\B\.\d+([eE][-+]?\d+)?\b/ },
          { className: "literal", begin: /\(\s*[-+]?\d+\s*\)/ }, // leads/lags like x(-1), x(+1)
          { className: "attr", begin: /\b[a-z_]+(?=\s*=)/, relevance: 0 },
        ],
      };
    });
  }

  // ---------- IRIS model language (.model) for highlight.js ----------
  if (window.hljs) {
    hljs.registerLanguage("iris", function (hljs) {
      return {
        name: "IRIS",
        case_insensitive: false,
        keywords: { built_in: "exp log sqrt abs min max normcdf normpdf diff difflog movavg movsum movprod", literal: "Inf NaN" },
        contains: [
          hljs.COMMENT("%\\{", "%\\}"),   // block comment
          hljs.COMMENT("%", "$"),
          hljs.C_BLOCK_COMMENT_MODE,
          hljs.C_LINE_COMMENT_MODE,
          { className: "keyword", begin: /![a-z_]+\b/ },                      // !transition_variables, !for, !end, ...
          { className: "operator", begin: /!!|=#|:=/ },                       // steady-state separator, dynamic-only
          hljs.QUOTE_STRING_MODE,
          hljs.APOS_STRING_MODE,                                              // 'Descriptions'
          { className: "literal", begin: /\{\s*[-+]?\s*\d+\s*\}/ },            // leads/lags x{-1}
          { className: "symbol", begin: /&[A-Za-z_]\w*/ },                    // steady-state reference &x
          { className: "variable", begin: /\$[A-Za-z_]\w*\$/ },               // substitutions $name$
          { className: "number", begin: /\b\d+(\.\d*)?([eE][-+]?\d+)?\b|\B\.\d+([eE][-+]?\d+)?\b/ },
        ],
      };
    });
  }

  // ---------- EViews programs (.prg) and SPSS syntax (.sps) for highlight.js ----------
  if (window.hljs) {
    hljs.registerLanguage("eviews", function (hljs) {
      return {
        name: "EViews",
        case_insensitive: true,
        keywords: {
          keyword:
            "if then else endif for to step next while wend subroutine endsub call return stop exitloop include " +
            "smpl series genr scalar vector matrix sym coef string svector group equation model system var sspace " +
            "table graph text spool sample alpha valmap logl pool rowvector frml link " +
            "load wfopen wfcreate wfsave wfclose wfuse pageselect pagecreate pagedelete pagerename pageload pagesave " +
            "close cd delete rename copy freeze show print ls tsls arch gmm solve append addassign addinit " +
            "scenario fetch store read write import export output setmaxerrs seterrcount logmode poff pon",
          literal: "na",
        },
        contains: [
          hljs.COMMENT("'", "$"),                                   // EViews comments start with an apostrophe
          hljs.QUOTE_STRING_MODE,
          { className: "built_in", begin: /@[A-Za-z_]\w*/ },        // @functions: @all, @mean, @runpath
          { className: "variable", begin: /[%!][A-Za-z_]\w*/ },     // program variables %str, !num
          { className: "subst", begin: /\{[%!]?[A-Za-z_]\w*\}/ },  // replacement variables {%name}
          { className: "number", begin: /\b\d+(\.\d*)?([eE][-+]?\d+)?\b/ },
          { className: "literal", begin: /\(\s*[-+]?\d+\s*\)/ },   // lags x(-1)
        ],
      };
    });
    hljs.registerLanguage("spss", function (hljs) {
      return {
        name: "SPSS",
        case_insensitive: true,
        keywords: {
          keyword:
            "get file save outfile dataset activate name close compute recode into if select do end else elseif " +
            "loop repeat execute frequencies descriptives crosstabs means regression logistic correlations " +
            "t-test oneway unianova glm factor examine npar tests nonpar corr graph ggraph aggregate break " +
            "match files add sort cases by split filter weight off variable variables value labels label missing " +
            "values formats string numeric rename delete keep drop define enddefine begin program data list " +
            "list temporary sample n of title subtitle set show display insert include import export cd " +
            "autorecode count rank exe statistics output sav xsave",
          literal: "sysmis all to with and or not eq ne lt gt le ge",
        },
        contains: [
          hljs.COMMENT(/^\s*\*/, /\.\s*$/),                        // * comment ... .
          hljs.COMMENT(/^\s*comment\b/i, /\.\s*$/),
          hljs.C_BLOCK_COMMENT_MODE,
          hljs.QUOTE_STRING_MODE,
          hljs.APOS_STRING_MODE,
          { className: "attr", begin: /\/[A-Za-z_]+/ },             // /SUBCOMMAND
          { className: "variable", begin: /![A-Za-z_]\w*/ },       // macro arguments
          { className: "number", begin: /\b\d+(\.\d*)?([eE][-+]?\d+)?\b/ },
        ],
      };
    });
  }

  function highlight(code, lang) {
    if (window.hljs && lang && hljs.getLanguage(lang)) {
      try {
        return hljs.highlight(code, { language: lang, ignoreIllegals: true }).value;
      } catch (e) {}
    }
    return esc(code);
  }

  // ---------- markdown + math ----------
  const katexMacros = {};
  function tex(src, display) {
    if (!window.katex) return esc(src);
    try {
      return katex.renderToString(src, { displayMode: display, throwOnError: false, macros: katexMacros, globalGroup: true, trust: false, strict: "ignore" });
    } catch (e) {
      return '<code class="tex-error">' + esc(src) + "</code>";
    }
  }

  // Protect math from the markdown parser (so _ and * inside $...$ survive), then restore it.
  const MATH_RE = new RegExp(
    [
      "(```[\\s\\S]*?```|~~~[\\s\\S]*?~~~|`[^`\\n]+`)", // 1: code (left alone)
      "(\\$\\$[\\s\\S]+?\\$\\$)", // 2: $$display$$
      "(\\\\\\[[\\s\\S]+?\\\\\\])", // 3: \[display\]
      "(\\\\begin\\{([a-zA-Z]+\\*?)\\}[\\s\\S]+?\\\\end\\{\\5\\})", // 4,5: \begin{env}..\end{env}
      "(\\\\\\([\\s\\S]+?\\\\\\))", // 6: \(inline\)
      "((?<![\\\\$])\\$(?![\\s$])(?:\\\\.|[^$\\n\\\\])+?(?<!\\s)\\$(?!\\d))", // 7: $inline$
    ].join("|"),
    "g"
  );

  function renderMarkdown(src, attachments) {
    const maths = [];
    const protectedSrc = src.replace(MATH_RE, (m, code, dd, br, env, envName, par, dol) => {
      if (code) return m;
      let html;
      if (dd) html = tex(dd.slice(2, -2), true);
      else if (br) html = tex(br.slice(2, -2), true);
      else if (env) html = tex(env, true);
      else if (par) html = tex(par.slice(2, -2), false);
      else html = tex(dol.slice(1, -1), false);
      maths.push(html);
      return "@@MATH" + (maths.length - 1) + "@@";
    });
    let html = window.marked ? marked.parse(protectedSrc, { gfm: true, breaks: false }) : "<pre>" + esc(protectedSrc) + "</pre>";
    html = sanitize(html);
    html = html.replace(/@@MATH(\d+)@@/g, (_, i) => maths[+i]);
    if (attachments) {
      html = html.replace(/(src=")attachment:([^"]+)"/g, (m, pre, name) => {
        const a = attachments[decodeURIComponent(name)];
        if (!a) return m;
        const mime = Object.keys(a)[0];
        return pre + "data:" + mime + ";base64," + joinSrc(a[mime]).replace(/\s/g, "") + '"';
      });
    }
    return html;
  }

  function highlightCodeBlocks(container, defaultLang) {
    container.querySelectorAll("pre code").forEach((c) => {
      const m = /language-([\w+-]+)/.exec(c.className);
      const lang = m ? m[1] : null;
      if (lang && window.hljs && hljs.getLanguage(lang)) c.innerHTML = highlight(c.textContent, lang);
      c.classList.add("hljs");
    });
  }

  // ---------- notebook ----------
  function prompt(label, n) {
    return el("div", "prompt", n == null || n === "" ? "" : label + "[" + esc(n) + "]:");
  }

  function renderOutput(o, lang) {
    const t = o.output_type;
    if (t === "stream") {
      const text = stripAnsi(joinSrc(o.text));
      return el("pre", "stream" + (o.name === "stderr" ? " stderr" : ""), esc(text));
    }
    if (t === "error" || t === "pyerr") {
      const tb = (o.traceback || []).map((l) => stripAnsi(String(l))).join("\n");
      return el("pre", "error", esc(tb || (o.ename + ": " + o.evalue)));
    }
    // execute_result / display_data (v4) and pyout / display_data (v3)
    let data = o.data;
    if (!data) {
      data = {};
      const v3 = { png: "image/png", jpeg: "image/jpeg", svg: "image/svg+xml", html: "text/html", latex: "text/latex", text: "text/plain", markdown: "text/markdown", json: "application/json" };
      for (const k in v3) if (o[k] != null) data[v3[k]] = o[k];
    }
    const has = (k) => data[k] != null;
    if (has("image/png") || has("image/jpeg") || has("image/gif")) {
      const mime = has("image/png") ? "image/png" : has("image/jpeg") ? "image/jpeg" : "image/gif";
      const img = document.createElement("img");
      img.src = "data:" + mime + ";base64," + joinSrc(data[mime]).replace(/\s/g, "");
      const md = (o.metadata && o.metadata[mime]) || {};
      if (md.width) img.style.width = md.width + "px";
      const d = el("div", "image");
      d.appendChild(img);
      return d;
    }
    if (has("image/svg+xml")) {
      const img = document.createElement("img");
      img.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(joinSrc(data["image/svg+xml"]));
      const d = el("div", "image");
      d.appendChild(img);
      return d;
    }
    if (has("text/html")) return el("div", "html-output", sanitize(joinSrc(data["text/html"])));
    if (has("text/markdown")) return el("div", "markdown", renderMarkdown(joinSrc(data["text/markdown"])));
    if (has("text/latex")) return el("div", "latex", renderMarkdown(joinSrc(data["text/latex"])));
    if (has("application/json")) return el("pre", "stream", esc(JSON.stringify(data["application/json"], null, 2)));
    if (has("text/plain")) return el("pre", "stream", esc(stripAnsi(joinSrc(data["text/plain"]))));
    const kinds = Object.keys(data);
    return kinds.length ? el("div", "unsupported", "[output: " + esc(kinds.join(", ")) + "]") : null;
  }

  function renderNotebook(nb) {
    let cells = nb.cells;
    if (!cells && nb.worksheets) cells = (nb.worksheets[0] || {}).cells || []; // nbformat 3
    cells = cells || [];
    const md = nb.metadata || {};
    const lang = ((md.language_info && md.language_info.name) || (md.kernelspec && md.kernelspec.language) || "python").toLowerCase();
    const kernel = (md.kernelspec && md.kernelspec.display_name) || lang;

    const counts = { code: 0, markdown: 0 };
    cells.forEach((c) => (counts[c.cell_type] = (counts[c.cell_type] || 0) + 1));
    const header = el("header", "bar");
    header.innerHTML =
      '<span class="name">' + esc(meta.name) + "</span>" +
      '<span class="info">' + esc(kernel) + " · " + counts.markdown + " markdown · " + counts.code + " code cells</span>";
    root.appendChild(header);

    const main = el("main", "notebook");
    for (const c of cells) {
      const type = c.cell_type;
      const src = joinSrc(c.source != null ? c.source : c.input);
      const row = el("section", "cell " + type);
      if (type === "markdown") {
        row.appendChild(el("div", "prompt"));
        const body = el("div", "body markdown", renderMarkdown(src, c.attachments));
        highlightCodeBlocks(body, lang);
        row.appendChild(body);
      } else if (type === "heading") {
        row.appendChild(el("div", "prompt"));
        const lvl = Math.min(Math.max(c.level || 1, 1), 6);
        row.appendChild(el("div", "body markdown", renderMarkdown("#".repeat(lvl) + " " + src)));
      } else if (type === "code") {
        const n = c.execution_count != null ? c.execution_count : c.prompt_number;
        const input = el("div", "input");
        input.appendChild(prompt("In ", n == null ? " " : n));
        const pre = el("pre", "code");
        const code = el("code", "hljs", highlight(src, lang));
        pre.appendChild(code);
        input.appendChild(pre);
        row.appendChild(input);
        for (const o of c.outputs || []) {
          const out = renderOutput(o, lang);
          if (!out) continue;
          const orow = el("div", "output");
          orow.appendChild(o.output_type === "execute_result" || o.output_type === "pyout" ? prompt("Out", n) : el("div", "prompt"));
          orow.appendChild(out);
          row.appendChild(orow);
        }
      } else {
        // raw cell
        row.appendChild(el("div", "prompt"));
        row.appendChild(el("pre", "body raw", esc(src)));
      }
      main.appendChild(row);
    }
    if (!cells.length) main.appendChild(el("p", "empty", "This notebook has no cells."));
    root.appendChild(main);
  }

  // ---------- source / plain text ----------
  const LANG_LABELS = {
    dynare: "Dynare model", iris: "IRIS model", eviews: "EViews program", spss: "SPSS syntax", vbnet: "SPSS script", matlab: "MATLAB", objectivec: "Objective-C", python: "Python", r: "R", julia: "Julia",
    stata: "Stata", latex: "LaTeX", fortran: "Fortran", bash: "Shell", c: "C", cpp: "C++", swift: "Swift", go: "Go",
    rust: "Rust", java: "Java", kotlin: "Kotlin", javascript: "JavaScript", typescript: "TypeScript", ruby: "Ruby",
    perl: "Perl", lua: "Lua", php: "PHP", csharp: "C#", sql: "SQL", json: "JSON", yaml: "YAML", ini: "Config",
    xml: "XML", css: "CSS", scss: "SCSS", less: "Less", diff: "Diff", makefile: "Makefile", markdown: "Markdown",
    scala: "Scala", haskell: "Haskell", dart: "Dart", elixir: "Elixir", clojure: "Clojure", groovy: "Groovy",
    gradle: "Gradle", nix: "Nix", erlang: "Erlang", protobuf: "Protocol Buffers", graphql: "GraphQL", dos: "Batch",
    powershell: "PowerShell", vim: "Vim script", sas: "SAS", dockerfile: "Dockerfile", cmake: "CMake",
  };
  const HIGHLIGHT_LIMIT = 1500000; // characters; bigger files are shown without colors to stay fast

  function header(info) {
    const h = el("header", "bar");
    h.innerHTML = '<span class="name">' + esc(meta.name) + '</span><span class="info">' + esc(info.filter(Boolean).join(" · ")) + "</span>";
    root.appendChild(h);
  }
  function truncationNotice() {
    if (meta.truncated)
      root.appendChild(el("div", "notice", "Only the first " + meta.maxMB + " MB of this file are shown."));
  }

  function renderText(text, lang) {
    const lines = text.replace(/\r\n?/g, "\n").split("\n");
    if (lines.length > 1 && lines[lines.length - 1] === "") lines.pop();
    const big = text.length > HIGHLIGHT_LIMIT;
    header([LANG_LABELS[lang] || (meta.ext === "dat" ? "Data" : ""), lines.length.toLocaleString() + " lines", meta.encoding, big ? "not highlighted (large file)" : ""]);
    truncationNotice();
    const wrap = el("div", "source");
    const gutter = el("pre", "gutter", lines.map((_, i) => i + 1).join("\n"));
    const pre = el("pre", "code");
    const body = lines.join("\n");
    pre.appendChild(el("code", "hljs", big ? esc(body) : highlight(body, lang)));
    wrap.appendChild(gutter);
    wrap.appendChild(pre);
    root.appendChild(wrap);
  }

  // ---------- Markdown / R Markdown / Quarto documents ----------
  function renderMarkdownDoc(text) {
    let src = text.replace(/\r\n?/g, "\n");
    let front = null;
    const fm = /^---\n([\s\S]*?)\n(---|\.\.\.)\n/.exec(src); // YAML front matter
    if (fm) { front = fm[1]; src = src.slice(fm[0].length); }
    // R Markdown / Quarto chunks: ```{r label, echo=FALSE} → ```r
    src = src.replace(/^(\s*)```\s*\{\s*([A-Za-z0-9_+-]+)[^}\n]*\}/gm, "$1```$2");
    const kind = { rmd: "R Markdown", qmd: "Quarto" }[meta.ext] || "Markdown";
    header([kind, meta.encoding]);
    truncationNotice();
    const main = el("main", "document");
    if (front) {
      const pre = el("pre", "front-matter");
      pre.appendChild(el("code", "hljs", highlight(front, "yaml")));
      main.appendChild(pre);
    }
    const body = el("div", "markdown", renderMarkdown(src));
    highlightCodeBlocks(body);
    main.appendChild(body);
    root.appendChild(main);
  }

  // ---------- CSV / TSV ----------
  const MAX_ROWS = 2000;
  function parseDelimited(text, delim) {
    const rows = [];
    let row = [], field = "", i = 0, quoted = false;
    const n = text.length;
    while (i < n && rows.length <= MAX_ROWS) {
      const c = text[i];
      if (quoted) {
        if (c === '"') {
          if (text[i + 1] === '"') { field += '"'; i += 2; continue; }
          quoted = false; i++; continue;
        }
        field += c; i++; continue;
      }
      if (c === '"' && field === "") { quoted = true; i++; continue; }
      if (c === delim) { row.push(field); field = ""; i++; continue; }
      if (c === "\n" || c === "\r") {
        row.push(field); rows.push(row); row = []; field = "";
        if (c === "\r" && text[i + 1] === "\n") i++;
        i++; continue;
      }
      field += c; i++;
    }
    if (field !== "" || row.length) { row.push(field); rows.push(row); }
    const more = i < n;
    return { rows, more };
  }

  function renderTable(text) {
    let delim = meta.delimiter;
    const firstLine = text.slice(0, text.indexOf("\n") >>> 0);
    if (delim === "," && (firstLine.split(";").length > firstLine.split(",").length)) delim = ";"; // European CSV
    const { rows, more } = parseDelimited(text, delim);
    const totalLines = (text.match(/\n/g) || []).length + (text.endsWith("\n") ? 0 : 1);
    const cols = rows.reduce((m, r) => Math.max(m, r.length), 0);
    header(["Table", Math.max(totalLines - 1, 0).toLocaleString() + " rows", cols + " columns", meta.encoding]);
    truncationNotice();
    const shown = rows.slice(0, MAX_ROWS + 1);
    const parts = ['<table class="csv"><thead><tr><th class="rownum"></th>'];
    for (const h of shown[0] || []) parts.push("<th>" + esc(h) + "</th>");
    parts.push("</tr></thead><tbody>");
    for (let r = 1; r < shown.length; r++) {
      parts.push('<tr><td class="rownum">' + r + "</td>");
      for (let c = 0; c < cols; c++) {
        const v = shown[r][c] == null ? "" : shown[r][c];
        parts.push(/^\s*[-+]?(\d[\d,]*\.?\d*|\.\d+)([eE][-+]?\d+)?%?\s*$/.test(v) ? '<td class="num">' : "<td>", esc(v), "</td>");
      }
      parts.push("</tr>");
    }
    parts.push("</tbody></table>");
    const wrap = el("div", "table-wrap", parts.join(""));
    root.appendChild(wrap);
    if (more || rows.length > MAX_ROWS)
      root.appendChild(el("div", "notice", "Showing the first " + MAX_ROWS.toLocaleString() + " rows."));
  }

  // ---------- number formatting for data previews ----------
  function num(v) {
    if (v == null) return "";
    const a = Math.abs(v);
    if (a !== 0 && (a >= 1e7 || a < 1e-4)) return v.toExponential(3);
    return v.toLocaleString("en-US", { maximumFractionDigits: a >= 100 ? 2 : 4 });
  }

  function sparkline(points) {
    const vals = points.filter((v) => v != null);
    if (vals.length < 2) return "";
    const lo = Math.min(...vals), hi = Math.max(...vals), w = 120, h = 22, n = points.length;
    let d = "", pen = false;
    points.forEach((v, i) => {
      if (v == null) { pen = false; return; }
      const x = (i / Math.max(n - 1, 1)) * w, y = hi === lo ? h / 2 : h - 2 - ((v - lo) / (hi - lo)) * (h - 4);
      d += (pen ? "L" : "M") + x.toFixed(1) + " " + y.toFixed(1);
      pen = true;
    });
    return '<svg class="spark" viewBox="0 0 ' + w + " " + h + '" width="' + w + '" height="' + h + '"><path d="' + d + '"/></svg>';
  }

  function section(title, count, body, open) {
    const det = el("details", "section");
    if (open !== false) det.open = true;
    det.innerHTML = "<summary>" + esc(title) + (count != null ? ' <span class="count">' + esc(count) + "</span>" : "") + "</summary>";
    det.appendChild(body);
    return det;
  }

  // ---------- EViews workfiles (.wf1) ----------
  function renderEViews(d) {
    header(["EViews workfile", d.frequency, d.range, d.observations.toLocaleString() + " obs", d.objectCount + " objects"]);
    const main = el("main", "data-doc");
    if (d.series.length) {
      const rows = d.series.map((s) =>
        "<tr><td class=\"name\">" + esc(s.name) + "</td><td>" + sparkline(s.spark) + '</td><td class="num">' + s.obs +
        "</td><td>" + esc(s.first) + "</td><td>" + esc(s.last) + '</td><td class="num">' + num(s.mean) +
        '</td><td class="num">' + num(s.min) + '</td><td class="num">' + num(s.max) + '</td><td class="num">' + num(s.lastValue) + "</td></tr>");
      main.appendChild(section("Series", d.series.length, el("div", "table-wrap", '<table class="grid"><thead><tr><th>Name</th><th></th><th>Obs</th><th>First</th><th>Last</th><th>Mean</th><th>Min</th><th>Max</th><th>Last value</th></tr></thead><tbody>' + rows.join("") + "</tbody></table>")));
    }
    if (d.scalars.length) {
      const rows = d.scalars.map((s) => '<tr><td class="name">' + esc(s.name) + '</td><td class="num">' + num(s.value) + "</td></tr>");
      main.appendChild(section("Scalars", d.scalars.length, el("div", "table-wrap", '<table class="grid"><thead><tr><th>Name</th><th>Value</th></tr></thead><tbody>' + rows.join("") + "</tbody></table>")));
    }
    if (d.others.length) {
      const groups = {};
      d.others.forEach((o) => (groups[o.type] = groups[o.type] || []).push(o.name));
      const html = Object.keys(groups).sort().map((t) =>
        '<p><span class="kind">' + esc(t) + " (" + groups[t].length + ")</span> " + groups[t].map(esc).join(", ") + "</p>").join("");
      main.appendChild(section("Other objects", d.others.length, el("div", "objects", html)));
    }
    root.appendChild(main);
  }

  // ---------- SPSS data files (.sav) ----------
  function renderSPSS(d) {
    header(["SPSS data", d.cases >= 0 ? d.cases.toLocaleString() + " cases" : "", d.variables.length + " variables", d.encoding]);
    const main = el("main", "data-doc");
    const info = [d.fileLabel, d.product, d.created ? "created " + d.created : ""].filter(Boolean).map(esc).join(" · ");
    if (info) main.appendChild(el("p", "file-info", info));

    // Data grid with an optional value-label view
    const labelMaps = d.variables.slice(0, d.columns.length).map((v) => {
      const m = {};
      v.valueLabels.forEach(([k, l]) => (m[k] = l));
      return m;
    });
    const hasLabels = labelMaps.some((m) => Object.keys(m).length);
    const wrap = el("div", "");
    let showLabels = false;
    const grid = el("div", "table-wrap");
    function drawGrid() {
      const head = d.columns.map((c, i) => '<th title="' + esc(d.variables[i].label) + '">' + esc(c) + "</th>").join("");
      const body = d.rows.map((r, ri) =>
        '<tr><td class="rownum">' + (ri + 1) + "</td>" + r.map((v, ci) => {
          if (v == null) return '<td class="missing">.</td>';
          const lab = labelMaps[ci][v];
          const shown = showLabels && lab != null ? lab : v;
          const isNum = d.variables[ci].type === "Numeric" && !(showLabels && lab != null);
          return "<td" + (isNum ? ' class="num"' : "") + (lab != null ? ' title="' + esc(v + " = " + lab) + '"' : "") + ">" + esc(shown) + "</td>";
        }).join("") + "</tr>").join("");
      grid.innerHTML = '<table class="grid csv"><thead><tr><th class="rownum"></th>' + head + "</tr></thead><tbody>" + body + "</tbody></table>";
    }
    if (hasLabels) {
      const bar = el("label", "toggle", '<input type="checkbox"> Show value labels');
      bar.querySelector("input").addEventListener("change", (e) => { showLabels = e.target.checked; drawGrid(); });
      wrap.appendChild(bar);
    }
    drawGrid();
    wrap.appendChild(grid);
    const more = [];
    if (d.cases > d.rows.length) more.push("first " + d.rows.length + " of " + d.cases.toLocaleString() + " cases");
    if (d.variables.length > d.columns.length) more.push("first " + d.columns.length + " variables");
    main.appendChild(section("Data", more.length ? more.join(", ") : d.rows.length + " cases", wrap));

    // Variable dictionary
    const vrows = d.variables.map((v, i) => {
      const vl = v.valueLabels.slice(0, 12).map(([k, l]) => esc(k) + " = " + esc(l)).join("; ") + (v.valueLabels.length > 12 ? "; … (" + v.valueLabels.length + ")" : "");
      return '<tr><td class="rownum">' + (i + 1) + '</td><td class="name">' + esc(v.name) + "</td><td>" + esc(v.label) + "</td><td>" + esc(v.type) + "</td><td>" + esc(v.format) + '</td><td class="labels">' + vl + "</td></tr>";
    });
    main.appendChild(section("Variables", d.variables.length, el("div", "table-wrap", '<table class="grid"><thead><tr><th></th><th>Name</th><th>Label</th><th>Type</th><th>Format</th><th>Value labels</th></tr></thead><tbody>' + vrows.join("") + "</tbody></table>")));
    root.appendChild(main);
  }

  function renderMessage(title, detail) {
    root.appendChild(el("div", "message", "<h2>" + esc(title) + "</h2><p>" + esc(detail) + "</p>"));
  }

  try {
    if (meta.kind === "notebook") {
      let nb;
      try {
        nb = JSON.parse(raw);
      } catch (e) {
        renderMessage("Could not parse notebook JSON", String(e.message || e));
        renderText(raw, "json");
        return;
      }
      renderNotebook(nb);
    } else if (meta.kind === "markdown") {
      renderMarkdownDoc(raw);
    } else if (meta.kind === "table") {
      renderTable(raw);
    } else if (meta.kind === "eviews") {
      renderEViews(JSON.parse(raw));
    } else if (meta.kind === "spss") {
      renderSPSS(JSON.parse(raw));
    } else if (meta.kind === "message") {
      renderMessage(meta.title, raw);
    } else if (meta.kind === "binary") {
      renderMessage(meta.name + " is not a text file",
        meta.ext === "mod"
          ? "This .mod file contains binary data (it may be a compiled Fortran module or a tracker music file, not a Dynare model)."
          : meta.ext === "dat"
          ? "This .dat file contains binary data (for example a MATLAB file saved without -ascii), so there is no text to show."
          : "This file contains binary data, so there is no text to show.");
    } else {
      renderText(raw, meta.lang || "plaintext");
    }
  } catch (e) {
    renderMessage("Preview failed", String((e && e.stack) || e));
  }
})();
