library(cramerDBlite)

# --- .normalize_url -----------------------------------------------------------
stopifnot(
  # relative path appended to base
  cramerDBlite:::.normalize_url("seine/event/", "https://api.cramerdb.com/rest/") ==
    "https://api.cramerdb.com/rest/seine/event/",
  # multi-segment relative path
  cramerDBlite:::.normalize_url("biology/fish/", "https://api.cramerdb.com/rest/") ==
    "https://api.cramerdb.com/rest/biology/fish/",
  # relative path without trailing slash preserved
  cramerDBlite:::.normalize_url("seine/event", "https://api.cramerdb.com/rest/") ==
    "https://api.cramerdb.com/rest/seine/event",
  # leading slash stripped before resolution — appends to base correctly
  cramerDBlite:::.normalize_url("/seine/event/", "https://api.cramerdb.com/rest/") ==
    "https://api.cramerdb.com/rest/seine/event/",
  # base without trailing slash — slash added before resolution
  cramerDBlite:::.normalize_url("seine/event/", "https://api.cramerdb.com/rest") ==
    "https://api.cramerdb.com/rest/seine/event/",
  # absolute URL returned unchanged regardless of base -- .check_url_trusted,
  # not .normalize_url, is what rejects it
  cramerDBlite:::.normalize_url("https://other.com/api/", "https://api.cramerdb.com/rest/") ==
    "https://other.com/api/",
  cramerDBlite:::.normalize_url("http://api.cramerdb.com/rest/", "https://api.cramerdb.com/rest/") ==
    "http://api.cramerdb.com/rest/",
  # protocol-relative URL resolves under the base host rather than off-site
  cramerDBlite:::.normalize_url("//evil.example/x", "https://api.cramerdb.com/rest/") ==
    "https://api.cramerdb.com/rest/evil.example/x"
)

# --- .objects_to_tbl ----------------------------------------------------------
r <- cramerDBlite:::.objects_to_tbl(list(list(a = 1L, b = "x"), list(a = 2L)))
stopifnot(nrow(r) == 2, identical(names(r), c("a", "b")), is.na(r$b[2]),
          is.integer(r$a), is.character(r$b))

# NULL and empty arrays become NA; nested values become a list-column
r <- cramerDBlite:::.objects_to_tbl(list(
  list(a = 1, b = NULL, c = list(), tags = list(1L, 2L)),
  list(a = 2, related = list(list()), tags = list())))
stopifnot(nrow(r) == 2, is.na(r$b[1]), is.na(r$c[1]), is.list(r$tags),
          identical(r$tags[[1]], list(1L, 2L)), identical(r$tags[[2]], NA),
          identical(r$related[[2]], list(list())))

# a single object (detail endpoint) with null and nested fields
r <- cramerDBlite:::.normalize_pages_to_df(list(list(id = 1L, note = NULL,
                                                     sub = list(a = 1L))))
stopifnot(nrow(r) == 1, is.na(r$note), identical(r$sub[[1]], list(a = 1L)))

# Random messy pages: every record and field must reach the data.frame intact.
random_value <- function(k)
  switch(k, 7L, 3.25, "abc", TRUE, NULL, list(), list(1L, 2L),
         list(a = "x", b = list(c = 1L)), "")
set.seed(42)
fields <- c("site", "count", "depth", "flag", "notes", "tags")
records <- lapply(1:250, function(i) {
  rec <- list(id = i)
  for (f in sample(fields, sample(length(fields), 1))) rec[f] <- list(random_value(sample(9, 1)))
  rec
})
starts <- seq(1, 250, by = 40)
pages <- lapply(starts, function(s) list(count = 250L, results = records[s:min(250, s + 39)]))
tbl <- cramerDBlite:::.normalize_pages_to_df(pages)
stopifnot(nrow(tbl) == 250, setequal(names(tbl), c("id", fields)))
for (k in names(tbl)) for (i in seq_along(records)) {
  raw <- records[[i]][[k]]
  cell <- if (is.list(tbl[[k]])) tbl[[k]][[i]] else tbl[[k]][i]
  ok <- if (length(raw) == 0) identical(cell, NA) || (is.atomic(cell) && is.na(cell))
        else if (is.list(tbl[[k]])) identical(cell, raw)
        else identical(as.character(cell), as.character(raw))
  if (!ok) stop(sprintf("row %d field '%s' lost in normalization", i, k))
}

# --- .chunk_indices -----------------------------------------------------------
chunks <- cramerDBlite:::.chunk_indices(5, 2)
stopifnot(length(chunks) == 3, identical(chunks[[3]], 5L))

# --- .join_url ----------------------------------------------------------------
stopifnot(
  cramerDBlite:::.join_url("https://api.cramerdb.com/rest/seine/event/", 42) ==
    "https://api.cramerdb.com/rest/seine/event/42/"
)

# --- .features_to_tbl ---------------------------------------------------------
feats <- list(
  list(type = "Feature", id = "1", geometry = NULL,
       properties = list(name = "Site A", value = 10)),
  list(type = "Feature", id = "2", geometry = NULL,
       properties = list(name = "Site B", value = NULL))
)
df <- cramerDBlite:::.features_to_tbl(feats)
stopifnot(is.data.frame(df), nrow(df) == 2, names(df)[1] == "id", is.na(df$value[2]))

# --- .as_row_list -------------------------------------------------------------
df <- data.frame(id = c(1L, NA_integer_), name = c("a", "b"), stringsAsFactors = FALSE)
rows <- cramerDBlite:::.as_row_list(df, "id")
# a missing id is dropped entirely, not sent as "id": null
stopifnot(length(rows) == 2, is.null(rows[[2]]$id), !("id" %in% names(rows[[2]])))
# a missing non-key field keeps its name and is sent as an explicit null
df2 <- data.frame(id = 1L, name = NA_character_, stringsAsFactors = FALSE)
r2 <- cramerDBlite:::.as_row_list(df2, "id")
stopifnot("name" %in% names(r2[[1]]), is.null(r2[[1]]$name))

# --- .check_url_trusted -------------------------------------------------------
cramerDBlite:::.check_url_trusted("https://api.cramerdb.com/rest/sites/")
# the default host is trusted too
cramerDBlite:::.check_url_trusted("https://cramerdb.com/api/")
# host match is case-insensitive
cramerDBlite:::.check_url_trusted("https://API.CRAMERDB.COM/rest/")

errs <- function(expr) inherits(tryCatch(expr, error = identity), "error")

stopifnot(
  # untrusted host
  errs(cramerDBlite:::.check_url_trusted("https://httpbin.org/")),
  # another host in the same domain is not allowed by default
  errs(cramerDBlite:::.check_url_trusted("https://staging.cramerdb.com/rest/")),
  # https is required, even on an allowed host
  errs(cramerDBlite:::.check_url_trusted("http://api.cramerdb.com/rest/")),
  # userinfo cannot disguise the real host
  errs(cramerDBlite:::.check_url_trusted("https://api.cramerdb.com@evil.example/")),
  # a suffix of an allowed host is not an allowed host
  errs(cramerDBlite:::.check_url_trusted("https://api.cramerdb.com.evil.example/"))
)

# another deployment can be reached by adding its host
old_opts <- options(cramerdb.allowed_hosts = "staging.cramerdb.com")
cramerDBlite:::.check_url_trusted("https://staging.cramerdb.com/rest/")
cramerDBlite:::.check_url_trusted("https://api.cramerdb.com/rest/")
stopifnot(errs(cramerDBlite:::.check_url_trusted("http://staging.cramerdb.com/rest/")))
options(old_opts)

# --- .fetch_pages: the server-supplied 'next' link is not trusted -------------
# Stub .fetch_once so no network is needed.
stub_pages <- function(nexts) {
  i <- 0L
  function(url, headers = list(), labels = FALSE, timeout, max_tries) {
    i <<- i + 1L
    list(results = list(list(id = i)), count = 99L, `next` = nexts[[min(i, length(nexts))]])
  }
}

with_stub <- function(name, fn, expr) {
  ns <- asNamespace("cramerDBlite")
  orig <- get(name, envir = ns)
  unlockBinding(name, ns)
  assign(name, fn, envir = ns)
  on.exit({ assign(name, orig, envir = ns); lockBinding(name, ns) })
  force(expr)
}

# an off-host 'next' is rejected instead of being fetched with the token
with_stub(".fetch_once", stub_pages(list("https://evil.example/api/page2/")), {
  stopifnot(errs(cramerDBlite:::.fetch_pages("https://api.cramerdb.com/rest/x/",
                                             timeout = 1L, max_tries = 1L)))
})

# a self-referential 'next' stops instead of looping forever
with_stub(".fetch_once", stub_pages(list("https://api.cramerdb.com/rest/x/?page=2",
                                         "https://api.cramerdb.com/rest/x/?page=2")), {
  stopifnot(errs(cramerDBlite:::.fetch_pages("https://api.cramerdb.com/rest/x/",
                                             timeout = 1L, max_tries = 1L)))
})

# max_pages caps an endless but always-new sequence of 'next' links
endless <- local({
  n <- 0L
  function(url, headers = list(), labels = FALSE, timeout, max_tries) {
    n <<- n + 1L
    list(results = list(list(id = n)), count = 1e6L,
         `next` = sprintf("https://api.cramerdb.com/rest/x/?page=%d", n))
  }
})

with_stub(".fetch_once", endless, {
  pages <- withCallingHandlers(
    cramerDBlite:::.fetch_pages("https://api.cramerdb.com/rest/x/", timeout = 1L,
                                max_tries = 1L, max_pages = 4L),
    warning = function(w) invokeRestart("muffleWarning")
  )
  stopifnot(length(pages) == 4L)
})

# --- fetch(labels =): labels=1 is requested only when asked -------------------
seen_labels = logical()
record_labels = function(url, headers = list(), labels = FALSE, timeout, max_tries)
{
  seen_labels <<- c(seen_labels, labels)
  nxt = if (length(seen_labels) %% 2L == 1L) "https://cramerdb.com/api/x/?page=2"
  list(results = list(list(id = length(seen_labels))), count = 2L, `next` = nxt)
}

old_opts = options(cramerdb.token = "tok")
with_stub(".fetch_once", record_labels, {
  fetch("x/")
  stopifnot(identical(seen_labels, c(FALSE, FALSE)))
  seen_labels = logical()
  fetch("x/", labels = TRUE)
  stopifnot(identical(seen_labels, c(TRUE, TRUE)))
  seen_labels = logical()
  cramerDBlite:::.fetch_pages("https://cramerdb.com/api/x/", timeout = 1L, max_tries = 1L)
  stopifnot(identical(seen_labels, c(FALSE, FALSE)))
})
options(old_opts)

# --- on_error -----------------------------------------------------------------
# Stub .send_json so no network is needed; count how many rows were attempted.
calls <- 0L
stub_send <- function(fail_on) {
  function(method, url, body, headers, timeout, max_tries) {
    calls <<- calls + 1L
    if (calls %in% fail_on) stop("HTTP 400 Bad Request", call. = FALSE)
    TRUE
  }
}

warns <- function(expr) inherits(tryCatch(expr, warning = identity), "warning")
muffled <- function(expr)
  withCallingHandlers(expr, warning = function(w) invokeRestart("muffleWarning"))

rows3 <- data.frame(name = c("a", "b", "c"), stringsAsFactors = FALSE)

# default: a rejected row aborts the batch, so later rows are never sent
calls <- 0L
with_stub(".send_json", stub_send(2L), {
  stopifnot(errs(create("x/", rows3)), calls == 2L)
})

# on_error = "continue": the rest of the batch runs and the failure is warned
calls <- 0L
with_stub(".send_json", stub_send(2L), {
  stopifnot(warns(create("x/", rows3, on_error = "continue")))
})
calls <- 0L
with_stub(".send_json", stub_send(2L), {
  stopifnot(identical(muffled(create("x/", rows3, on_error = "continue")), FALSE),
            calls == 3L)
})

# a clean batch still returns TRUE
calls <- 0L
with_stub(".send_json", stub_send(integer(0)), {
  stopifnot(identical(create("x/", rows3, on_error = "continue"), TRUE), calls == 3L)
})

# --- upsert: a 404 on PATCH falls back to POST --------------------------------
methods <- character(0)
stub_methods <- function(method, url, body, headers, timeout, max_tries) {
  methods <<- c(methods, method)
  method != "PATCH"   # PATCH answers 404, POST succeeds
}
with_stub(".send_json", stub_methods, {
  ok <- muffled(upsert("x/", data.frame(id = "abc", name = "a", stringsAsFactors = FALSE)))
  stopifnot(identical(methods, c("PATCH", "POST")), identical(ok, TRUE))
})

# --- a 404 on create/update is a failed row, not a success ---------------------
not_found <- function(method, url, body, headers, timeout, max_tries) FALSE
with_stub(".send_json", not_found, {
  stopifnot(
    errs(create("x/", rows3)),
    errs(update("x/", data.frame(id = 1L, name = "a"))),
    identical(muffled(create("x/", rows3, on_error = "continue")), FALSE),
    warns(update("x/", data.frame(id = 1L, name = "a"), on_error = "continue"))
  )
})

# --- .as_row_list: list-columns and sf geometry -------------------------------
lc <- data.frame(id = 1:2)
lc$tags <- list(c(1, 2), "x")
r <- cramerDBlite:::.as_row_list(lc, "id")
stopifnot(identical(r[[1]]$tags, c(1, 2)), identical(r[[2]]$tags, "x"))

if (requireNamespace("sf", quietly = TRUE)) {
  pts <- sf::st_sf(id = 1:2, geometry = sf::st_sfc(sf::st_point(c(-121, 38)),
                                                   sf::st_point()))
  r <- cramerDBlite:::.as_row_list(pts, "id")
  # an empty point only blanks its own row
  stopifnot(r[[1]]$.lon == -121, r[[1]]$.lat == 38, is.null(r[[2]]$.lon))
  poly <- sf::st_sf(id = 1L, geometry = sf::st_sfc(
    sf::st_polygon(list(rbind(c(0, 0), c(1, 0), c(1, 1), c(0, 0))))))
  stopifnot(errs(cramerDBlite:::.as_row_list(poly, "id")))
}

# --- choices ------------------------------------------------------------------
schema <- list(
  size_class = list(type = "choice", choices = list(
    list(value = 1L, display_name = "Small"), list(value = 2L, display_name = "Large"))),
  method = list(type = "choice", choices = list(list(value = "bp", display_name = "Backpack"))),
  notes = list(type = "string"))
with_stub(".options_field_info", function(url, headers, timeout, max_tries) schema, {
  r <- suppressMessages(choices("x/"))
  stopifnot(nrow(r) == 3, identical(r$field, c("size_class", "size_class", "method")),
            identical(r$label[3], "Backpack"))
  r <- suppressMessages(choices("x/", field = "size_class"))
  stopifnot(identical(r$value, 1:2))
  stopifnot(warns(suppressMessages(choices("x/", field = "notes"))))
})
with_stub(".options_field_info", function(url, headers, timeout, max_tries) NULL, {
  stopifnot(is.null(suppressMessages(choices("x/"))))
})

# --- .sanitize ----------------------------------------------------------------
stopifnot(identical(cramerDBlite:::.sanitize("ok\033[2Jwiped"), "ok[2Jwiped"))

# --- get_token / .get_token / .auth_headers -----------------------------------
stopifnot(
  inherits(tryCatch(get_token(), error = identity), "error")
)

old_opts <- options(cramerdb.token = NULL)
Sys.unsetenv("CRAMERDB_TOKEN")
stopifnot(is.null(cramerDBlite:::.get_token()))

options(cramerdb.token = "test-token-123")
stopifnot(
  identical(cramerDBlite:::.get_token(), "test-token-123"),
  identical(cramerDBlite:::.auth_headers()$Authorization, "Token test-token-123")
)

# clear_token() must clear the env var too, not just the option
Sys.setenv(CRAMERDB_TOKEN = "env-token-456")
suppressMessages(clear_token())
stopifnot(is.null(cramerDBlite:::.get_token()))
options(old_opts)

message("All unit tests passed.")
