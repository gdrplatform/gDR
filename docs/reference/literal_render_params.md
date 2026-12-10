# Template parameters that are pasted into R code

Caller-supplied paths and names reach the templates as R literals, used
with the triple whisker tag (`wd <- {{{output_dir_literal}}}`). A path
pasted between quotes (`"\{\{output_dir\}\}"`) breaks on a backslash,
and the double tag also HTML-escapes characters such as `&`, which
changes the path. The plain `output_dir`, `meta_data_path` and so on
stay available for templates that show them as text.

## Usage

``` r
literal_render_params(args, output_dir)
```

## Arguments

- args:

  list of the processed
  [`run_report()`](https://gdrplatform.github.io/gDR/reference/run_report.md)
  arguments

- output_dir:

  string with the versioned run directory

## Value

named list of single strings holding R code
