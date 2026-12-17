# ======================================================================================
# Cross-references
# ======================================================================================

# -------
# Targets
# -------

describe(".ref_state()", {
    fig <- function(id, caption = "Fig") {
        .new_item("figure", pub_figure(recorded_plot(), caption = caption, id = id))
    }
    tab <- function(id, caption = "Tab") {
        .new_item("table", pub_set_meta(pub_table(data.frame(a = 1), caption), id = id))
    }

    it("collects tables and figures with an id from nested sections in order", {
        nodes <- list(
            tab("a"),
            pub_section("S", pub_section("T", fig("b", caption = NULL))),
            .new_item("text", pub_set_meta(pub_text("x"), id = "c"))
        )

        state <- .ref_state(NULL, nodes, list(table = "Table", figure = "Figure"))

        expect_named(state$targets, c("a", "b"))
        expect_identical(
            state$targets$b,
            list(type = "figure", numbered = FALSE, why = "has no caption", index = 2L)
        )
        expect_identical(state$problems, character())
    })

    it("collects sections with an id, numbered if they get a number", {
        sec <- function(id, ..., numbered = TRUE) {
            pub_section(id, ..., numbered = numbered, id = id, on_empty = "keep")
        }
        deep <- sec("l2", sec("l3", sec("l4", sec("l5", sec("l6")))))
        nodes <- list(
            sec("a", sec("b", tab("t"))),
            sec("u", sec("v"), numbered = FALSE),
            sec("l1", deep)
        )

        state <- .ref_state(list(sec("f")), nodes, list())

        numbered <- vapply(state$targets, `[[`, logical(1), "numbered")
        expect_identical(
            numbered,
            c(
                f = FALSE,
                a = TRUE,
                b = TRUE,
                t = TRUE,
                u = FALSE,
                v = FALSE,
                l1 = TRUE,
                l2 = TRUE,
                l3 = TRUE,
                l4 = TRUE,
                l5 = FALSE,
                l6 = FALSE
            )
        )
        expect_identical(state$targets$a$type, "section")
        why <- unlist(lapply(state$targets, `[[`, "why"))
        expect_identical(
            why[c("f", "u", "v", "l5", "l6")],
            c(
                f = "is in the front matter",
                u = "is unnumbered",
                v = "is in an unnumbered section",
                l5 = "is deeper than level 4",
                l6 = "is deeper than level 4"
            )
        )
        unnumbered <- .ref_state(NULL, nodes, list(), numbered = FALSE)
        expect_identical(
            unnumbered$targets$b$why,
            "is in a document without section numbers"
        )
    })

    it("reports an id shared by a section and a table", {
        nodes <- list(pub_section("S", tab("a"), id = "a"))

        state <- .ref_state(NULL, nodes, list())

        expect_identical(state$duplicated, "a")
    })

    it("has no targets and no problems for a document without ids", {
        for (nodes in list(list(), list(.new_item("text", pub_text("x"))))) {
            state <- .ref_state(NULL, nodes, list())

            expect_identical(state$targets, rlang::set_names(list(), character()))
            expect_identical(state$duplicated, character())
            expect_identical(state$problems, character())
        }
        expect_null(.ref_resolve("@sec:x", state))
        expect_identical(
            state$problems,
            "`@sec:x`: no section, table or figure has the id 'x'."
        )
    })

    it("reports duplicate ids and keeps them out of the targets", {
        nodes <- list(tab("a"), fig("a"), fig("b"))

        state <- .ref_state(NULL, nodes, list())

        expect_named(state$targets, "b")
        expect_identical(state$targets$b$index, 3L)
        expect_identical(state$duplicated, "a")
        expect_match(state$problems, "The id 'a' is used by 2 items")
    })

    it("gives anchors and labels only to captioned targets of the type", {
        state <- .ref_state(NULL, list(tab("a"), fig("b", caption = NULL)), list())
        ctx <- list(refs = state)

        expect_identical(.ref_anchor(state, list(id = "a"), "table")$index, 1L)
        expect_null(.ref_anchor(state, list(id = "a"), "figure"))
        expect_null(.ref_anchor(state, list(id = "b"), "figure"))
        expect_null(.ref_anchor(state, list(id = "x"), "table"))
        expect_null(.ref_anchor(NULL, list(id = "a"), "table"))
        expect_identical(.ref_label(ctx, list(id = "a"), "table"), "a")
        expect_null(.ref_label(ctx, list(), "table"))
    })

    it("records the numbers of targets only", {
        state <- .ref_state(NULL, list(tab("a")), list())

        .ref_number(state, list(id = "a"), "table", 3L)
        .ref_number(state, list(id = "x"), "table", 4L)
        .ref_number(state, list(), "table", 5L)

        expect_identical(state$numbers, c(a = "3"))
    })

    it("records a section number with its parts", {
        sec <- pub_section("S", id = "s", on_empty = "keep")
        state <- .ref_state(NULL, list(sec), list())

        .ref_number(state, sec, "section", c(3L, 5L))

        expect_identical(state$numbers, c(s = "3.5"))
    })
})


# ------------------
# References in text
# ------------------

describe(".protect_refs()", {
    protect <- function(text, context = NULL) {
        store <- .token_store()
        text <- .protect_refs(text, store, \(match) sprintf("<%s>", match), context)
        .restore_tokens(text, store)
    }

    it("finds references, without trailing punctuation", {
        expect_identical(
            protect("See @fig:a, @tab:b-2. (@fig:c_d) **@fig:e-**\n"),
            "See <@fig:a>, <@tab:b-2>. (<@fig:c_d>) **<@fig:e>-**\n"
        )
        expect_identical(
            protect("- item @fig:a\n\n> é @tab:b"),
            "- item <@fig:a>\n\n> é <@tab:b>"
        )
    })

    it("ignores escaped references, addresses and other prefixes", {
        text <- "\\@fig:a user@fig:b é@fig:c a_@fig:d @eq:e @fig: @fig:1a"
        expect_identical(protect(text), text)
        expect_identical(protect("\\\\@fig:a"), "\\\\<@fig:a>")
    })

    it("leaves links, autolinks and image descriptions alone", {
        text <- "[see @fig:a](https://e.org/@fig:a) <https://e.org/@fig:b>"
        expect_identical(protect(text), text)
        expect_identical(protect("![a @fig:a](i.png)"), "![a @fig:a](i.png)")
        # the label of a shortcut link must stay as it is to find its definition
        text <- "[@fig:a] and [@fig:a][]\n\n[@fig:a]: https://e.org"
        expect_identical(protect(text), text)
    })

    it("finds links and images by the definitions in the context", {
        text <- "![a @fig:a][i] @fig:b"

        expect_identical(protect(text), "![a <@fig:a>][i] <@fig:b>")
        expect_identical(
            protect(text, context = "x\n\n[i]: i.png"),
            "![a @fig:a][i] <@fig:b>"
        )
    })

    it("leaves the text alone without a converter", {
        expect_identical(.protect_refs("@fig:a", .token_store(), NULL), "@fig:a")
    })
})

describe("references in texts", {
    state <- .ref_state(
        NULL,
        list(
            .new_item("figure", pub_figure(recorded_plot(), caption = "F", id = "f")),
            .new_item("table", pub_set_meta(pub_table(data.frame(a = 1)), id = "t"))
        ),
        list(table = "Table", figure = "Figure")
    )

    it("record a problem for each reference that doesn't resolve", {
        state$problems <- character()

        expect_identical(.ref_resolve("@fig:f", state), list(id = "f", type = "figure"))
        expect_null(.ref_resolve("@fig:x", state))
        expect_null(.ref_resolve("@tab:f", state))
        expect_null(.ref_resolve("@tab:t", state))

        expect_identical(
            state$problems,
            c(
                "`@fig:x`: no section, table or figure has the id 'x'.",
                "`@tab:f`: 'f' is a figure.",
                "`@tab:t`: the table 't' has no caption, so it has no number."
            )
        )
    })

    it("resolve to numbered sections with the prefix sec", {
        sections <- .ref_state(
            NULL,
            list(
                pub_section("S", id = "s", on_empty = "keep"),
                pub_section("U", id = "u", numbered = FALSE, on_empty = "keep"),
                .new_item(
                    "table",
                    pub_set_meta(pub_table(data.frame(a = 1), "T"), id = "t")
                )
            ),
            list()
        )

        expect_identical(
            .ref_resolve("@sec:s", sections),
            list(id = "s", type = "section")
        )
        expect_null(.ref_resolve("@sec:u", sections))
        expect_null(.ref_resolve("@sec:t", sections))
        expect_null(.ref_resolve("@fig:s", sections))
        expect_identical(
            sections$problems,
            c(
                "`@sec:u`: the section 'u' is unnumbered, so it has no number.",
                "`@sec:t`: 't' is a table.",
                "`@fig:s`: 's' is a section."
            )
        )
        expect_identical(
            .ref_converter(sections, "latex")("@sec:s"),
            "`\\hyperref[s]{\\ref*{s}}`{=latex}"
        )
        expect_identical(
            .ref_converter(sections, "typst")("@sec:s"),
            "`#ref(<s>, supplement: none);`{=typst}"
        )
        expect_identical(.ref_converter(sections, "md")("@sec:s"), .ref_marker("s"))
    })

    it("become engine references in LaTeX and Typst, markers elsewhere", {
        expect_identical(
            .ref_converter(state, "latex")("@fig:f"),
            "`\\hyperref[f]{\\figurename~\\ref*{f}}`{=latex}"
        )
        expect_identical(
            .ref_converter(state, "typst")("@fig:f"),
            "`#ref(<f>);`{=typst}"
        )
        for (target in c("html", "docx", "md")) {
            expect_identical(.ref_converter(state, target)("@fig:f"), .ref_marker("f"))
        }
    })

    it("stay marked text if they don't resolve", {
        expect_identical(
            .ref_converter(state, "html")("@fig:x"),
            "<span class=\"pubflow-ref-unresolved\">@fig:x</span>"
        )
        expect_identical(.ref_converter(state, "docx")("@fig:x"), "\\@fig:x")
    })

    it("are found with the link definitions of the whole text", {
        text <- "![a @fig:f][i]\n\n```\ncode\n```\n\n[i]: i.png"
        html <- .markdown_html(text, ref = \(m) "REF")$html
        md <- .markdown_pandoc(text, "docx", ref = \(m) "REF")

        expect_match(html, "alt=\"a @fig:f\"", fixed = TRUE)
        expect_match(md, "![a @fig:f][i]", fixed = TRUE)
    })

    it("are left alone in code, math and placeholders and without a converter", {
        convert <- function(m) "REF"
        html <- .markdown_html(
            "@fig:f `@fig:f` $@fig:f$ [@fig:f]{.placeholder}",
            ref = convert
        )$html
        md <- .markdown_pandoc("@fig:f `@fig:f` $@fig:f$", "docx", ref = convert)

        expect_match(html, "<p>REF <code>@fig:f</code> ", fixed = TRUE)
        expect_match(html, "\\(@fig:f\\)", fixed = TRUE)
        expect_match(html, "placeholder\">@fig:f</span>", fixed = TRUE)
        expect_identical(md, "REF `@fig:f` $@fig:f$")
        expect_identical(.markdown_pandoc("@fig:f", "docx"), "@fig:f")
    })
})


# --------------------
# References in tables
# --------------------

describe(".mark_table_refs()", {
    ht <- pub_table(
        data.frame(a = c("@sec:s", "x"), b = 1:2),
        labels = c(b = "@sec:s"),
        footnotes = data.frame(
            row = c(NA, 1L, 2L),
            col = c("a", "a", "b"),
            text = c(
                "See @sec:s, @tab:my_t-2 and @fig:f.",
                "\\@sec:s a@sec:s user@fig:f @eq:e",
                "See @sec:s, @tab:my_t-2 and @fig:f."
            )
        )
    )
    angle <- function(match) sprintf("<%s>", match)
    cells <- function(x) unname(unlist(lapply(seq_len(ncol(x)), \(j) x[[j]])))

    it("replaces the references in footnotes by markers that survive escaping", {
        marked <- .mark_table_refs(.display_huxtable(ht), ht)
        rows <- pub_table_rows(ht)$footnote

        expect_false(any(grepl("@sec:s, ", marked[[1L]][rows], fixed = TRUE)))
        for (escape in list(.latex_text, .typst_text, .xml_text, .escape_inline)) {
            text <- .insert_table_refs(escape(marked[[1L]][rows[[1L]]]), angle)
            expect_match(text, "<@sec:s>", fixed = TRUE)
            expect_match(text, "<@tab:my_t-2>", fixed = TRUE)
            expect_match(text, "<@fig:f>", fixed = TRUE)
        }
    })

    it("leaves labels, body cells and escaped or attached references alone", {
        marked <- .mark_table_refs(.display_huxtable(ht), ht)
        rows <- pub_table_rows(ht)$footnote

        expect_identical(
            cells(marked[-rows, ]),
            cells(.display_huxtable(ht)[-rows, ])
        )
        expect_identical(
            marked[[1L]][rows[[2L]]],
            "⁽²⁾ @sec:s a@sec:s user@fig:f @eq:e"
        )
    })

    it("leaves struck-out footnotes and those of bound or subset tables alone", {
        row <- pub_table_rows(ht)$footnote[[1L]]
        struck <- pub_strikeout(ht, row, 1L)
        bound <- rbind(ht, ht)

        expect_identical(.mark_table_refs(struck)[[1L]][row], struck[[1L]][row])
        expect_identical(.mark_table_refs(bound)[[1L]], bound[[1L]])
    })

    it("marks references in Markdown footnotes, keeping escaped ones as they are", {
        rows <- pub_table_rows(ht)$footnote
        md <- huxtable::set_markdown(ht, rows, 1L, TRUE)
        md[[1L]][rows[[2L]]] <- "*See* @sec:s, not \\@sec:s."
        marked <- .insert_table_refs(.mark_table_refs(md)[[1L]][rows], angle)

        expect_match(marked[[1L]], "<@sec:s>, <@tab:my_t-2> and <@fig:f>", fixed = TRUE)
        expect_identical(marked[[2L]], "*See* <@sec:s>, not \\@sec:s.")
    })

    it("finds a reference at the start of a line", {
        notes <- pub_table(data.frame(a = 1), footnotes = c(a = "See\n@sec:s."))
        row <- pub_table_rows(notes)$footnote
        marked <- .mark_table_refs(.display_huxtable(notes), notes)

        expect_match(
            .insert_table_refs(marked[[1L]][row], angle),
            "See\n<@sec:s>.",
            fixed = TRUE
        )
    })

    it("marks the cell texts of a matrix by the footnote rows of the table", {
        text <- .format_cells(ht)
        marked <- .mark_table_refs(text, ht)

        expect_identical(dim(marked), dim(text))
        expect_identical(
            .insert_table_refs(marked, angle)[[pub_table_rows(ht)$footnote[[1L]], 1L]],
            "⁽¹⁾ See <@sec:s>, <@tab:my_t-2> and <@fig:f>."
        )
    })
})

describe(".ref_converter() for tables", {
    state <- .ref_state(
        NULL,
        list(
            pub_section("S", id = "s", on_empty = "keep"),
            .new_item("figure", pub_figure(recorded_plot(), caption = "F", id = "f"))
        ),
        list(table = "Table", figure = "Figure")
    )

    it("gives raw engine references in LaTeX and Typst", {
        expect_identical(
            .ref_converter(state, "latex", table = TRUE)("@fig:f"),
            "\\hyperref[f]{\\figurename~\\ref*{f}}"
        )
        expect_identical(
            .ref_converter(state, "typst", table = TRUE)("@sec:s"),
            "#ref(<s>, supplement: none);"
        )
        for (target in c("html", "md")) {
            convert <- .ref_converter(state, target, table = TRUE)
            expect_identical(convert("@fig:f"), .ref_marker("f"))
        }
    })

    it("gives a REF field with a marker as result in DOCX", {
        field <- .ref_converter(state, "docx", table = TRUE)("@sec:s")

        expect_match(field, "^</w:t></w:r><w:r><w:fldChar w:fldCharType=\"begin\"/>")
        expect_match(
            field,
            " REF _Ref_pubflow_1 \\w \\h \\* MERGEFORMAT ",
            fixed = TRUE
        )
        expect_match(field, .ref_marker("s", "wref"), fixed = TRUE)
        # the walk gives the number, which becomes the field's result as plain text
        state$numbers[["s"]] <- "1"
        expect_identical(
            .insert_refs(field, state, "docx"),
            gsub(.ref_marker("s", "wref"), "1", field, fixed = TRUE)
        )
    })

    it("escapes an unresolved reference as text of the writer", {
        expect_identical(
            .ref_converter(state, "latex", table = TRUE)("@tab:no_t"),
            "@tab:no\\_t"
        )
        expect_identical(
            .ref_converter(state, "typst", table = TRUE)("@tab:x"),
            "\\@tab:x"
        )
        expect_identical(
            .ref_converter(state, "docx", table = TRUE)("@tab:x"),
            "@tab:x"
        )
        expect_identical(
            .ref_converter(state, "md", table = TRUE)("@tab:x"),
            "\\@tab:x"
        )
        expect_length(state$problems, 4L)
    })
})


# -------
# Writers
# -------

describe(".insert_refs()", {
    state <- .ref_state(
        NULL,
        list(
            .new_item(
                "table",
                pub_set_meta(pub_table(data.frame(a = 1), "T"), id = "t")
            ),
            .new_item("figure", pub_figure(recorded_plot(), caption = "F", id = "f"))
        ),
        list(table = "Tab.", figure = "Fig.")
    )
    .ref_number(state, list(id = "t"), "table", 2L)
    .ref_number(state, list(id = "f"), "figure", 1L)
    text <- paste("See", .ref_marker("f"), "and", .ref_marker("t"), .ref_marker("f"))

    it("links the numbers to the items' element ids in HTML", {
        expect_identical(
            .insert_refs(text, state, "html", "p"),
            paste(
                "See <a class=\"pubflow-ref\" href=\"#p-figure-f\">Fig. 1</a> and",
                "<a class=\"pubflow-ref\" href=\"#p-table-t\">Tab. 2</a>",
                "<a class=\"pubflow-ref\" href=\"#p-figure-f\">Fig. 1</a>"
            )
        )
    })

    it("writes REF fields to the bookmarks in DOCX", {
        docx <- .insert_refs(text, state, "docx")

        expect_match(
            docx,
            paste0(
                "> REF _Ref_pubflow_1 \\h \\* MERGEFORMAT </w:instrText></w:r><w:r>",
                "<w:fldChar w:fldCharType=\"separate\"/></w:r>`{=openxml}Tab. 2`<w:r>",
                "<w:fldChar w:fldCharType=\"end\"/></w:r>`{=openxml}"
            ),
            fixed = TRUE
        )
        expect_length(gregexpr("REF _Ref_pubflow_2 ", docx, fixed = TRUE)[[1L]], 2L)
    })

    it("writes the numbers as text in md", {
        expect_identical(
            .insert_refs(text, state, "md"),
            "See Fig. 1 and Tab. 2 Fig. 1"
        )
    })
})

describe(".insert_refs() of sections", {
    sec <- pub_section("S", id = "s", on_empty = "keep")
    state <- .ref_state(NULL, list(sec), list(table = "Tab.", figure = "Fig."))
    .ref_number(state, sec, "section", c(3L, 5L))
    text <- paste("chapter", .ref_marker("s"))

    it("shows the number only, linked to the section in HTML", {
        expect_identical(
            .insert_refs(text, state, "html", "p"),
            "chapter <a class=\"pubflow-ref\" href=\"#p-section-s\">3.5</a>"
        )
        expect_identical(.insert_refs(text, state, "md"), "chapter 3.5")
    })

    it("writes a REF field with the paragraph number in DOCX", {
        expect_match(
            .insert_refs(text, state, "docx"),
            paste0(
                "> REF _Ref_pubflow_1 \\w \\h \\* MERGEFORMAT </w:instrText></w:r>",
                "<w:r>",
                "<w:fldChar w:fldCharType=\"separate\"/></w:r>`{=openxml}3.5`<w:r>"
            ),
            fixed = TRUE
        )
    })
})

describe(".ref_bookmarked()", {
    it("puts a bookmark around the content of a target only", {
        expect_identical(.ref_bookmarked(NULL, "Table 1"), "Table 1")
        expect_identical(
            .ref_bookmarked(list(index = 3L), "Table 1"),
            paste0(
                "`<w:bookmarkStart w:id=\"90003\" ",
                "w:name=\"_Ref_pubflow_3\"/>`{=openxml}",
                "Table 1`<w:bookmarkEnd w:id=\"90003\"/>`{=openxml}"
            )
        )
    })
})

describe(".ref_signal()", {
    state <- new.env()
    state$problems <- c("`@fig:x`: one.", "`@fig:x`: one.", "two")

    it("is an error listing every problem once in reports", {
        err <- expect_error(
            .ref_signal(state, "error", "docx"),
            class = "pubflow_render_error"
        )

        expect_identical(err$format, "docx")
        expect_identical(err$problems, c("`@fig:x`: one.", "two"))
        expect_snapshot(cat(conditionMessage(err)))
    })

    it("is a warning otherwise", {
        cnd <- expect_warning(
            .ref_signal(state, "warn", "html"),
            "x `@fig:x`: one.\n.*two",
            class = "pubflow_render_warning"
        )
        expect_identical(cnd$problems, c("`@fig:x`: one.", "two"))
        state$problems <- character()
        expect_no_condition(.ref_signal(state, "error", "docx"))
    })
})


# ---------
# Scenarios
# ---------

describe("cross-references in documents", {
    doc <- pub_doc(
        pub_section(
            "A",
            pub_text("See @fig:trend and @tab:slopes."),
            pub_figure(recorded_plot(), caption = "Other", width = 2, height = 2),
            pub_set_meta(
                pub_table(data.frame(a = 1:2), caption = "Slopes"),
                id = "slopes"
            ),
            pub_figure(
                recorded_plot(),
                caption = "Trend",
                id = "trend",
                width = 2,
                height = 2
            )
        )
    )
    front <- function(doc, format) {
        list(pub_section("Front", pub_table(data.frame(f = 1), "F")))
    }
    bad <- pub_doc(
        pub_text("@fig:nope"),
        pub_figure(recorded_plot(), id = "x", width = 2, height = 2)
    )

    it("number forward references in HTML, counting the front matter", {
        spec <- pub_report_spec("html", front_matter = front, toc = FALSE)
        html <- as.character(.standalone_html(
            doc,
            .render_settings(spec, "html"),
            NULL,
            .front_nodes(.render_settings(spec, "html"), doc)
        ))

        expect_match(html, "href=\"#pubflow-figure-trend\">Figure 2</a>", fixed = TRUE)
        expect_match(html, "href=\"#pubflow-table-slopes\">Table 2</a>", fixed = TRUE)
        expect_match(
            html,
            "pubflow-figure\" id=\"pubflow-figure-trend\">",
            fixed = TRUE
        )
    })

    it("are found after CR and CRLF line endings", {
        doc <- pub_doc(
            pub_figure(recorded_plot(), caption = "Trend", id = "trend"),
            pub_text("intro\rSee @fig:trend.\r\nAgain @fig:trend.")
        )

        html <- as.character(pub_html(doc, math = "none"))

        expect_length(gregexpr(">Figure 1</a>", html, fixed = TRUE)[[1L]], 2L)
    })

    it("link to the item of the viewer's prefix, not to a text with the id", {
        doc <- pub_doc(
            pub_set_meta(pub_text("Trend"), id = "trend"),
            pub_figure(recorded_plot(), caption = "Trend", id = "trend"),
            pub_text("See @fig:trend.")
        )

        html <- as.character(.html_doc(
            .check_doc(doc),
            NULL,
            toc = FALSE,
            math = "none",
            figure = list(device = "png", res = 72),
            prefix = "v1-doc"
        ))

        expect_match(html, "pubflow-text\" id=\"v1-doc-text-trend\">", fixed = TRUE)
        expect_match(html, "id=\"v1-doc-figure-trend\">", fixed = TRUE)
        expect_match(html, "href=\"#v1-doc-figure-trend\">Figure 1</a>", fixed = TRUE)
    })

    it("are marked with a warning by pub_html(), an error in reports", {
        expect_warning(
            html <- as.character(pub_html(bad)),
            "no section, table or figure has the id 'nope'",
            class = "pubflow_render_warning"
        )
        expect_match(html, "<span class=\"pubflow-ref-unresolved\">@fig:nope</span>")
        expect_error(
            pub_render(bad, "html", file = withr::local_tempfile(fileext = ".html")),
            "no section, table or figure has the id 'nope'",
            class = "pubflow_render_error"
        )
        dir <- withr::local_tempdir()
        for (target in c("docx", "latex", "typst", "md")) {
            expect_error(
                pub_markdown(bad, target, file.path(dir, "files")),
                class = "pubflow_render_error"
            )
        }
    })

    it("number with the report spec's labels in Markdown", {
        spec <- pub_report_spec("md", labels = list(figure = "Fig."))

        md <- pub_markdown(doc, "md", withr::local_tempdir(), spec = spec)

        expect_match(md, "See Fig. 2 and Table 1.", fixed = TRUE)
    })

    it("point at a bookmark around the caption number in DOCX", {
        skip_if_no_pandoc()

        path <- pub_render(doc, "docx", file = withr::local_tempfile(fileext = ".docx"))
        xml <- docx_xml(path)
        ns <- xml2::xml_ns(xml)

        refs <- docx_ref_fields(xml)
        expect_identical(
            refs$instr,
            paste0(" REF _Ref_pubflow_", 2:1, " \\h \\* MERGEFORMAT ")
        )
        expect_identical(refs$result, c("Figure 2", "Table 1"))
        mark <- xml2::xml_find_all(
            xml,
            "//w:bookmarkStart[starts-with(@w:name, '_Ref')]",
            ns
        )
        expect_identical(
            xml2::xml_attr(mark, "w:name", ns),
            c("_Ref_pubflow_1", "_Ref_pubflow_2")
        )
        # the bookmark holds the label and the SEQ field
        caption <- xml2::xml_parent(mark[[2L]])
        expect_identical(xml2::xml_text(caption), "Figure 2: Trend")
        inside <- xml2::xml_find_all(
            caption,
            "w:bookmarkStart/following-sibling::*[following-sibling::w:bookmarkEnd]",
            ns
        )
        expect_identical(paste(xml2::xml_text(inside), collapse = ""), "Figure 2")
    })

    pdf_text <- function(path) {
        gsub("\\s+", " ", paste(pdftools::pdf_text(path), collapse = " "))
    }

    it("take the formatting of the text around them in DOCX", {
        skip_if_no_pandoc()
        doc <- pub_doc(
            pub_figure(recorded_plot(), caption = "Trend", id = "trend"),
            pub_text("**See @fig:trend.** Plain @fig:trend.")
        )

        path <- pub_render(doc, "docx", file = withr::local_tempfile(fileext = ".docx"))

        refs <- docx_ref_fields(docx_xml(path))
        expect_identical(refs$result, c("Figure 1", "Figure 1"))
        expect_identical(refs$bold, c(TRUE, FALSE))
    })

    it("are resolved by LaTeX", {
        skip_if_not_installed("pdftools")
        skip_if_no_pdf_engine("xelatex")

        path <- pub_render(doc, "pdf", file = withr::local_tempfile(fileext = ".pdf"))

        expect_match(pdf_text(path), "See Figure 2 and Table 1.", fixed = TRUE)
    })

    it("are resolved by Typst", {
        skip_if_not_installed("pdftools")
        skip_if_no_pdf_engine("typst")

        path <- pub_render(
            doc,
            "pdf",
            file = withr::local_tempfile(fileext = ".pdf"),
            pdf_engine = "typst"
        )

        expect_match(pdf_text(path), "See Figure 2 and Table 1.", fixed = TRUE)
    })
})

describe("section references in documents", {
    doc <- pub_doc(
        pub_section(
            "Intro",
            pub_text("See chapter @sec:dev and @fig:trend. Also @sec:dev[1].")
        ),
        pub_section(
            "Study",
            pub_section("Data", pub_text("Data")),
            pub_section(
                "Methods",
                pub_text("None"),
                pub_figure(
                    recorded_plot(),
                    caption = "Trend",
                    id = "trend",
                    width = 2,
                    height = 2
                ),
                id = "dev"
            )
        ),
        pub_section("Annex", pub_text("x"), numbered = FALSE, id = "annex")
    )

    pdf_text <- function(path) {
        gsub("\\s+", " ", paste(pdftools::pdf_text(path), collapse = " "))
    }

    it("link forward to the section's element in HTML", {
        html <- as.character(pub_html(doc, math = "none", toc = FALSE))

        expect_match(html, "href=\"#pubflow-section-dev\">2.2</a>", fixed = TRUE)
        expect_match(
            html,
            "pubflow-level-2\" id=\"pubflow-section-dev\">",
            fixed = TRUE
        )
    })

    it("give the section's element id to the table of contents", {
        html <- as.character(pub_html(doc, math = "none", toc = TRUE))

        expect_match(html, "href=\"#pubflow-section-dev\"><span", fixed = TRUE)
    })

    it("can't reach sections of the front matter, whose ids count as duplicates", {
        front <- function(doc, format) {
            list(pub_section("Cover", pub_text("x"), id = "cover"))
        }
        bad <- pub_doc(pub_text("@sec:cover"))
        dup <- pub_doc(pub_section("Cover", pub_text("@sec:cover"), id = "cover"))
        dir <- withr::local_tempdir()

        expect_error(
            pub_markdown(
                bad,
                "md",
                dir,
                spec = pub_report_spec("md", front_matter = front)
            ),
            "the section 'cover' is in the front matter",
            class = "pubflow_render_error"
        )
        expect_error(
            pub_markdown(
                dup,
                "md",
                dir,
                spec = pub_report_spec("md", front_matter = front)
            ),
            "the id 'cover' is not unique",
            class = "pubflow_render_error"
        )
    })

    it("show the number in Markdown and shift with the sections", {
        md <- pub_markdown(doc, "md", withr::local_tempdir())
        expect_match(md, "See chapter 2.2 and Figure 1.", fixed = TRUE)

        doc$children <- c(list(pub_section("New", pub_text("x"))), doc$children)
        md <- pub_markdown(doc, "md", withr::local_tempdir())
        expect_match(md, "See chapter 3.2 and Figure 1.", fixed = TRUE)
    })

    it("are errors for unnumbered sections and without section numbers", {
        bad <- pub_doc(pub_text("@sec:annex"), doc$children[[3L]])
        dir <- withr::local_tempdir()

        expect_error(
            pub_markdown(bad, "md", dir),
            "the section 'annex' is unnumbered, so",
            class = "pubflow_render_error"
        )
        expect_error(
            pub_markdown(
                doc,
                "md",
                dir,
                spec = pub_report_spec("md", number_sections = FALSE)
            ),
            "the section 'dev' is in a document without section numbers",
            class = "pubflow_render_error"
        )
        skip_if_no_pandoc()
        expect_error(
            pub_render(
                doc,
                "docx",
                file = withr::local_tempfile(fileext = ".docx"),
                spec = pub_report_spec("docx", number_sections = FALSE)
            ),
            "the section 'dev' is in a document without section numbers",
            class = "pubflow_render_error"
        )
    })

    it("point at a bookmark around the heading's text in DOCX", {
        skip_if_no_pandoc()

        path <- pub_render(doc, "docx", file = withr::local_tempfile(fileext = ".docx"))
        xml <- docx_xml(path)
        ns <- xml2::xml_ns(xml)

        refs <- docx_ref_fields(xml)
        expect_identical(
            refs$instr,
            c(
                " REF _Ref_pubflow_1 \\w \\h \\* MERGEFORMAT ",
                " REF _Ref_pubflow_2 \\h \\* MERGEFORMAT ",
                " REF _Ref_pubflow_1 \\w \\h \\* MERGEFORMAT "
            )
        )
        expect_identical(refs$result, c("2.2", "Figure 1", "2.2"))
        mark <- xml2::xml_find_first(
            xml,
            "//w:bookmarkStart[@w:name = '_Ref_pubflow_1']",
            ns
        )
        heading <- xml2::xml_parent(mark)
        expect_identical(xml2::xml_text(heading), "Methods")
        expect_identical(
            xml2::xml_attr(
                xml2::xml_find_first(heading, "w:pPr/w:pStyle", ns),
                "w:val",
                ns
            ),
            "Heading2"
        )
    })

    it("are resolved by LaTeX", {
        skip_if_not_installed("pdftools")
        skip_if_no_pdf_engine("xelatex")

        path <- pub_render(doc, "pdf", file = withr::local_tempfile(fileext = ".pdf"))

        expect_match(pdf_text(path), "See chapter 2.2 and Figure 1.", fixed = TRUE)
    })

    it("are resolved by Typst", {
        skip_if_not_installed("pdftools")
        skip_if_no_pdf_engine("typst")

        path <- pub_render(
            doc,
            "pdf",
            file = withr::local_tempfile(fileext = ".pdf"),
            pdf_engine = "typst"
        )

        expect_match(pdf_text(path), "See chapter 2.2 and Figure 1.", fixed = TRUE)
        expect_match(pdf_text(path), "Also 2.2[1].", fixed = TRUE)
    })
})

describe("references in table footnotes", {
    resolved <- "See chapter 2.2, Table 2 and Figure 1."
    results <- function(note = "See chapter @sec:dev, @tab:other and @fig:trend.") {
        pub_table(
            data.frame(a = 1:2, b = c("x", "@sec:dev")),
            caption = "Results",
            footnotes = c(a = note, b = "Not \\@sec:dev nor a@sec:dev.")
        )
    }
    make_doc <- function(table = results()) {
        pub_doc(
            pub_section("Intro", pub_text("Intro"), table),
            pub_section(
                "Study",
                pub_section("Data", pub_text("Data")),
                pub_section(
                    "Deviations",
                    pub_set_meta(pub_table(data.frame(z = 1), "Other"), id = "other"),
                    pub_figure(
                        recorded_plot(),
                        caption = "Trend",
                        id = "trend",
                        width = 2,
                        height = 2
                    ),
                    id = "dev"
                )
            ),
            pub_section("Annex", pub_text("x"), numbered = FALSE, id = "annex")
        )
    }
    doc <- make_doc()
    pdf_text <- function(path) {
        gsub("\\s+", " ", paste(pdftools::pdf_text(path), collapse = " "))
    }

    it("link forward to their targets in HTML, also from cached table HTML", {
        cache <- pub_cache()
        links <- paste0(
            "See chapter <a class=\"pubflow-ref\" href=\"#pubflow-section-dev\">",
            "2.2</a>, <a class=\"pubflow-ref\" href=\"#pubflow-table-other\">",
            "Table 2</a> and <a class=\"pubflow-ref\" href=\"#pubflow-figure-trend\">",
            "Figure 1</a>."
        )

        first <- as.character(pub_html(doc, cache = cache, math = "none"))
        second <- as.character(pub_html(doc, cache = cache, math = "none"))

        expect_match(first, links, fixed = TRUE)
        expect_identical(second, first)
        expect_match(first, "Not @sec:dev nor a@sec:dev.", fixed = TRUE)
        expect_match(first, "<td[^>]*>@sec:dev</td>")
        # the same table in a document without the target: a problem on every render
        alone <- pub_doc(results())
        for (i in 1:2) {
            expect_warning(
                html <- as.character(pub_html(alone, cache = cache, math = "none")),
                "`@sec:dev`: no section, table or figure has the id 'dev'.",
                fixed = TRUE
            )
            expect_match(
                html,
                "<span class=\"pubflow-ref-unresolved\">@sec:dev</span>",
                fixed = TRUE
            )
        }
    })

    it("show the numbers in Markdown and shift with the sections", {
        md <- pub_markdown(doc, "md", withr::local_tempdir())
        expect_match(md, paste("⁽¹⁾", resolved), fixed = TRUE)
        expect_match(md, "Not \\@sec:dev nor a\\@sec:dev.", fixed = TRUE)

        doc$children <- c(list(pub_section("New", pub_text("x"))), doc$children)
        md <- pub_markdown(doc, "md", withr::local_tempdir())
        expect_match(md, "See chapter 3.2, Table 2 and Figure 1.", fixed = TRUE)
    })

    it("are errors in reports and marked with a warning by pub_html()", {
        bad <- make_doc(results("@sec:nope, @fig:dev and @sec:annex."))
        problems <- c(
            "no section, table or figure has the id 'nope'",
            "'dev' is a section",
            "the section 'annex' is unnumbered"
        )

        cnd <- expect_error(
            pub_markdown(bad, "md", withr::local_tempdir()),
            class = "pubflow_render_error"
        )
        for (problem in problems) {
            expect_match(conditionMessage(cnd), problem, fixed = TRUE)
        }
        expect_warning(
            html <- as.character(pub_html(bad, math = "none")),
            "'dev' is a section",
            class = "pubflow_render_warning"
        )
        expect_match(
            html,
            "<span class=\"pubflow-ref-unresolved\">@fig:dev</span>",
            fixed = TRUE
        )
    })

    it("are REF fields with the cell's formatting in DOCX", {
        skip_if_no_pandoc()
        table <- results()
        table <- huxtable::set_bold(table, pub_table_rows(table)$footnote[[1L]], 1L)

        path <- pub_render(
            make_doc(table),
            "docx",
            file = withr::local_tempfile(fileext = ".docx")
        )
        xml <- docx_xml(path)

        expect_identical(docx_bad_parts(path), character())
        refs <- docx_ref_fields(xml)
        expect_identical(
            refs$instr,
            c(
                " REF _Ref_pubflow_1 \\w \\h \\* MERGEFORMAT ",
                " REF _Ref_pubflow_2 \\h \\* MERGEFORMAT ",
                " REF _Ref_pubflow_3 \\h \\* MERGEFORMAT "
            )
        )
        expect_identical(refs$result, c("2.2", "Table 2", "Figure 1"))
        expect_identical(refs$bold, rep(TRUE, 3L))
        ns <- xml2::xml_ns(xml)
        cell <- xml2::xml_find_first(xml, "//w:tc[contains(., 'See chapter')]", ns)
        text <- xml2::xml_text(xml2::xml_find_all(cell, ".//w:t", ns))
        expect_identical(paste(text, collapse = ""), paste("⁽¹⁾", resolved))
    })

    it("are resolved in Markdown footnotes", {
        table <- results("**See** chapter @sec:dev, not \\@sec:dev.")
        table <- huxtable::set_markdown(table, pub_table_rows(table)$footnote, 1L, TRUE)
        doc <- make_doc(table)

        html <- as.character(pub_html(doc, math = "none"))
        md <- pub_markdown(doc, "md", withr::local_tempdir())

        expect_match(
            html,
            paste0(
                "<strong>See</strong> chapter <a class=\"pubflow-ref\" ",
                "href=\"#pubflow-section-dev\">2.2</a>, not @sec:dev."
            ),
            fixed = TRUE
        )
        expect_match(md, "**See** chapter 2.2, not \\@sec:dev.", fixed = TRUE)
        skip_if_no_pandoc()
        path <- pub_render(doc, "docx", file = withr::local_tempfile(fileext = ".docx"))
        expect_identical(docx_bad_parts(path), character())
        expect_identical(docx_ref_fields(docx_xml(path))$result, "2.2")
    })

    it("are resolved by LaTeX", {
        skip_if_not_installed("pdftools")
        skip_if_no_pdf_engine("xelatex")

        path <- pub_render(doc, "pdf", file = withr::local_tempfile(fileext = ".pdf"))

        expect_match(pdf_text(path), resolved, fixed = TRUE)
        expect_match(pdf_text(path), "Not @sec:dev nor a@sec:dev.", fixed = TRUE)
    })

    it("are resolved by Typst", {
        skip_if_not_installed("pdftools")
        skip_if_no_pdf_engine("typst")

        path <- pub_render(
            doc,
            "pdf",
            file = withr::local_tempfile(fileext = ".pdf"),
            pdf_engine = "typst"
        )

        expect_match(pdf_text(path), resolved, fixed = TRUE)
        expect_match(pdf_text(path), "Not @sec:dev nor a@sec:dev.", fixed = TRUE)
    })
})
