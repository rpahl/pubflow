# pubflow — design

The agreed design of pubflow and the reasons behind it. `ARCHITECTURE.md` maps the
code; the open work is in the GitHub issues; the help pages and vignettes document the API.
This file keeps what none of them show: **why** things are the way they are. Cite a
decision by its number (e.g. D19) in code comments, commits and PRs, and add a new one
here (not a renumbering) when a change settles a design question.

## 1. Purpose and scope

pubflow is the companion of [pipeflow](https://github.com/rpahl/pipeflow). pipeflow
computes; pubflow covers everything around a pipeline that is needed to *publish* its
results:

1. **Parameters**: self-describing param objects, configs, validity checks.
2. **Parameter UI**: Shiny modules that build inputs from a pipeline's params.
3. **Outputs and documents**: conventions for step outputs (tables, figures, text) and
   a document tree that layout steps build from them.
4. **Viewer and rendering**: HTML for the in-app viewer; HTML, DOCX, PDF and Markdown
   files.
5. **Reports**: report specs, traceability (trace stamp, file names, session info) and
   DOCX post-processors (header and footer lines, locks).

Non-goals: app-specific content, data access, statistics, async orchestration (apps do
it; pubflow offers pure functions that run in any worker), Excel/PowerPoint export,
conditional params, interactive widgets in DOCX/PDF.

Later versions: incremental per-section viewer updates and lazy image loading;
conditional params (`visible_if`); interactive widgets with static fallbacks; Excel
export of tables; offline math for HTML files (bundled KaTeX/MathJax).

## 2. Constraints

- Develop with R 4.5.3; support R >= 4.3 (CI checks the oldest).
- pipeflow >= 0.6.0 from CRAN (D9).
- pandoc >= 3.6; optional xelatex and typst for PDF.
- Regulated (GxP-style) use: traceable, deterministic output; errors never silently
  in a deliverable; all times in UTC.
- Performance matters (see §4).

## 3. Principles

- **pubflow never runs a pipeline** (D19): apps and tests call `pip_run()`.
- **Same document and spec give identical Markdown/HTML**: stable ids and numbering, no
  randomness, time only from metadata.
- **A table shows identical cell text in every output format** (D15, D16).
- **Errors are never embedded silently**: an error in a document is an explicit error
  item (a marked box) that reports refuse unless asked otherwise (D21, D32).
- No global options changed on load; no S3 methods for base generics (the one exception
  is a method on pipeflow's own output hook, D38); no Shiny private internals; no
  per-session state in package globals.
- Prefer extending pipeflow's mechanisms to reimplementing them (D9, D19, D36-D38).

Error classes all inherit `pubflow_error` (`pubflow_invalid_param`,
`pubflow_render_error`, `pubflow_tool_missing`, `pubflow_unsupported_output`,
`pubflow_pipeline_output`, `pubflow_not_done`); they are rlang errors built in
`R/errors.R`. Step errors are pipeflow's (`pipeflow_step_error`, `pipeflow_key_error`).

## 4. Performance targets

Workload "R15" (`inst/bench/r15.R`): 15 sections, one pipeline per group, each with 4
texts, 3 tables and 3 figures, plus 30 extra tables. Targets: making the document from
computed outputs < 200 ms; `pub_html()` with a warm cache < 500 ms (measured 99 ms);
`pub_render(format = "docx")` with a warm cache < 5 s; native Word table 40x8 < 10 ms;
param UI initial render (20 params) < 100 ms. Benchmarks do not run on CI; record
results in the PR (`reference/benchmarks.md` has the measurements behind the decisions).

## 5. Decision log

### Scope and dependencies

| # | Decision |
|---|---|
| D1 | The package is called **pubflow** ("publishing workflow"). |
| D2 | No knitr/rmarkdown in the rendering. Outputs go into an in-memory **document tree**, rendered to HTML with htmltools (UI, HTML files) or to **Pandoc Markdown with raw format-specific blocks and one pandoc call** (DOCX, PDF, Markdown). The vignettes use knitr and rmarkdown (Suggests only). |
| D3 | PDF via LaTeX (xelatex, default) and Typst (optional). |
| D7 | Scope of v0.1: params, param UI, outputs and tables, document tree, HTML renderer and viewer, DOCX/PDF/Markdown rendering, report specs and post-processors. |
| D9 | Requires pipeflow >= 0.6.0. A problem better solved in pipeflow is solved there (the maintainer is the same) if the change is not invasive; until the fix is on CRAN, pubflow pins the pipeflow commit in `Remotes`. pipeflow hands plain values to step functions through pubflow's `pip_param_value()` method. |
| D12 | The Shiny UI works with Bootstrap 3 and 5. |
| D13 | Develop with R 4.5.3, support R >= 4.3, verified on CI. |

### Parameters

| # | Decision |
|---|---|
| D8 | Params are self-describing objects (`param()`) with validity rules; cross-field rules use `param_group()` plus `add_validity()`. |
| D10 | Categorical params are **factors** (levels = choices); yes/no choices are lowercase. |
| D11 | Invalid input: inline message, highlight and **restore the last valid value** (default); "keep and mark invalid" is optional. |
| D35 | No exported attribute filter for configs: filtering the params of a pipeline is `pub_get_params(x, ...)`, filtering a config is `Filter()`. |
| D36 | Params are set with **pipeflow's setter hook**: pubflow's method for `` `pip_param_value<-` `` merges a plain value into the stored param and validates it; `pipeflow::pip_set_params()` collects all failures and sets nothing. Configs are applied with `pip_set_params(x, config, unknown = "error")`. pubflow keeps only `pub_get_params()`. |
| D46 | Params have **one value per name**: pipeflow sets the params of a view in every step of the pipeline that has them, and warns (`pipeflow_param_conflict`) when a new step's param differs from the same param elsewhere. So a param UI on a view (`pub_pipeline_params_server(pip = pip_view(...))`) needs no step-selection argument. `pip_replace(keep_params = TRUE)` keeps a step's param objects. |
| D47 | Param constructors only for distinct value types: `param()`, `numeric_param()`, `numeral_param()`, `choice_param()`, `param_group()`. Specialisations (yes/no, on/off) are examples in `?param`; an app keeps its own. |
| D48 | **Locked params are shown as disabled inputs**: a param attribute `locked = TRUE` (set in a config) or a locked pipeflow step that holds the name. The UI marks a param locked if *any* step holding the name is locked (pipeflow skips locked steps, so a change would otherwise leave steps with different values). The server ignores changes of locked inputs; the attribute binds the UI only, code can still set the value. Step locks alone can't fix params, since a locked step also freezes its output. |
| D49 | The param UI shows **all params by default** (`filter = list()`): an extra input is visible and fixed with one argument, a missing one is not. |
| D50 | **Accessible param UI**, checked with axe-core on Bootstrap 3 and 5: every input has an accessible name (`<label for>` or a named `role="group"`), group headings are fieldset legends, description tooltips also show on keyboard focus and hide on Escape, a viewer with fixed height is a focusable region. Not pubflow's to fix: shinyWidgets radio buttons on Bootstrap 3, ion.rangeSlider handles, page landmarks. |

### Steps, pipelines and documents

| # | Decision |
|---|---|
| D5 | Document structure is explicit, built by layout steps, not derived from pipeline groups or tags. |
| D6 | Output metadata lives in **one attribute**, `attr(x, "pubflow")` (a named list). |
| D14 | Split/apply/combine uses pipeflow's exec modes (`split`/`reduce`); nested pipelines are the general tool. |
| D19 | **Documents are built in pipeline steps.** A *layout step* takes other steps' outputs (`~step`) and returns a `pub_doc()`, `pub_section()` or a list of outputs; pipeflow resolves dependencies, runs only what the document needs and maps over partitions. Declarative outlines (selectors, per-group repetition) were rejected: they duplicated pipeflow. |
| D20 | **Outputs must not keep the pipeline alive.** A ggplot keeps the frame of its step; if that frame reaches the pipeline, an output that travels (to a worker, to disk, into a long-lived viewer) drags the pipeline and its data along (40.8 MB against 0.77 MB in the measurement). Documented, not checked at run time (a check costs ~65 ms per ggplot and is unreliable): write steps that make figures, fits or closures as top-level functions and give them to `pip_add()`; apps test the serialized size of real documents. |
| D21 | **Failures in documents.** The viewer runs with `pip_run(on_error = "continue")`; layout steps write `~try(step)` for inputs that may arrive failed and place the failure object as an error item. Computation steps never see failure objects. Reports run with `on_error = "stop"`; `pub_render()` refuses error items unless the spec allows them. A mapped step fails per partition key, so only the sections of failed keys show an error box. |
| D34 | **Documents across pipelines.** Groups with their own params, UI or runs are independent pipelines from one constructor; each has a layout step for its part and a **report pipeline** assembles the report. Parts are read with `pub_out()`, which returns a step's output only if the step is "done" (a failed step keeps its old output otherwise); a part that isn't done is a `pubflow_not_done` error or, with `on_error = "item"`, an error item. Groups that share one param set and are computed together stay **nested pipelines** (D37). |
| D37 | **Nested pipelines are pipeline functions**: `as.function(inner, out = <steps>)` is the function of an outer step, with one kept inner pipeline per partition key, so a change re-runs only the inner steps it outdates. Added with `pipeflow::pip_add()`. |
| D38 | **No step wrapper**: steps are added with `pip_add()` and replaced with `pip_replace()`. pubflow's methods on pipeflow's `pip_output_value()` stamp ggplots and recorded plots for the figure cache. Layout steps need `~try()` per fallible input (a forgotten one skips the step, so the viewer shows no document). |
| D39 | **Tags select the steps of a layout step**: `pub_layout_inputs(x)` returns `~try(step)` for every step of a pipeline or view, to be given as `params` of a layout step whose function takes `...`. pipeflow's tags and views decide what a report shows; pubflow adds no selection or run logic. |
| D41 | Items carry **no provenance** besides the figure stamp: traceability is per document (trace stamp, file names, `pub_session_info()`), and a stamp on texts and tables would change cache keys on every re-run. |
| D42 | **Steps are not added during a run**: such a step can't be named as `~step`, and reading its output through `.self` bypasses dependency tracking. Variable numbers of outputs are covered by named lists, split steps and pipeline functions. |
| D55 | **One section per view is a ready-made layout**: `pub_layout_sections(sections)` takes a named list of views (one per section, titled by its name) and returns the function of a layout step for `pip_add()`, so `exec` and `after` stay available. Views, not tags: selection stays in `pip_view()` (D39), tags keep one meaning, and the structure stays explicit (D5). One layout step, not one step per section: a failed input is still an error box in its section. No switch params: a section is left out if all its outputs are `NULL`, so a step switched off by a param returns `NULL` (an upstream failure still shows in it; an app that must hide it writes its own layout on `pub_layout_inputs()`). Other layouts keep using `pub_layout_inputs()`. |
| D57 | **The viewer marks a pending document**: while Shiny marks the document output `recalculating` (also during a run that blocks the session, as Shiny sends that state first) for more than 0.5 s, the viewer shows "Updating ..."; for states Shiny can't see (async runs, params not applied yet) `pub_viewer_server(pending =)` takes a reactive returning a label or `NULL` (no `TRUE`/`FALSE`: one type, the app names the state). The document is shown in grey (`filter: grayscale(1)`, which also undoes Shiny's fade of a recalculating output): unlike fading with opacity, this keeps the AA text contrast of 4.5:1 for the still readable old document. The table of contents stays in colour, and the label shows in a bar sticky at the top of the document; the viewer gets the class `pubflow-pending` for end-to-end tests. The label is an output of the module (`output$pending`, a text output whose custom binding `pubflow.viewerPending` is the status bar), so the document is not rendered again. Not an observer with a custom message: an output is suspended while the viewer is hidden (an app with a viewer per tab computes only the visible label), goes out with the other outputs at the end of the flush, and is removed with the module's outputs by tools that destroy a module by its ids (an observer would outlive the module and keep what `pending()` closes over); Shiny also gives its last value to a viewer inserted later (`renderUI()`). The binding doesn't fade the bar while the label recalculates, and a failed label shows its error message as the label (Shiny's generic message with `shiny.sanitize.errors`), so a broken `pending` is not mistaken for "nothing pending". The bar is an always-present `role="status"` live region; no `aria-busy`, which would hide the still readable old document from screen readers. |
| D58 | **Missing parts are `pub_missing(message)` items**: a part that doesn't exist yet (e.g. an analysis not run) is neither content nor an error. The viewer shows the message as a neutral placeholder (`pubflow-missing`, not an error box); `pub_render()` refuses it like an error item, under the same switch (`problems = "show"` renders it as an italic paragraph and warns). `pub_problems(x)` finds error items and missing parts by default (told apart by class), so the short call is the check for what `pub_render()` refuses; `type = "error"` or `"missing"` picks one kind. One walker, not a second finder. Explicit only: layout steps don't create them for inputs that haven't run, since pipeflow runs a "new" step before its dependents and a skipped input already arrives as a failure (an error item). The message is plain text (escaped like error messages). |
| D60 | **Runs in workers send back a light clone**: an app that runs a pipeline in a worker (e.g. a `shiny::ExtendedTask`) returns `pipeflow::pip_clone(p, out = <layout steps>)`, a copy that keeps only the outputs of the named steps (pipeflow 0.5.0.9040; in the first app several MB per run against a few KB). The session reads it with the functions it uses on any pipeline: `pub_out()` for the documents, `pub_get_params()` for the params of the run (to tell that the current params differ, D57), the failed steps for notifications. No pubflow snapshot helper (`pub_run_snapshot()` was proposed in #20): it would run the pipeline (against D19) or duplicate the pipeline as a second structure, and the app code that is left is a few lines. The clone marks the steps that lost their output "outdated" (failed and locked steps keep theirs), so `pub_out()` refuses them and a run of the clone computes them again: nothing old or `NULL` reaches a document. Revision numbers that drop the results of replaced runs stay in the app (v05). |
| D61 | **Test helpers are a copyable file, not API**: `inst/testhelpers/helper-pubflow.R` holds the accessors apps wrote for themselves (table cells, labels, spanners, footnotes, body styles and decimals from the row roles of `pub_table_rows()`; section titles, child types, items and an "all locked" expectation for documents; `docx_xml()` for Word files). An app copies it into `tests/testthat/` (path from `system.file()`); it uses exported functions and reads the document nodes (`title`, `children`, and `type`, `meta` of an item), so a change of the node structure changes the file, and the tests here catch it. Not exported (lean API: the helpers only matter in tests, and a copy lets an app adapt them), and no further DOCX readers (REF fields, content controls, ...): those depend on what the app checks and stay with pubflow's DOCX tests. pubflow's own tests source the file (`helper-doc.R`) so that it cannot rot (#27). |

### Tables and numbers

| # | Decision |
|---|---|
| D4 | Tables are **huxtable** objects (per-cell formatting survives `rbind`/`cbind`/subsetting). pubflow builds and finishes them and adds a **native Word table writer** (no flextable). |
| D15 | Below the label row huxtable stores every value as text, so pubflow turns cells into display strings at **render time with one common formatter** used by every writer; huxtable's own number formatting never reaches an output. A table shows identical cell text in every format. Values within ~1e-15 of a decimal tie round as their 15-digit text. |
| D16 | Table numbers are rounded **half away from zero on the decimal value** (0.125 -> 0.13, 2.675 -> 2.68, -0.5 -> -1, a result of zero has no sign), as reports under USP rounding rules require. pubflow rounds the cell's text digit by digit (no fuzz factor); `round()`, `sprintf()` and `formatC()` round the binary value and differ. Step code gets the same rule from `pub_round()` and `pub_format_num()`. Number formats are digits or a `sprintf()` format with exactly one `%.nf`, `%.ne` or `%.ng` conversion. |
| D17 | Numeric columns without `digits` show 4 decimal places, integer columns 0; steps should set `digits` deliberately. |
| D18 | **huxtable's API for styling and combining**: pubflow builds and finishes tables (`pub_table()`) and adds only `pub_strikeout()`. Pattern: combine the data, build the table once; footnotes, widths, metadata and strikeout belong to the final table (huxtable's `[` and `cbind()` drop the pubflow attribute). No underline. |
| D51 | **Table themes carry a house style as data plus one hook**: `pub_table_theme()` has `border_color` and `border_width` (the borders are pubflow's own logic, booktabs or grid) and `style = function(ht, rows)`, called last in every `pub_table()` with the row roles (`header`, `spanner`, `body`, `footnote`); `...` takes any other huxtable property (e.g. `valign`). Header bold/alignment and other role-dependent looks go into `style`, not into more arguments. The hook runs again when a combined table is finished, so it sets properties instead of changing them relative to their value. No S3 generic: a theme is a value (set as the default with an option), and an app wraps `pub_table_theme()` to extend it. |
| D52 | **Row roles of a table are recorded by `pub_table()`** and exported as `pub_table_rows(ht)` (same list as the `style` hook gets): the footnote rows can't be told apart from body rows afterwards. A plain function, not a generic, as pubflow's tables are huxtables (D4); it can become a generic later without breaking calls. `pub_table()` stores the number of footnote rows, of all rows, the header rows and the footnote marker of each column in the attribute `pub_table_rows` (not in `pub_meta()`); the other roles follow from them. `[` and `cbind()` drop the attribute, `rbind()` and added rows change the number of rows (best effort: cells changed in place go unnoticed), so binding after the last `pub_table()` makes the roles unknown: `pub_table_rows()` fails and asks to finish the table with `pub_table()` again (D18) instead of returning wrong rows. A table finished again keeps its recorded footnote rows (and label markers); footnotes are given in one call, a second `footnotes` is an error. |
| D59 | **Footnotes on body cells go through `footnotes`**: besides the named vector (column -> note on the label) it takes a data.frame of `row` (body row, `NA`: the label), `col` and `text`; no second argument. Markers are superscript numbers in superscript parentheses (`(1)` as U+207D/U+207E around the digits) for labels and cells, so several notes in one cell (`(1)(2)`) and a note after a superscript in the text (`R²`) stay readable; the LaTeX header maps the parentheses and all digits to `\textsuperscript`. Notes are numbered in reading order (labels, also below a body row, then body cells row by row), equal texts share one number. Merges of `merge` are made first, and a note on a hidden cell goes to the cell that shows the merge (numbered by that place). A marked cell (label or body) holds its display text (rounded, or the `na` text) plus the markers: no number, so the formatter shows it as it is, while the cell keeps its number format (numeric columns stay right-aligned). So the marker is a cell property that survives binding and subsetting, and pubflow needs no record of cell notes (D52 records only the label markers). A later merge (finishing again) compares a marked cell by its display text, unmarked neighbours by value, and moves the markers of hidden cells to the shown cell; and `pub_strikeout()` leaves them outside the strikeout. Unicode markers need no Markdown escaping. |
| D53 | **Problems are found with `pub_problems(x)`**, for documents, sections and (nested) step outputs, so an app can check a report before rendering it. It returns the `pub_error` objects of `pub_out()` (failure objects converted), walks the structure by the types of `pub_type()` without building tables (other classes go through `as_pub_output()`, as in a document), and is what `pub_render()` uses to refuse error items. Since D58 it finds missing parts too (by default; `type` picks one kind) and is called `pub_problems()` (formerly `pub_error_items()`), like the report spec field `problems` (formerly `error_items`); no filter for other item types: no use yet. |
| D27 | **Column widths are automatic**: columns are sized by content and wrap to the page, using each engine's own layout (Word autofit, Typst `auto`, browsers). LaTeX has none, so pubflow computes widths from the cell texts like a browser and passes them to huxtable. `pub_table(widths = )` overrides, with the same meaning in every format: `"<n>cm"` is fixed, numbers are shares of the rest of the table width (columns without width count as one share), and the table spans the page width unless all columns are absolute. |
| D28 | **Tables break across pages in PDF**: every LaTeX/Typst table is a `breakable()` table (longtable) with repeated header rows. huxtable's default float doesn't break and silently lost rows. |
| D29 | **PDF typography**: table cells, captions and header/footer lines are written literally (pubflow escapes ligatures and shorthands itself); other text is written by pandoc and keeps the engines' typography. |

### Text and escaping

| # | Decision |
|---|---|
| D23 | **Raw HTML in Markdown text is escaped** in HTML output: texts carry user input (param values) into the viewer, and commonmark has no safe mode. Raw HTML nodes are found by commonmark's own parser. On purpose: `pub_raw(html = )`. |
| D26 | **Texts on the Pandoc path are CommonMark, escaped like the HTML**: read with pandoc's `commonmark` reader plus the extensions pubflow's own markup needs, not Pandoc Markdown (raw TeX would pass into LaTeX). Raw attributes, spans and divs are neutralised in text nodes; strings pubflow writes itself are escaped as literal text. Math in LaTeX output is checked first by pandoc's math parser (texmath): a formula it can't parse or one that defines macros is a `pubflow_render_error`, so only math commands reach TeX. |
| D44 | **Cross-references** `@fig:<id>` and `@tab:<id>` in texts refer to the figure or table with that metadata `id` (unique per document). They are **engine-native where the engine numbers captions**: a `REF` field in DOCX, `\hyperref` in LaTeX, `#ref` in Typst, a link in HTML, the number as text in Markdown. Problems (unknown id, wrong prefix, no caption, duplicates) are a `pubflow_render_error` in reports and a warning in the viewer. |
| D62 | **Section references** `@sec:<id>` refer to the section with `pub_section(id = )` (ids shared with tables and figures, unique per document) and show **its number only** ("3.5"), so the text supplies the word ("chapter @sec:x"). No spec label for sections: the viewer takes no report spec, so a label would read differently there than in the reports. Engine-native as D44: a `REF \w` field to a bookmark around the heading's text in DOCX (Word's paragraph number of the heading style), `\ref` to the heading's label in LaTeX, `#ref(supplement: none)` in Typst, a link to the section in HTML. Only sections with a number in every format are targets: numbered, below numbered parents, in the body, up to level 4 (Word, LaTeX and Typst write deeper headings as level-5 headings, so a level-5 section's number there depends on the deeper sections before it and would differ from HTML's); a reference to another section is a problem as in D44, naming why it has no number. The Typst reference ends with `;`, so a following `(`, `[` or `.` stays text. |
| D64 | **References in table footnotes**: the `footnotes` of `pub_table()` hold `@sec:`, `@fig:` and `@tab:` references with the rules of texts (D44, D62): same syntax, `\@x:y` and `a@x:y` stay text, same problems (error in reports, warning plus marker in `pub_html()`/viewer). **Footnote texts only**, never label or body cells, so an `@` in data never becomes a reference; captions and titles stay literal (#34). A reference is found by the escape and word-boundary rule alone (no Markdown parsing), in literal and in Markdown footnote cells (in these the writer's Markdown reader drops the backslash of `\@x:y`); struck-out footnotes (`pub_strikeout()` escapes the `@`) and the footnote lines of tables whose recorded row roles no longer fit (bound, subset, rows or a `huxtable::add_footnote()` added: their footnote rows are unknown, documented in `?pub_table`) keep their text; guessing footnote rows would let data become references. The table keeps the source text (numbering and sharing of equal footnotes, D59, work on it); each writer replaces the reference: a marker that holds the reference (id in hex, so it passes every writer's escaping) goes into the cell before the writer runs and is replaced in its output, engine-native as D44: `\hyperref` in LaTeX, `#ref(...);` in Typst, a `REF` field in its own runs with the cell's run properties in the Word table XML, a link in HTML, the number in md. Since the marker does not depend on the document, the cached table HTML (D25) stays valid; the references are resolved and checked on every render. |
| D45 | **Lists of figures and tables** are `pub_toc(what = "figures")` and `"tables"`, placed like a table of contents; the engines list their captions themselves (Word TOC field, `\listoffigures`, Typst `#outline`). HTML and Markdown leave them out. |
| D54 | **Data in Markdown is escaped with `pub_md_escape(x)`**, the escape pubflow uses for its own literal text (titles, captions, messages): every inline syntax of pubflow's dialect (CommonMark plus math, superscript, cross-references, attributes) and block starts at the beginning of a line get a backslash; whitespace runs become one space (one line per string; the caller joins lines). Not trimmed, so it can be pasted between words. `pub_strikeout()` uses the same inline escape, per line: CommonMark's set alone let `$...$` in a struck cell become math on the Pandoc path. No `escape =` in `pub_text()` (texts mix markup and data) and no LaTeX escape. |

### Figures and caching

| # | Decision |
|---|---|
| D22 | **Figure cache key** = hash of (stamp, `rlang::hash(<figure>)`, metadata, device settings). pubflow stamps a figure (step, partition key, run time) through pipeflow's output hook; a re-run of the creating step changes the key. `rlang::hash()` alone isn't safe (environments are hashed by address, and freed addresses are reused). |
| D24 | **The figure cache is capped** (`pub_cache(max_entries = 500)`, least recently used removed): a long Shiny session would otherwise keep adding files to the temp dir. |
| D25 | **The render cache also keeps the HTML of tables**, keyed by the hash of the stored huxtable and its font size: `huxtable::to_html()` took 6-9 ms per table, 811 of the 867 ms of a warm `pub_html()`. |
| D40 | **One figure default for all formats: PNG at 200 dpi**, so the viewer and every format share the cached figures. 200 dpi is sharp on 2x screens and in zoomed PDFs at ~20% more time and ~30% more size than 150 dpi. `figure = list(device = "pdf")` or `"svg"` still gives vector figures. |
| D43 | **Figures rendered in the step**: `pub_figure(x, render = TRUE)` renders to PNG bytes in the step that returns it. A ggplot holds environments, so a pipeline returned by a worker holds copies whose hash differs while the stamp stays; PNG bytes survive round trips, need no cache or stamp, hold nothing of a constructor's frame (D20) and are rendered where the step runs. Costs: size and device are fixed in the step and later steps can't modify the figure. |

### Reports

| # | Decision |
|---|---|
| D30 | **Render-time metadata**: `pub_render(meta = )` merges over `doc$meta` (its entries win), and `time` is the render time unless given. Author, render time and application version describe the act of rendering, so they stay outside the pipeline. `pub_markdown()` and `pub_html()` use `doc$meta` only and stay deterministic. |
| D31 | **Trace stamp**: `pub_trace_stamp(meta)` = `"<author> at <dd-Mon-YYYY HH:MM:SS UTC> (<app> v<version>)"`. An error without `author` (no guessing from `Sys.info()`); English month names whatever the locale. `{trace}` in header/footer lines expands to it. |
| D63 | **The current section and a plain title page in header and footer lines.** `{section}` in a line is the number and title of the current level-1 section (only the title of an unnumbered one; PDF only), written by each engine itself: an e-TeX mark class (`\marks` from `\sectionmark`, and from `\pubflowsectionmark`, written after an unnumbered heading, once a numbered section was there; shown with `\firstmarks`; LaTeX's own marks stay for preambles). Not LaTeX's mark classes (`\InsertMark`/`\FirstMark`): the output routine reads those from the page box, where they are lost on landscape pages (lscape rotates the page into a box) and, in TeX Live 2024 (Posit Connect), on pages broken by a longtable; TeX sets the primitive marks at the page break. Typst queries the headings. A page shows its first such section, else the last one before; pages before the first numbered section (front matter, table of contents) show nothing. Word leaves `{section}` out (#56): section-based headers aren't usual in Word documents, and its `STYLEREF "Heading 1"` field reads one style only (not the unnumbered headings; giving them that style takes a list with an invisible number, as Word shows "0" for `numId` 0 or an empty number) and looks ahead on the pages before the first match (front matter). `pub_report_spec(plain_first_page = TRUE)` drops header and footer on page 1 (LaTeX `\thispagestyle{empty}` after `\maketitle`, Typst per page, Word `w:titlePg`, keeping a first-page header of the reference) and keeps the page numbers. A spec field, not document content: it is layout like `page`, and a raw-LaTeX `\thispagestyle` has no Typst counterpart. |
| D32 | **Report spec** (`pub_report_spec()`): `NULL` means the format default; a field set for a format that can't use it is an error. `problems = c("refuse", "show")` ("show" writes error boxes and warns). There is no `table_theme`: documents hold finished huxtables, so the theme is chosen where tables are made. Front matter and table of contents are optional; an explicit `pub_page()` overrides a reference document's page. |
| D33 | **DOCX post-processors** edit the parts with **xml2, not officer** (officer took 10 s per report, put header text outside `w:t`, rewrote most parts and wrote local time with "Z"). Header and footer lines go to six bookmarks of the reference docx (`header_left` ... `footer_right`); a non-empty line without its bookmark is an error. **Tables and figures are locked natively by `pub_markdown()`** (content controls `w:sdt` with `sdtContentLocked`, no marker paragraphs); `lock = TRUE` locks every table and figure plus header and footer, otherwise only items with `pub_set_meta(locked = TRUE)`; nothing is locked by default. The locks guard against accidental edits only (Word lets users remove them), which suffices when the PDF is the deliverable; Word's document protection is not used. |
| D56 | **The document carries its front matter**: `pub_doc(front_matter = )` takes what the body takes and replaces the title block (HTML header) in the viewer, `pub_html()` and every format, with the rules of the spec's front matter (unnumbered sections, counted captions, spec TOC after it), so a front matter that should be previewed lives in one place. The spec's `front_matter` function stays for format-specific front matter and the render-time metadata; it replaces the document's (no implicit merge) and gets `doc`, so it can combine with `doc$front_matter`. `list()` drops the title block without a replacement. |

## 6. Glossary

- **Param**: value plus attributes. **Config**: ordered named list of params.
- **Output**: whatever a step returns. **Item**: an output placed in a document.
- **Document**: a `pub_doc` (sections and items; plain data). **Layout step**: a
  pipeline step returning a document, a section or a list of outputs.
- **Target**: pandoc output family (docx, latex, typst, md).
