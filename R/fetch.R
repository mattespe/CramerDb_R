#' Fetch any CramerDB endpoint into a data frame
#'
#' Follows DRF pagination automatically and normalizes both plain JSON arrays
#' and GeoJSON FeatureCollections into a `data.frame`.
#'
#' Each field becomes one column. A field holding single values becomes an
#' ordinary column, with `NA` where the API sent null or nothing. A field
#' holding arrays or objects becomes a list-column, with each cell holding the
#' value as sent. GeoJSON geometry is not returned.
#'
#' By default each field holds the value as stored. A related record comes
#' back as its id (e.g. a species UUID), and a coded field comes back as its
#' code (see [choices()]). Set `labels = TRUE` to get readable labels instead,
#' such as a species common name.
#'
#' @param url Character. Full URL or relative path (e.g. `"tagging/event/"`).
#' @param headers Named list of additional HTTP headers.
#' @param base_url Character. Base API URL.
#' @param query Named list of query parameters appended to the URL.
#' @param labels Logical. Return display labels instead of stored values.
#'   Default `FALSE`.
#' @param verbose Logical. Print pagination progress. Defaults to
#'   `getOption("cramerdb_verbose", FALSE)`.
#' @param timeout Integer. Request timeout in seconds. Default 60.
#' @param max_tries Integer. Maximum retry attempts for transient errors (429, 503). Default 3.
#' @param max_pages Integer. Maximum pages to follow. Default 1000.
#' @return A `data.frame`.
#' @export
fetch <- function(url, headers = list(), base_url = "https://cramerdb.com/api/",
                  query = list(), labels = FALSE,
                  verbose = getOption("cramerdb_verbose", FALSE),
                  timeout = 60L, max_tries = 3L, max_pages = 1000L) {
  headers  <- .auth_headers(headers)
  url      <- .normalize_url(url, base_url)
  .check_url_trusted(url)

  if (length(query) > 0) {
    query <- .prepare_query(query)
    url   <- do.call(httr2::req_url_query, c(list(httr2::request(url)), query))$url
  }

  .normalize_pages_to_df(.fetch_pages(url, headers, labels = labels, verbose = verbose,
                                      timeout = timeout, max_tries = max_tries,
                                      max_pages = max_pages))
}

#' Check who is authenticated
#'
#' @param base_url Character. Base API URL.
#' @param timeout Integer. Request timeout in seconds. Default 60.
#' @param max_tries Integer. Maximum retry attempts for transient errors (429, 503). Default 3.
#' @return Invisibly returns the parsed response list.
#' @export
whoami <- function(base_url = "https://cramerdb.com/api/",
                   timeout = 60L, max_tries = 3L) {
  headers  <- .auth_headers(list())
  url      <- .normalize_url("", base_url)
  .check_url_trusted(url)
  res      <- .fetch_once(url, headers, labels = FALSE, timeout = timeout, max_tries = max_tries)
  message("Logged in as: ", .sanitize(res[["user"]]))
  invisible(res)
}

# ---- internals ---------------------------------------------------------------

.prepare_query <- function(query) {
  lapply(query, function(v) if (length(v) > 1) paste(v, collapse = ",") else v)
}

.has_query_param <- function(url, name) {
  grepl(paste0("(?i)([?&])", name, "(=|&|$)"), url, perl = TRUE)
}

.fetch_once <- function(url, headers = list(), labels = TRUE, timeout, max_tries) {
  req <- httr2::request(url)
  req <- httr2::req_timeout(req, timeout)
  req <- httr2::req_options(req, followlocation = 0L)
  req <- httr2::req_headers(req, Accept = "application/json")
  req <- .add_headers(req, headers)
  if (isTRUE(labels) && !.has_query_param(url, "labels"))
    req <- do.call(httr2::req_url_query, c(list(req), list(labels = "1")))
  req <- httr2::req_retry(req, max_tries = max_tries,
                          is_transient = \(r) httr2::resp_status(r) %in% c(429L, 503L))
  res <- httr2::req_perform(req)
  .check_no_redirect(res)
  httr2::resp_check_status(res)
  httr2::resp_body_json(res, simplifyVector = FALSE)
}

.fetch_pages <- function(url, headers = list(), labels = FALSE, verbose = FALSE,
                         timeout, max_tries, max_pages = 1000L) {
  body <- .fetch_once(url, headers, labels = labels, timeout = timeout, max_tries = max_tries)

  if (!is.list(body) || is.null(body[["results"]])) return(list(body))

  pages      <- list(body)
  seen <- url
  nxt        <- body[["next"]]
  page_num   <- 2L
  total_count <- body[["count"]]
  page_size   <- length(body[["results"]])
  total_pages <- if (!is.null(total_count) && page_size > 0)
    ceiling(total_count / page_size) else NA_integer_

  if (!is.null(nxt) && nzchar(nxt) && verbose) {
    if (!is.na(total_pages))
      message(sprintf("Fetching %d pages (~%d records)", total_pages, total_count))
    else
      message("Fetching paginated data...")
  }

  while (!is.null(nxt) && is.character(nxt) && nzchar(nxt)) {
    .check_url_trusted(nxt)  # server-supplied link, and it carries the token
    if (nxt %in% seen)
      stop("Pagination loop: server returned a 'next' link already fetched.", call. = FALSE)
    if (length(pages) >= max_pages) {
      warning(sprintf("Stopped at max_pages = %d; more results remain.", max_pages),
              call. = FALSE)
      break
    }
    if (verbose) {
      if (!is.na(total_pages))
        message(sprintf("Page [%d/%d]", page_num, total_pages))
      else
        message(sprintf("Fetching page %d...", page_num))
    }
    seen <- c(seen, nxt)
    pg     <- .fetch_once(nxt, headers, labels = labels, timeout = timeout, max_tries = max_tries)
    pages  <- c(pages, list(pg))
    nxt    <- pg[["next"]]
    page_num <- page_num + 1L
  }

  pages
}

.is_feature <- function(x) {
  is.list(x) && identical(x[["type"]], "Feature") &&
    "geometry" %in% names(x) && !is.null(x[["properties"]])
}

# One field's values across all records -> one column. Scalars become an
# atomic vector (NULL/empty -> NA); anything nested or multi-valued makes the
# whole column a list-column, so no value is flattened or lost.
.build_column = function(vals)
{
  missing = lengths(vals) == 0L
  scalar = vapply(vals, function(v) is.atomic(v) && length(v) == 1L, logical(1L))
  if (!all(missing | scalar)) {
    vals[missing] = list(NA)
    return(vals)
  }
  # the logical NA placeholder takes the type unlist() settles on
  out = rep(NA, length(vals))
  if (any(!missing)) out[!missing] = unlist(vals[!missing], use.names = FALSE)
  out
}

# Records (named lists) -> data.frame, built column by column
.objects_to_tbl = function(items)
{
  if (!length(items)) return(data.frame())
  keys = unique(unlist(lapply(items, names), use.names = FALSE))
  cols = lapply(keys, function(k) .build_column(lapply(items, `[[`, k)))
  names(cols) = keys
  list2DF(cols, nrow = length(items))
}

# Features -> records (feature id first, then properties) -> data.frame
.features_to_tbl = function(features)
{
  records = lapply(Filter(.is_feature, features), function(f) {
    props = f[["properties"]]
    props[["id"]] = NULL
    c(list(id = as.character(f[["id"]] %||% NA_character_)), props)
  })
  .objects_to_tbl(records)
}

.normalize_pages_to_df <- function(pages) {
  # DRF paginated
  if (length(pages) && is.list(pages[[1]]) && !is.null(pages[[1]][["results"]])) {
    all_results <- lapply(pages, `[[`, "results")

    # FeatureCollection inside results
    if (is.list(all_results[[1]]) && identical(all_results[[1]][["type"]], "FeatureCollection")) {
      feats <- unlist(lapply(all_results, function(r) r[["features"]] %||% list()),
                      recursive = FALSE)
      return(.features_to_tbl(feats))
    }

    items <- unlist(all_results, recursive = FALSE)
    if (length(items) > 0 && all(vapply(items, .is_feature, logical(1L))))
      return(.features_to_tbl(items))
    return(.objects_to_tbl(items))
  }

  # Single-page FeatureCollection
  if (length(pages) == 1 && identical(pages[[1]][["type"]], "FeatureCollection")) {
    return(.features_to_tbl(pages[[1]][["features"]] %||% list()))
  }

  # Single-page array
  if (length(pages) == 1 && is.list(pages[[1]]) &&
      (is.null(names(pages[[1]])) || all(names(pages[[1]]) == ""))) {
    items <- pages[[1]]
    if (length(items) > 0 && all(vapply(items, .is_feature, logical(1L))))
      return(.features_to_tbl(items))
    return(.objects_to_tbl(items))
  }

  # Single object
  .objects_to_tbl(list(pages[[1]]))
}
