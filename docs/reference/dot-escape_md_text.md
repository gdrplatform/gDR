# Escape a name for use as markdown text

The selected drugs, cell lines and other names are written into the
markdown of the analysis step, which knitr renders. A backtick there
would run as inline R code and a newline could open a code chunk, so
control characters become spaces and the characters with a meaning in
markdown, HTML or knitr become HTML entities, which pandoc shows as the
original characters. The same escaping as in the gDRplots report
helpers.

## Usage

``` r
.escape_md_text(x)
```

## Arguments

- x:

  character vector

## Value

character vector of the same length
