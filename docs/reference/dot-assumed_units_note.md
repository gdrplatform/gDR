# Say which concentration units a report assumes

A drug whose unit is not stored with the data is read in the default
unit of gDRutils, which the unit source column of the tables marks as
`assumed`. gDRutils warns about that once per R session and the
templates do not show warnings, so the report states it from the tables.
A drug has a unit record per experiment: when the drugs of all
experiments lack one, or there is one experiment, a single sentence
gives the number of drugs; otherwise each experiment with an assumed
unit is named with its drugs.

## Usage

``` r
.assumed_units_note(dts)
```

## Arguments

- dts:

  list of `data.table`s made by
  `convert_se_assay_to_dt(include_units = TRUE)`, one per experiment and
  named by it; a table without the unit columns says nothing

## Value

string with the markdown of the note, `""` when no drug has an assumed
unit
