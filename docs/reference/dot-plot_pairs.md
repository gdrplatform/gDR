# Draw the plots of the drug pairs of a report, leaving out a pair that cannot be drawn

Calls `draw` once for each pair and collects the plots. A pair whose
call stops with an error of class `gDRplots_mixed_units` is left out and
the message of the error is kept, so that the report names the pair and
the reason instead of stopping at the first one. gDRplots raises that
error when the drugs of a pair are stored in two units, which cannot be
drawn along one concentration axis; its message names the units and asks
for a conversion with
[`gDRutils::convert_concentration()`](https://gdrplatform.github.io/gDRutils/reference/concentration_units.html).
Any other error of `draw` is not caught and stops the report, as a fault
of the plot function should. Warnings are not caught. A pair for which
`draw` returns `NULL` has nothing to draw and is left out without a
message.

## Usage

``` r
.plot_pairs(labels, draw)
```

## Arguments

- labels:

  character vector with the name of each pair, as the report shows it

- draw:

  function of the index of a pair that returns its plot, or `NULL` when
  the pair has nothing to draw

## Value

list with `plots`, the named list of the plots that were drawn, and
`skipped`, the named character vector with the error message of each
pair that was left out because of its units
