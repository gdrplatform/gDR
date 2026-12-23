# Normalizations the analysis report draws

The normalizations that the experiment types of the report
([`report_experiment_types()`](https://gdrplatform.github.io/gDR/reference/report_experiment_types.md))
declare in the registry, in the order the report draws them. The
templates have sections for GR and RV only, so a reported type that
declares another normalization is an error that names the type and the
normalization, rather than a report without its sections.

## Usage

``` r
report_normalizations()
```

## Value

Character vector of normalization ids.
