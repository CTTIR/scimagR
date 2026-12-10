# Compute Cross-Sectional Area Ratio

Calculates the ratio of CSA at the injury level to the reference CSA
(average of adjacent levels). Vectorised over all arguments; an argument
of length 1 is recycled, other length mismatches are an error. Observed
measurements must be finite and nonnegative; invalid values error.

## Usage

``` r
compute_csa_ratio(csa_injury, csa_above, csa_below)
```

## Arguments

- csa_injury:

  Numeric. CSA at injury level (mm^2).

- csa_above:

  Numeric. CSA one level above (mm^2).

- csa_below:

  Numeric. CSA one level below (mm^2).

## Value

Numeric vector of CSA ratios (unitless). An element is `NA` if its
reference is \<= 0 or any of its inputs is `NA`.

## Examples

``` r
compute_csa_ratio(csa_injury = 45, csa_above = 70, csa_below = 72)
#> [1] 0.6338028
compute_csa_ratio(csa_injury = c(45, 60), csa_above = 70, csa_below = 72)
#> [1] 0.6338028 0.8450704
```
