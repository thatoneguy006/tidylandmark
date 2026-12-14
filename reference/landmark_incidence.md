# Estimate survival and cumulative incidence at landmarks

Calculate nonparametric survival and cumulative-incidence estimates for
subjects who remain eligible at each specified landmark time.

## Usage

``` r
landmark_incidence(
  landmark_data,
  strata = NULL,
  conf.level = 0.95,
  conf.type = "log"
)
```

## Arguments

- landmark_data:

  A dataset created by
  [`landmark_data()`](https://thatoneguy006.github.io/tidylandmark/reference/landmark_data.md),
  optionally supplemented with covariates using
  [`add_landmark_covariates()`](https://thatoneguy006.github.io/tidylandmark/reference/add_landmark_covariates.md).

- strata:

  Optional one-sided formula identifying a categorical variable used to
  divide subjects into groups, such as `~ sex` or `~ treatment`.
  Factors, character variables, logical variables, and numeric variables
  containing at most two distinct finite values are supported. Subjects
  with missing values for this variable are excluded from the
  corresponding landmark risk set, and a warning is issued.

- conf.level:

  Confidence level for pointwise confidence intervals. The default is
  0.95, corresponding to 95% confidence intervals.

- conf.type:

  Method used to calculate confidence intervals. This argument is passed
  directly to
  [`survival::survfit()`](https://rdrr.io/pkg/survival/man/survfit.html).
  Available options are `"log"` (default), `"log-log"`, `"plain"`,
  `"logit"`, `"arcsin"`, and `"none"`. Use `"none"` to omit confidence
  intervals.

## Value

A tibble containing survival and cumulative-incidence estimates. Each
row represents an observed follow-up time for a particular landmark,
optional stratum, and outcome.

The returned columns include:

- `.landmark`: Landmark time defining the risk set.

- `strata`: Group membership, when stratification is requested.

- `time`: Follow-up time measured from the landmark.

- `estimate_type`: Either `"survival"` or `"cumulative_incidence"`.

- `cause`: Event code for cumulative incidence; `NA` for survival.

- `estimate`: Estimated survival probability or cumulative incidence.

- `conf.low`: Lower pointwise confidence limit.

- `conf.high`: Upper pointwise confidence limit.

- `n.risk`: Number of subjects at risk immediately before the time.

- `n.event`: Number of events of interest occurring at the time.

- `n.competing`: Number of competing events occurring at the time.

- `n.censor`: Number of subjects censored at the time.

- `n.included`: Number of subjects initially included in the curve.

- `horizon`: Maximum follow-up duration, if configured.

- `interval_status`: Indicates whether confidence intervals were fitted,
  not requested, or omitted because no target events were observed.

Confidence intervals are omitted for curves without observed target
events. A combined warning identifies these curves.

## Details

A landmark is a particular time at which a group of eligible subjects is
identified. Survival and cumulative incidence are then estimated using
follow-up beginning at that landmark.

The function can optionally divide subjects into groups according to a
categorical characteristic, such as treatment assignment or sex.
Separate estimates are calculated for each group at each landmark.

Two types of estimates are returned:

- Survival: The probability of remaining free of all configured events.

- Cumulative incidence: The probability of experiencing a particular
  event, accounting for the possibility of experiencing other competing
  events.

All configured event types are included automatically. There is no need
to select a particular cause.

## Examples

``` r
subjects <- data.frame(
id = 1:6,
day = c(1, 2, 3, 4, 5, 6),
event = c(1, 2, 0, 1, 2, 0),
arm = rep(c('A', 'B'), 3)
)

subjects |>
landmark_data(
id,
day,
event,
landmarks = c(0, 2),
horizon = 3
) |>
landmark_incidence(
strata = ~ arm,
conf.type = 'log-log'
)
#> Warning: No target events observed for 4 curves. Confidence limits omitted.
#> ℹ landmark 0, arm = A, cause 2 event (n = 3); landmark 0, arm = B, cause 1
#>   event (n = 3); landmark 2, arm = A, cause 1 event (n = 2); landmark 2, arm =
#>   B, cause 2 event (n = 2)
#> # A tibble: 24 × 15
#>    .landmark strata  time estimate_type cause estimate conf.low conf.high n.risk
#>        <dbl> <chr>  <dbl> <chr>         <int>    <dbl>    <dbl>     <dbl>  <dbl>
#>  1         0 A          1 survival         NA    0.667  0.0541      0.945      3
#>  2         0 A          3 survival         NA    0.667  0.0541      0.945      2
#>  3         0 A          1 cumulative_i…     1    0.333  0.00896     0.774      3
#>  4         0 A          3 cumulative_i…     1    0.333  0.00896     0.774      2
#>  5         0 A          1 cumulative_i…     2    0     NA          NA          3
#>  6         0 A          3 cumulative_i…     2    0     NA          NA          2
#>  7         0 B          2 survival         NA    0.667  0.0541      0.945      3
#>  8         0 B          3 survival         NA    0.667  0.0541      0.945      2
#>  9         0 B          2 cumulative_i…     1    0     NA          NA          3
#> 10         0 B          3 cumulative_i…     1    0     NA          NA          2
#> # ℹ 14 more rows
#> # ℹ 6 more variables: n.event <dbl>, n.censor <dbl>, n.competing <dbl>,
#> #   n.included <int>, interval_status <chr>, horizon <dbl>
```
