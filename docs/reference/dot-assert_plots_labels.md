# Check that the installed gDRplots is new enough for the report templates

Stops with a message that names the lowest version and says what to
install when gDRplots is not installed or older than that. Without this
the report would stop later, at the first plot, with the message that an
argument is unused.

## Usage

``` r
.assert_plots_labels(min_version = .GDRPLOTS_MIN_VERSION)
```

## Arguments

- min_version:

  string, the lowest version of gDRplots that the report templates work
  with

## Value

`TRUE`, invisibly, when the installed gDRplots has at least that version
