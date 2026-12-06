#' Estimate survival or cause-specific cumulative incidence at landmarks
#'
#' Fit a separate nonparametric curve within each landmark risk set and,
#' optionally, within each observed stratum. Follow-up starts at the landmark
#' and uses the administrative censoring already applied by [landmark_data()].
#'
#' @param landmark_data A table from [landmark_data()], optionally augmented
#'   by [add_landmark_covariates()].
#' @param strata Optional one-sided formula naming one categorical baseline or
#'   LOCF covariate, e.g. `~ sex`. Factors, character and logical vectors, and
#'   numeric covariates with at most two distinct finite values are supported.
#'   Rows with missing stratum values are omitted with a warning.
#' @param cause A positive event code from the source data. Supply a cause
#'   to estimate its Aalen-Johansen cumulative incidence with all other events
#'   competing. Omit it for Kaplan-Meier survival in single-event data.
#'   When multiple causes are configured, a cause must be specified even if
#'   only one is observed within the horizon.
#' @param conf.level Confidence level for pointwise intervals (default 0.95).
#'
#' @returns A tibble with one row per distinct observed follow-up time in each
#'   nonempty group. `.landmark` identifies the risk set, `strata` (if requested)
#'   preserves the covariate values, and `time` is relative to the landmark.
#'   * `estimate_type` is `"survival"` or `"cumulative_incidence"`. `cause`
#'     gives the selected event code (`NA` for survival). `horizon` is the
#'     configured follow-up window (`NA` for unrestricted follow-up).
#'   * `estimate` is the probability just after `time`. `conf.low` and
#'     `conf.high` are plain-scale pointwise limits from [survival::survfit()].
#'     If a curve has no observed event of interest anywhere in its follow-up,
#'     both limits are `NA` throughout and `interval_status` is
#'     `"no_target_events"`. These curves trigger one combined warning. Other
#'     curves retain the fitted limits and have status `"fitted"`.
#'   * `n.eligible` and `n.missing_strata` are landmark totals from the
#'     input, before excluding missing strata. `n.included` is the starting
#'     size of the particular curve. These counts repeat at each observed time.
#'   * `n.risk` is the number at risk immediately before `time`.
#'     `n.event`, `n.competing`, and `n.censor` count events of interest,
#'     competing events, and censorings at that time, respectively.
#' @examples
#' subjects <- data.frame(id = 1:6, day = c(1, 2, 3, 4, 5, 6),
#'                        event = c(1, 2, 0, 1, 2, 0), arm = rep(c("A", "B"), 3))
#' subjects |>
#'   landmark_data(id, day, event, landmarks = c(0, 2), horizon = 3) |>
#'   landmark_incidence(strata = ~ arm, cause = 2)
#' @export
landmark_incidence <- function(landmark_data, strata = NULL, cause = NULL,
                               conf.level = 0.95) {
  lm_check_intact(landmark_data, "landmark_data")
  cfg <- landmark_config(landmark_data)
  codes <- cfg$event_codes
  if (is.null(cause) && length(codes) > 1L) {
    cli::cli_abort("Specify {.arg cause} for competing events. Available codes: {.val {codes}}.")
  }
  if (!is.null(cause) && !(rlang::is_scalar_integerish(cause) && cause %in% codes)) {
    cli::cli_abort("{.arg cause} must be one of the configured event codes.")
  }
  if (!is.numeric(conf.level) || length(conf.level) != 1L ||
      !is.finite(conf.level) || conf.level <= 0 || conf.level >= 1) {
    cli::cli_abort("{.arg conf.level} must be a number strictly between 0 and 1.")
  }

  data <- tibble::as_tibble(landmark_data)
  if (!is.numeric(data$.time) || any(!is.finite(data$.time) | data$.time <= 0) ||
      !is.numeric(data$.status) || !all(data$.status %in% c(0L, codes)) ||
      !is.numeric(data$.landmark) || !all(data$.landmark %in% cfg$landmarks) ||
      anyNA(data$.id) || anyDuplicated(data[c(".landmark", ".id")]) > 0L) {
    cli::cli_abort("Invalid landmark outcomes or subject identifiers. Rebuild with {.fn landmark_data}.")
  }

  rows <- data[c(".landmark", ".time", ".status")]
  eligible <- dplyr::count(rows, .data$.landmark, name = "n.eligible")
  groups <- ".landmark"
  if (!is.null(strata)) {
    if (!rlang::is_formula(strata, lhs = FALSE) || !rlang::is_symbol(rlang::f_rhs(strata))) {
      cli::cli_abort("{.arg strata} must name one covariate, for example {.code ~ sex}.")
    }
    column <- rlang::as_name(rlang::f_rhs(strata))
    if (!column %in% setdiff(names(data), lm_reserved_cols) ||
        column %in% cfg$covariates$column[cfg$covariates$method == "lme"]) {
      cli::cli_abort("{.arg strata} must name a baseline or LOCF covariate.")
    }
    value <- data[[column]]
    binary <- is.numeric(value) && all(is.finite(stats::na.omit(value))) &&
      dplyr::n_distinct(value, na.rm = TRUE) <= 2L
    if (!is.null(dim(value)) || !(is.factor(value) || is.character(value) ||
                                  is.logical(value) || binary)) {
      cli::cli_abort("{.arg strata} must select a categorical or binary covariate.")
    }
    rows$strata <- value
    missing <- is.na(value)
    if (any(missing)) {
      cli::cli_warn("Omitting {sum(missing)} landmark row{?s} with missing {.arg strata}.")
      rows <- rows[!missing, ]
    }
    groups <- c(groups, "strata")
  }

  included <- dplyr::count(rows, .data$.landmark, name = "n.observed")
  counts <- dplyr::left_join(eligible, included, by = ".landmark") |>
    dplyr::transmute(.data$.landmark, .data$n.eligible,
                     n.missing_strata = .data$n.eligible - dplyr::coalesce(.data$n.observed, 0L))

  curves <- rows |>
    dplyr::group_by(dplyr::across(dplyr::all_of(groups))) |>
    dplyr::group_modify(\(.x, .y) lm_incidence_curve(.x, cause, codes, conf.level)) |>
    dplyr::ungroup() |>
    dplyr::left_join(counts, by = ".landmark") |>
    dplyr::mutate(
      estimate_type = if (is.null(cause)) "survival" else "cumulative_incidence",
      cause = as.integer(cause %||% NA_integer_),
      horizon = cfg$horizon %||% NA_real_
    )

  sparse <- curves[curves$interval_status == "no_target_events", ]
  if (nrow(sparse)) {
    sparse <- unique(sparse[c(groups, "n.included")])
    where <- paste("landmark", sparse$.landmark)
    if (!is.null(strata)) where <- paste0(where, ", ", column, " = ", sparse$strata)
    details <- paste0(where, " (n = ", sparse$n.included, ")")
    event <- if (is.null(cause)) "events" else paste("cause", cause, "events")
    cli::cli_warn(c(
      "No {event} observed for {nrow(sparse)} curve{?s}. Confidence limits omitted.",
      "i" = "{paste(details, collapse = '; ')}"
    ), class = "tidylandmark_no_target_events")
  }
  curves
}

lm_incidence_curve <- function(rows, cause, codes, conf.level) {
  if (nrow(rows) == 0L) {
    return(tibble::tibble(time = numeric(), estimate = numeric(), conf.low = numeric(),
                          conf.high = numeric(), n.risk = numeric(), n.event = numeric(),
                          n.censor = numeric(), n.competing = numeric(), n.included = integer(),
                          interval_status = character()))
  }
  # With no observed transitions the cumulative incidence is identically zero.
  flat <- !is.null(cause) && all(rows$.status == 0L)
  rows$event <- if (is.null(cause) || flat) rows$.status > 0L else factor(rows$.status, c(0L, codes))
  fit <- survival::survfit(survival::Surv(.time, event) ~ 1, data = rows,
                           conf.int = conf.level, conf.type = "plain")
  if (is.null(cause) || flat) {
    if (flat) {
      fit$surv <- numeric(length(fit$time))
    }
    curve <- tibble::tibble(time = fit$time, estimate = fit$surv, conf.low = fit$lower,
                            conf.high = fit$upper, n.risk = fit$n.risk, n.event = fit$n.event,
                            n.censor = fit$n.censor, n.competing = 0)
  } else {
    state <- match(as.character(cause), fit$states)
    target_events <- unname(fit$n.event[, state])
    curve <- tibble::tibble(
      time = fit$time, estimate = unname(fit$pstate[, state]),
      conf.low = unname(fit$lower[, state]), conf.high = unname(fit$upper[, state]),
      n.risk = unname(fit$n.risk[, 1L]), n.event = target_events,
      n.censor = if (is.matrix(fit$n.censor)) unname(fit$n.censor[, 1L]) else fit$n.censor,
      n.competing = rowSums(fit$n.event) - target_events
    )
  }
  curve$n.included <- nrow(rows)
  curve$interval_status <- "fitted"
  if (all(curve$n.event == 0)) {
    curve$conf.low <- curve$conf.high <- NA_real_
    curve$interval_status <- "no_target_events"
  }
  curve
}
