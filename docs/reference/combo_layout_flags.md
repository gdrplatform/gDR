# Flags of the co-dilution and co-treatment sections of the analysis report

The layouts are computed once for both flags. The sections draw their
curves with `gDRplots::plot_dose_response_combo_series()`, so with
gDRplots older than 1.1.5 they are left out, with a message.

## Usage

``` r
combo_layout_flags(mae)
```

## Arguments

- mae:

  A MultiAssayExperiment object.

## Value

Named list with the logical flags `has_codilution` and
`has_cotreatment`.
