# Experiments of an MAE that the analysis report covers

The experiments of `mae` whose type the report covers
([`report_experiment_types()`](https://gdrplatform.github.io/gDR/reference/report_experiment_types.md)),
in the order of the registry (single-agent first). When none is left, it
stops with a message that names each experiment and the reason: a type
that is not registered, or a record with `report = FALSE`, and then also
the normalizations the templates have no sections for.

## Usage

``` r
report_mae_experiments(mae)
```

## Arguments

- mae:

  A MultiAssayExperiment object.

## Value

Character vector of experiment names, at least one.
