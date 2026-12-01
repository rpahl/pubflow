# Cross-references in texts (D44, D62): `@fig:<id>` and `@tab:<id>` refer to the
# captioned figure or table with that metadata `id`, `@sec:<id>` to the numbered section
# with that `id` (its number only). Before a walk, the targets of the document are
# collected; the text converters replace each reference by a token (as math and
# placeholders). LaTeX and Typst number captions and headings themselves, so they get
# engine references to the targets' labels; HTML, DOCX and md get a marker that is
# replaced after the walk by the number the walk gave the target, so a reference may
# come before its target. Problems (unknown id, wrong prefix, no number, duplicate ids)
# are errors in reports and warnings in the HTML of `pub_html()` and the viewer.

# ======================================================================================
# Cross-references
# ======================================================================================

# -------
# Targets
# -------
#' Pattern of an id: valid as HTML id and as LaTeX and Typst label
#' @noRd
.ref_id_pattern <- function() {
    "[A-Za-z](?:[A-Za-z0-9_-]*[A-Za-z0-9])?"
}

.is_ref_id <- function(x) {
    rlang::is_string(x) && grepl(paste0("^", .ref_id_pattern(), "\\z"), x, perl = TRUE)
}

#' The rule of `.ref_id_pattern()` in words, for error messages
#' @noRd
.ref_id_rule <- function() {
    paste(
        "a string of letters, digits, `_` and `-` that starts with a letter and ends",
        "with a letter or digit"
    )
}

#' Kinds of targets, named by type: prefix of their references, whether a reference
#' shows the caption label before the number, and the LaTeX name and Typst arguments
#' of the engine reference. A section reference shows its number only.
#' @noRd
.ref_types <- function() {
    list(
        figure = list(
            prefix = "fig",
            label = TRUE,
            latex = "\\figurename~",
            typst = ""
        ),
        table = list(prefix = "tab", label = TRUE, latex = "\\tablename~", typst = ""),
        section = list(
            prefix = "sec",
            label = FALSE,
            latex = "",
            typst = ", supplement: none"
        )
    )
}

.ref_prefixes <- function() {
    vapply(.ref_types(), `[[`, character(1), "prefix")
}

#' Section number as shown: `"3.5"`
#' @param number `integer` parts of the number.
#' @noRd
.section_number <- function(number) {
    paste(number, collapse = ".")
}

#' Cross-reference state of a document: its targets, the numbers given in the walk and
#' the problems found
#'
#' @param front list of nodes of the front matter (its sections are unnumbered) or
#'   `NULL`.
#' @param body list of nodes of the body.
#' @param labels words for numbered captions (`list(table, figure)`).
#' @param numbered `FALSE`: the sections of the body are unnumbered.
#' @return an environment with `targets` (named by id: `list(type, numbered, why,
#'   index)`, only ids used once), `numbers` (named `character`), `labels` and
#'   `problems`.
#' @noRd
.ref_state <- function(front, body, labels, numbered = TRUE) {
    found <- c(
        .ref_targets(front, why = "is in the front matter"),
        .ref_targets(
            body,
            why = if (!numbered) "is in a document without section numbers"
        )
    )
    ids <- vapply(found, `[[`, character(1), "id")
    counts <- table(ids)
    # character(0), not NULL, for a document without ids
    duplicated <- as.character(names(counts)[counts > 1L])
    state <- new.env(parent = emptyenv())
    state$labels <- labels
    state$numbers <- character()
    state$problems <- sprintf(
        "The id '%s' is used by %d items; ids must be unique in a document.",
        duplicated,
        counts[duplicated]
    )
    unique <- !ids %in% duplicated
    state$targets <- rlang::set_names(
        lapply(which(unique), \(i) {
            target <- found[[i]]
            target$id <- NULL
            c(target, index = i)
        }),
        ids[unique]
    )
    state$duplicated <- duplicated
    state
}

#' Sections, tables and figures with an id, in document order
#'
#' A section has a number if it and its ancestors are numbered, above the deepest
#' heading level of Word, LaTeX and Typst (`.max_heading_level()`): they write deeper
#' headings at that level, so a section's number there depends on the deeper sections
#' before it. A table or figure has one if it has a caption.
#' @param nodes list of nodes (sections are searched).
#' @param why `character(1)` why the sections of the nodes have no number, or `NULL`.
#' @param level `integer(1)` section level of the nodes.
#' @return list of `list(id, type, numbered, why)` (`why`: the reason a target has no
#'   number, for the problem message).
#' @noRd
.ref_targets <- function(nodes, why = NULL, level = 1L) {
    found <- lapply(nodes, \(x) {
        if (inherits(x, "pub_section")) {
            reason <- why %||%
                if (!x$numbered) {
                    "is unnumbered"
                } else if (level >= .max_heading_level()) {
                    sprintf("is deeper than level %d", .max_heading_level() - 1L)
                }
            inner <- why %||% if (!x$numbered) "is in an unnumbered section"
            c(
                if (!is.null(x$id)) {
                    list(list(
                        id = x$id,
                        type = "section",
                        numbered = is.null(reason),
                        why = reason
                    ))
                },
                .ref_targets(x$children, inner, level + 1L)
            )
        } else if (x$type %in% c("table", "figure") && !is.null(x$meta[["id"]])) {
            list(list(
                id = x$meta[["id"]],
                type = x$type,
                numbered = !is.null(x$meta[["caption"]]),
                why = "has no caption"
            ))
        }
    })
    .unlist1(found)
}

#' The target of an item's metadata or a section, if references can reach it
#' @param state the cross-reference state (`NULL`: none).
#' @param meta the item's metadata or the section (fields `id`).
#' @param type `"section"`, `"table"` or `"figure"`.
#' @return the target (`list(type, numbered, index)`) or `NULL`.
#' @noRd
.ref_anchor <- function(state, meta, type) {
    id <- meta[["id"]]
    target <- if (!is.null(state) && !is.null(id)) state$targets[[id]]
    if (!is.null(target) && target$type == type && target$numbered) target
}

#' Label of an item or section that is a target (LaTeX and Typst)
#' @param ctx the render context (`refs`: the cross-reference state).
#' @param meta the item's metadata or the section.
#' @param type `"section"`, `"table"` or `"figure"`.
#' @return `character(1)` the id or `NULL`.
#' @noRd
.ref_label <- function(ctx, meta, type) {
    if (!is.null(.ref_anchor(ctx$refs, meta, type))) meta[["id"]]
}

#' Record the number the walk gave a target
#' @param number `integer`: a caption number or the parts of a section number.
#' @return the target (`.ref_anchor()`) or `NULL`, invisibly.
#' @noRd
.ref_number <- function(state, meta, type, number) {
    target <- .ref_anchor(state, meta, type)
    if (!is.null(target)) {
        state$numbers[[meta[["id"]]]] <- .section_number(number)
    }
    invisible(target)
}

# ------------------
# References in text
# ------------------
#' Replace the references in the text of Markdown by tokens
#'
#' Only in text nodes (commonmark's parser) outside links and images: not in links'
#' texts and targets, autolinks and images' descriptions. Code spans, math and
#' placeholders are tokens already.
#' @param text `character(1)` Markdown.
#' @param store the token store of the conversion.
#' @param convert `function(match)` (`.ref_converter()`) or `NULL` (references stay
#'   text).
#' @param context `character(1)` the text around `text` (without fenced code), whose
#'   link reference definitions apply to `text` too, or `NULL`.
#' @return `text` with tokens.
#' @noRd
.protect_refs <- function(text, store, convert, context = NULL) {
    if (is.null(convert) || !grepl(.ref_prefix_pattern(), text, perl = TRUE)) {
        return(text)
    }
    lines <- strsplit(text, "\n", fixed = TRUE)[[1L]]
    # the context after the text: same line numbers
    nodes <- .markdown_text_nodes(paste(c(text, context), collapse = "\n\n"))
    if (is.null(nodes)) {
        return(text)
    }
    keep <- nodes[, "link"] == 0L &
        nodes[, "image"] == 0L &
        nodes[, 1L] == nodes[, 3L] &
        nodes[, 1L] <= length(lines)
    nodes <- nodes[keep, , drop = FALSE]
    for (i in unique(nodes[, 1L])) {
        lines[[i]] <- .protect_ref_line(
            lines[[i]],
            nodes[nodes[, 1L] == i, c(2L, 4L), drop = FALSE],
            store,
            convert
        )
    }
    # strsplit() drops the last newline
    paste0(paste(lines, collapse = "\n"), if (endsWith(text, "\n")) "\n")
}

#' Pattern of a reference
#' @noRd
.ref_pattern <- function() {
    paste0(.ref_prefix_pattern(), "(", .ref_id_pattern(), ")")
}

.ref_prefix_pattern <- function() {
    sprintf("@(%s):", paste(.ref_prefixes(), collapse = "|"))
}

#' Replace the references in text nodes of a line by tokens
#'
#' A reference after a backslash or a letter, digit, `_` or `@` (`\@fig:x`,
#' `a@fig:x`) is text.
#' @param line `character(1)` a line of Markdown.
#' @param nodes integer matrix of the text nodes on the line: first and last byte
#'   column.
#' @param store the token store of the conversion.
#' @param convert `function(match)`.
#' @return `line` with tokens.
#' @noRd
.protect_ref_line <- function(line, nodes, store, convert) {
    matches <- gregexpr(.ref_pattern(), line, perl = TRUE, useBytes = TRUE)[[1L]]
    bytes <- charToRaw(line)
    for (k in rev(seq_along(matches[matches > 0L]))) {
        first <- matches[[k]]
        last <- first + attr(matches, "match.length")[[k]] - 1L
        node <- which(first >= nodes[, 1L] & last <= nodes[, 2L])
        before <- rawToChar(bytes[seq_len(first - 1L)])
        Encoding(before) <- "UTF-8"
        if (
            length(node) == 0L ||
                .is_escaped(bytes, nodes[node[[1L]], 1L], first) ||
                grepl("[\\p{L}\\p{N}_@]$", before, perl = TRUE)
        ) {
            next
        }
        token <- .tokenize(
            rawToChar(bytes[first:last]),
            .ref_pattern(),
            "ref",
            store,
            convert
        )
        bytes <- c(bytes[seq_len(first - 1L)], charToRaw(token), bytes[-seq_len(last)])
    }
    res <- rawToChar(bytes)
    Encoding(res) <- "UTF-8"
    res
}

#' Resolve a reference; a problem is recorded in the state
#' @param match `character(1)` the reference, e.g. `"@fig:trend"`.
#' @param state the cross-reference state.
#' @return `list(id, type)` or `NULL` if it doesn't resolve.
#' @noRd
.ref_resolve <- function(match, state) {
    prefix <- sub("^@([a-z]+):.*", "\\1", match)
    type <- names(.ref_prefixes())[.ref_prefixes() == prefix]
    id <- sub("^@[a-z]+:", "", match)
    target <- state$targets[[id]]
    problem <- if (id %in% state$duplicated) {
        sprintf("`%s`: the id '%s' is not unique.", match, id)
    } else if (is.null(target)) {
        sprintf("`%s`: no section, table or figure has the id '%s'.", match, id)
    } else if (target$type != type) {
        sprintf("`%s`: '%s' is a %s.", match, id, target$type)
    } else if (!target$numbered) {
        sprintf(
            "`%s`: the %s '%s' %s, so it has no number.",
            match,
            type,
            id,
            target$why
        )
    }
    if (!is.null(problem)) {
        state$problems <- c(state$problems, problem)
        return(NULL)
    }
    list(id = id, type = type)
}

#' Converter of references for `.protect_markdown()`
#' @param state the cross-reference state.
#' @param target `"html"`, `"docx"`, `"latex"`, `"typst"` or `"md"`.
#' @return `function(match)` giving the replacement of a reference.
#' @noRd
.ref_converter <- function(state, target) {
    function(match) {
        ref <- .ref_resolve(match, state)
        if (is.null(ref)) {
            return(switch(
                target,
                html = sprintf(
                    "<span class=\"pubflow-ref-unresolved\">%s</span>",
                    .esc(match)
                ),
                .escape_inline(match)
            ))
        }
        kind <- .ref_types()[[ref$type]]
        switch(
            target,
            latex = .md_raw_inline(
                sprintf("\\hyperref[%s]{%s\\ref*{%s}}", ref$id, kind$latex, ref$id),
                "latex"
            ),
            typst = .md_raw_inline(
                sprintf("#ref(<%s>%s);", ref$id, kind$typst),
                "typst"
            ),
            .ref_marker(ref$id)
        )
    }
}

.ref_marker <- function(id) {
    paste0(.token_mark(), "pubflow-ref:", id, .token_mark())
}


# -------
# Writers
# -------
#' Replace the markers of references by the targets' numbers
#'
#' A table or figure reference shows the label and number ("Table 2"), a section
#' reference the number ("3.5"). HTML: a link to the target; DOCX: a `REF` field to the
#' bookmark of the caption's label and number or of the heading, with the words as its
#' result (`.ref_field()`); md: the text.
#' @param text `character` HTML or Markdown with markers.
#' @param state the cross-reference state.
#' @param target `"html"`, `"docx"` or `"md"`.
#' @param prefix prefix of the HTML element ids (`target = "html"`).
#' @return `text` with the references.
#' @noRd
.insert_refs <- function(text, state, target, prefix = NULL) {
    mark <- .token_mark()
    pattern <- paste0(mark, "pubflow-ref:([^", mark, "]+)", mark)
    markers <- unique(unlist(regmatches(text, gregexpr(pattern, text, perl = TRUE))))
    for (marker in markers) {
        id <- sub(pattern, "\\1", marker, perl = TRUE)
        item <- state$targets[[id]]
        hasLabel <- .ref_types()[[item$type]]$label
        words <- paste(
            c(if (hasLabel) state$labels[[item$type]], state$numbers[[id]]),
            collapse = " "
        )
        ref <- switch(
            target,
            html = sprintf(
                "<a class=\"pubflow-ref\" href=\"#%s\">%s</a>",
                .html_item_id(prefix, item$type, id),
                .esc(words)
            ),
            docx = .ref_field(item$index, words, number_only = !hasLabel),
            .escape_literal(words)
        )
        text <- gsub(marker, ref, text, fixed = TRUE)
    }
    text
}

#' Word `REF` field to the bookmark of a target, with the number as its result
#'
#' The result is Markdown between the raw field characters, so it gets the formatting
#' of the text around it (`**See @fig:x**`); `\* MERGEFORMAT` keeps it when Word
#' updates the field. A heading's bookmark holds its text, so `\\w` gives the heading's
#' number (in full context, as "3.5") instead.
#' @param index `integer(1)` position of the target among the document's ids.
#' @param words `character(1)` the label and number, or the number.
#' @param number_only `TRUE`: the field shows the paragraph number of the bookmark.
#' @return `character(1)` Markdown.
#' @noRd
.ref_field <- function(index, words, number_only = FALSE) {
    instr <- sprintf(
        " REF %s%s \\h \\* MERGEFORMAT ",
        .ref_bookmark(index),
        if (number_only) " \\w" else ""
    )
    paste0(
        .md_raw_inline(
            paste0(
                "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r>",
                "<w:instrText xml:space=\"preserve\">",
                .esc(instr),
                "</w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>"
            ),
            "openxml"
        ),
        .escape_literal(words),
        .md_raw_inline("<w:r><w:fldChar w:fldCharType=\"end\"/></w:r>", "openxml")
    )
}

#' HTML element id of an item with a metadata id: `<prefix>-<type>-<id>`
#'
#' The prefix keeps the ids of the viewers on a page apart, the type those of items
#' that share an id.
#' @param prefix prefix of the element ids (`"pubflow"`, the viewer's namespace).
#' @param type the item's type (`"figure"`, `"table"`, ...).
#' @param id `character(1)` the metadata id.
#' @noRd
.html_item_id <- function(prefix, type, id) {
    paste(prefix, type, id, sep = "-")
}

.ref_bookmark <- function(index) {
    sprintf("_Ref_pubflow_%d", index)
}

#' Word bookmark around the label and number of a caption or the text of a heading
#' @param target the item's or section's target (`.ref_anchor()`) or `NULL`.
#' @param content `character(1)` Markdown of the label and the `SEQ` field, or of the
#'   heading's text.
#' @return `content`, inside the bookmark if the item or section is a target.
#' @noRd
.ref_bookmarked <- function(target, content) {
    if (is.null(target)) {
        return(content)
    }
    # ids above those of pandoc's bookmarks and the reference document's
    id <- 90000L + target$index
    paste0(
        .md_raw_inline(
            sprintf(
                "<w:bookmarkStart w:id=\"%d\" w:name=\"%s\"/>",
                id,
                .ref_bookmark(target$index)
            ),
            "openxml"
        ),
        content,
        .md_raw_inline(sprintf("<w:bookmarkEnd w:id=\"%d\"/>", id), "openxml")
    )
}

#' Signal the problems of the references: an error in reports, a warning otherwise
#'
#' The condition's field `problems` holds the messages of the problems.
#' @param state the cross-reference state.
#' @param mode `"error"` or `"warn"`.
#' @param format format named in the error.
#' @noRd
.ref_signal <- function(state, mode, format) {
    problems <- unique(state$problems)
    if (length(problems) == 0L) {
        return(invisible())
    }
    msg <- c(
        "Can't resolve the cross-references of the document.",
        rlang::set_names(problems, rep("x", length(problems))),
        i = paste(
            "References (`@sec:<id>`, `@fig:<id>`, `@tab:<id>`) need one numbered",
            "section or captioned item with the id."
        )
    )
    if (mode == "error") {
        rlang::cnd_signal(.render_error(msg, format = format, problems = problems))
    }
    rlang::warn(
        paste(c(msg[[1L]], rlang::format_error_bullets(msg[-1L])), collapse = "\n"),
        class = "pubflow_render_warning",
        problems = problems
    )
}
