# Say which pairs a report leaves out

Say which pairs a report leaves out

## Usage

``` r
.skipped_pairs_note(skipped, what)
```

## Arguments

- skipped:

  named character vector with the error message of each pair that was
  left out, from
  [`.plot_pairs()`](https://gdrplatform.github.io/gDR/reference/dot-plot_pairs.md)

- what:

  string, the plots of the pairs, for example `"co-dilution curves"`

## Value

string with the markdown of the note, `""` when no pair was left out
