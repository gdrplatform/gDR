# Quote values as R string literals

Turns a character vector into R code that evaluates to the same strings,
for a template to paste into an R chunk. Quotes, backslashes and
newlines are escaped by
[`encodeString()`](https://rdrr.io/r/base/encodeString.html), so a value
cannot close its string and run as code or break the chunk.

## Usage

``` r
.r_string_literal(x, quote = "\"", sep = ", ")
```

## Arguments

- x:

  character vector, or `NULL`

- quote:

  quote character; `"'"` gives literals that also survive the double
  whisker tag, which HTML-escapes double quotes

- sep:

  separator between the literals of a vector, to be wrapped in
  [`c()`](https://rdrr.io/r/base/c.html)

## Value

a single string: the comma-separated literals, or `"NULL"` for `NULL`
