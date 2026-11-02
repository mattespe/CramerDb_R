#' List available API endpoints
#'
#' Navigate the CramerDB API by listing endpoints at a given path.
#' With no arguments, lists root-level endpoints.
#'
#' @param path Character. Relative path (e.g. `"seine"`, `"biology"`).
#'   If NULL, lists root endpoints.
#' @param base_url Character. Base API URL.
#' @param headers Named list of additional HTTP headers.
#' @param timeout Integer. Request timeout in seconds. Default 60.
#' @param max_tries Integer. Maximum retry attempts for transient errors (429, 503). Default 3.
#' @return Invisibly returns the parsed JSON response.
#' @export
endpoints <- function(path = NULL, base_url = "https://cramerdb.com/api/",
                      headers = list(),
                      timeout = 60L, max_tries = 3L) {
  headers  <- .auth_headers(headers)
  url      <- if (is.null(path) || !nzchar(path)) base_url else .normalize_url(path, base_url)
  .check_url_trusted(url)

  body <- .fetch_once(url, headers, labels = FALSE, timeout = timeout, max_tries = max_tries)

  eps <- body[["endpoints"]]

  if (length(eps) == 0) {
    message("No endpoints at ", url)
    return(invisible(body))
  }

  nms <- sort(names(eps))
  message("Endpoints at ", url)
  for (nm in nms) message(sprintf("  %-20s  %s", .sanitize(nm), .sanitize(eps[[nm]])))
  invisible(body)
}

#' List fields available at an API endpoint
#'
#' Tries an OPTIONS request first to read the DRF schema; falls back to
#' fetching one record and inspecting its keys.
#'
#' @param path Character. Endpoint path (e.g. `"seine/event/"`).
#' @param base_url Character. Base API URL.
#' @param headers Named list of additional HTTP headers.
#' @param timeout Integer. Request timeout in seconds. Default 60.
#' @param max_tries Integer. Maximum retry attempts for transient errors (429, 503). Default 3.
#' @return A character vector of field names, or NULL on failure.
#' @export
fields <- function(path, base_url = "https://cramerdb.com/api/",
                   headers = list(),
                   timeout = 60L, max_tries = 3L) {
  user_headers <- headers
  headers      <- .auth_headers(headers)
  url          <- .normalize_url(path, base_url)
  .check_url_trusted(url)

  fi = .options_field_info(url, headers, timeout, max_tries)
  nms = if (length(fi)) names(fi)

  if (is.null(nms)) {
    df  <- fetch(url, headers = user_headers, query = list(page_size = 1),
                 timeout = timeout, max_tries = max_tries)
    nms <- if (nrow(df) > 0) names(df)
  }

  if (!is.null(nms)) {
    message("Fields at ", url)
    for (nm in nms) message("  ", .sanitize(nm))
  } else {
    message("No fields found at ", url)
  }
  nms
}

#' List coded values for choice fields at an API endpoint
#'
#' Many fields store a code instead of text (e.g. `size_class = 3`). The
#' `choices()` function shows what each code means for every choice field at
#' an endpoint. It reads the codes from the API's field schema. The API only
#' provides that schema to accounts with write access to the endpoint.
#'
#' @param path Character. Endpoint path (e.g. `"macro/macroinvertebrates/"`).
#' @param field Character vector. Field name(s) to show; `NULL` shows all.
#' @param base_url Character. Base API URL.
#' @param headers Named list of additional HTTP headers.
#' @param timeout Integer. Request timeout in seconds. Default 60.
#' @param max_tries Integer. Maximum retry attempts for transient errors (429, 503). Default 3.
#' @return Invisibly, a `data.frame` with columns `field`, `value`, and
#'   `label`, one row per option. `value` is integer when every code is a
#'   whole number. `NULL` when the endpoint provides no field schema.
#' @examples
#' \dontrun{
#' choices("macro/macroinvertebrates/")
#' sizes <- choices("macro/macroinvertebrates/", field = "size_class")
#' }
#' @export
choices = function(path, field = NULL, base_url = "https://cramerdb.com/api/",
                   headers = list(), timeout = 60L, max_tries = 3L)
{
  headers = .auth_headers(headers)
  url = .normalize_url(path, base_url)
  .check_url_trusted(url)
  fi = .options_field_info(url, headers, timeout, max_tries)
  if (!length(fi)) {
    message("No field schema at ", url,
            "; the API only provides it to accounts with write access.")
    return(invisible(NULL))
  }
  fi = Filter(function(f) length(f[["choices"]]) > 0L, fi)
  if (!is.null(field)) {
    bad = setdiff(field, names(fi))
    if (length(bad))
      warning("Not a choice field at ", url, ": ", paste(bad, collapse = ", "),
              call. = FALSE)
    fi = fi[intersect(field, names(fi))]
  }
  out = .choices_table(fi)
  .print_choices(out, url)
  invisible(out)
}

# OPTIONS -> DRF field schema (actions.POST/PUT/PATCH), or NULL. An endpoint
# that does not answer OPTIONS is normal; a rejected token is not.
.options_field_info = function(url, headers, timeout, max_tries)
{
  tryCatch({
    req = httr2::req_method(httr2::request(url), "OPTIONS")
    req = httr2::req_timeout(req, timeout)
    req = httr2::req_options(req, followlocation = 0L)
    req = httr2::req_headers(req, Accept = "application/json")
    req = .add_headers(req, headers)
    req = httr2::req_retry(req, max_tries = max_tries,
                           is_transient = \(r) httr2::resp_status(r) %in% c(429L, 503L))
    res = httr2::req_perform(req)
    .check_no_redirect(res)
    httr2::resp_check_status(res)
    acts = httr2::resp_body_json(res, simplifyVector = FALSE)[["actions"]]
    acts[["POST"]] %||% acts[["PUT"]] %||% acts[["PATCH"]] %||% acts[[1]]
  }, error = function(e) {
    if (inherits(e, c("httr2_http_401", "httr2_http_403"))) stop(e)
    NULL
  })
}

# Named list of DRF field info -> data.frame(field, value, label)
.choices_table = function(fi)
{
  opts = lapply(fi, `[[`, "choices")
  flat = unlist(unname(opts), recursive = FALSE)
  out = data.frame(
    field = rep(as.character(names(fi)), lengths(opts)),
    value = vapply(flat, function(o) as.character(o[["value"]]), character(1L)),
    label = vapply(flat, function(o) as.character(o[["display_name"]] %||% o[["value"]]),
                   character(1L)))
  num = suppressWarnings(as.numeric(out$value))
  if (nrow(out) && !anyNA(num) && all(num == round(num))) out$value = as.integer(num)
  out
}

.print_choices = function(out, url)
{
  if (!nrow(out)) {
    message("No choice fields at ", url)
    return(invisible(NULL))
  }
  message("Choices at ", url)
  for (nm in unique(out$field)) {
    sub = out[out$field == nm, ]
    message(.sanitize(nm))
    message(paste(sprintf("  %-*s  %s", max(nchar(sub$value)), .sanitize(sub$value),
                          .sanitize(sub$label)), collapse = "\n"))
  }
}
