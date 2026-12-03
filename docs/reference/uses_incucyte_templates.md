# Check whether a run takes its data import template from the Incucyte templates of gDR

The draft run of an Incucyte analysis has no configuration file yet,
since the draft is what writes it, so the templates are what marks the
run as Incucyte. Each template is taken from the first directory of
`rmd_template_path` that holds it
([`find_template()`](https://gdrplatform.github.io/gDR/reference/find_template.md)).

## Usage

``` r
uses_incucyte_templates(rmd_template_path)
```

## Arguments

- rmd_template_path:

  Character vector of template directories, or `NULL`.

## Value

`TRUE` if `1-data_import.Rmd` is taken from the Incucyte templates of
gDR.
