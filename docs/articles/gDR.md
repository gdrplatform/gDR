# gDR suite

## Introduction

Over decades, many departments across gRED and Roche have generated
large amounts of drug response screening data using Genentech’s rich
drug compounds inventory. While extensive labor and time has been
invested to generate these data, they are not analyzed in a standardized
manner for meaningful comparison. On one hand, large screens are
performed across many cell lines and drugs in a semi-automated manner.
On the other hand, small-scale studies, which focused on factors that
contribute to sensitivity and resistance to certain therapies, are
generally performed by each individual scientist with limited
automation. These are complementary approaches but were rarely handled
the same way. Commercial softwares are available for analyzing large
datasets, whereas researchers for small-scale datasets often process
data ad hoc through software like PRISM.

Here, we propose a suite of computational tools that enable the
processing, archiving, and visualization of drug response data from any
experiment, regardless of size or experimental design, thus ensuring
reproducibility and implementation of the Findable, Accessible,
Interoperable, and Reusable (F.A.I.R.) principles, with the goal of
making this accessible to the public community.

For now we share a subset of the gDR suite components for pre-processing
and processing the data.

### R Packages

gDR suite consists of a few packages that power our app and make it a
comprehensive tool. All the packages under the gDR umbrella are stored
in the [gDR platform GitHub
organization](https://github.com/gdrplatform).

We are happy to share with you our packages for importing, processing
and managing gDR data: - gDRimport - gDRcore - gDRutils - gDRtestData

### Data structures

The gDR data model is based on the SummarizedExperiment and BumpyMatrix.
If readers are unfamiliar with these data models, we recommend first
reading [SummarizedExperiment
vignettes](https://bioconductor.org/packages/release/bioc/vignettes/SummarizedExperiment/inst/doc/SummarizedExperiment.html),
followed by the [BumpyMatrix
vignettes](https://www.bioconductor.org/packages/devel/bioc/vignettes/BumpyMatrix/inst/doc/BumpyMatrix.html).
The SummarizedExperiment data structure enables ease of subsetting
within the SummarizedExperiment object, but also provides ease when
trying to correlate drug response data with genomic data, as these data
may jointly stored in a MultiAssayExperiment. The BumpyMatrix allows for
storage of multi-dimensional data while retaining a matrix abstraction.

This data structure is the core data structure that all downstream
processing functions as well as visualization tools operate off of.

### Overview

The gDR suite was designed in a modular manner, such that a user can
jump into the “standard” end-to-end gDR processing pipeline at several
entry points as is suitable for his or her needs. The full pipeline
involves:

          manifest, template(s), raw data
                            |
                            |  1. Aggregating all raw data and metadata
                            |  into a single long table.
                            |
                            V
                  single, long table
                            |
                            |  2. Transforming the long table into
                            |  a SummarizedExperiment object with BumpyMatrix assays
                            |  by specifying what columns belong on rows,
                            |  columns, and nested.
                            |
                            V
              SummarizedExperiment object
              with raw and treated assays
                            |
                            |  3. Normalizing, averaging, and fitting data.
                            |
                            V
              SummarizedExperiment object
              with raw, treated, normalized,
               averaged, and metric assays,
       ready for use by downstream visualization

A user should be able to enter any part of this pipeline as long as they
are able to create the intermediate object (i.e., the individual
manifest, template, and raw data files, or a single, long table, or a
SummarizedExperiment object with Bumpy assays).

## Quick start

### Aggregating raw data and metadata (1)

The gDR suite ultimately requires a single, long merged table containing
both raw data and metadata.

To support a common use case, we provide a convenience function that
takes three objects: manifest, template(s), and raw data to create this
single, long merged table for the user. The manifest contains metadata
on the experimental design, template files specify the drugs and cell
lines used, and the raw data output files obtained from a plate reader
or a scanner.

Exemplary data can be found here:

``` r
library(gDR)
#> Loading required package: gDRcore
#> Warning: replacing previous import 'S4Arrays::makeNindexFromArrayViewport' by
#> 'DelayedArray::makeNindexFromArrayViewport' when loading 'SummarizedExperiment'
#> Loading required package: gDRimport
#> Loading required package: gDRutils
# get test data from gDRimport package
# i.e. paths to manifest, templates and results files
td <- get_test_data()
manifest_path(td)
```

\[1\]
“/home/runner/work/\_temp/Library/gDRimport/extdata/data1/manifest.xlsx”

``` r
template_path(td)
```

\[1\]
“/home/runner/work/\_temp/Library/gDRimport/extdata/data1/Template_7daytreated.xlsx”
\[2\]
“/home/runner/work/\_temp/Library/gDRimport/extdata/data1/Template_Untreated.xlsx”

``` r
result_path(td)
```

\[1\]
“/home/runner/work/\_temp/Library/gDRimport/extdata/data1/RawData_day0.xlsx”
\[2\]
“/home/runner/work/\_temp/Library/gDRimport/extdata/data1/RawData_day7.xlsx”

Using the convenience function `import_data`, the long table is easily
created:

``` r
# Import data
imported_data <-
  import_data(manifest_path(td), template_path(td), result_path(td))
head(imported_data)
```

This function will expect certain “identifiers” that tell the processing
functions which columns in the long table map to certain expected
fields, so that each column is interpreted correctly. For more details
regarding these identifiers, see the “Details” section of
[`?identifiers`](https://gdrplatform.github.io/gDRutils/reference/identifiers.html).
Use `set_env_identifier` or `set_SE_identifiers` to set up the correct
mappings between the expected fields and your long table column names.

### Transforming data into a SummarizedExperiment (2)

Next, we can transform the long table into our initial
SummarizedExperiment object. To do so, we need to tell the software: -
What should go on rows and columns versus be nested in the assay. -
Which rows in our table to consider as “control” versus “treated” for
normalization. - Which data type should be converted into SE.

We can do so by setting the `untreated_tag` identifier like
`set_env_identifier("untreated_tag", c("MY_CONTROL_TERMINOLOGY_HERE"))`,
specifying the `nested_identifiers` and `nested_confounders` arguments
of `create_and_normalize_SE` and specifying `data_type`.

``` r
inl <- prepare_input(imported_data)
#> Warning in .set_nested_confounders(nested_confounders = nested_confounders, : 'Plate' nested confounder(s) is/are not present in the data.
#>     Switching into 'Barcode' nested confounder(s).
detected_data_types <- names(inl$exps)
detected_data_types
#> [1] "combination"  "single-agent"
se <- create_and_normalize_SE(
  inl$df_list[["single-agent"]],
  data_type = "single-agent",
  nested_confounders = inl$nested_confounders)
se
#> class: SummarizedExperiment 
#> dim: 3 6 
#> metadata(4): identifiers experiment_metadata Keys provenance
#> assays(3): RawTreated Controls Normalized
#> rownames(3): G00002_G00002_unknown_168 G00004_G00004_unknown_168
#>   G00011_G00011_unknown_168
#> rowData names(4): Gnumber DrugName drug_moa Duration
#> colnames(6): CL00011_CL00011_unknown_unknown_unknown_NA
#>   CL00012_CL00012_unknown_unknown_unknown_NA ...
#>   CL00015_CL00015_unknown_unknown_unknown_NA
#>   CL00018_CL00018_unknown_unknown_unknown_NA
#> colData names(6): clid CellLineName ... subtype ReferenceDivisionTime
```

Note that this has created a SummarizedExperiment object with `rowData`,
`colData`, `metadata` and 3 `assays`.

### Averaging and fitting data (3)

Next, we can average and fit the data of interest.

``` r
se <- average_SE(se, data_type = "single-agent")
se <- fit_SE(se, data_type = "single-agent")
```

``` r
se
#> class: SummarizedExperiment 
#> dim: 3 6 
#> metadata(6): identifiers experiment_metadata ... fit_parameters
#>   .internal
#> assays(5): RawTreated Controls Normalized Averaged Metrics
#> rownames(3): G00002_G00002_unknown_168 G00004_G00004_unknown_168
#>   G00011_G00011_unknown_168
#> rowData names(4): Gnumber DrugName drug_moa Duration
#> colnames(6): CL00011_CL00011_unknown_unknown_unknown_NA
#>   CL00012_CL00012_unknown_unknown_unknown_NA ...
#>   CL00015_CL00015_unknown_unknown_unknown_NA
#>   CL00018_CL00018_unknown_unknown_unknown_NA
#> colData names(6): clid CellLineName ... subtype ReferenceDivisionTime
```

### runDrugResponseProcessingPipeline

Steps (2) and (3) can be combined into a single step through a
convenience function: `runDrugResponseProcessingPipeline`. Moreover, the
output is `MultiAssayExperiment` object with one experiment per each
detected data type. The detected data types are ‘single-agent’,
‘combination’ and ‘time-course’ (see
[`?identify_data_type`](https://gdrplatform.github.io/gDRcore/reference/identify_data_type.html)).
A combination is any treatment with a second drug, whatever its layout
(matrix, co-treatment or co-dilution). The ‘single-agent’ data are
processed via the ‘single-agent’ model and the ‘combination’ data via
the ‘combination’ model. The ‘time-course’ data are normalized, averaged
and fitted per time window, and get a `Metrics` assay (see
[`?runDrugResponseProcessingPipeline`](https://gdrplatform.github.io/gDRcore/reference/runDrugResponseProcessingPipelineFxns.html)).

``` r
# Run gDR pipeline
mae <- runDrugResponseProcessingPipeline(imported_data)
```

``` r
mae
#> A MultiAssayExperiment object of 2 listed
#>  experiments with user-defined names and respective classes.
#>  Containing an ExperimentList class object of length 2:
#>  [1] combination: SummarizedExperiment with 2 rows and 6 columns
#>  [2] single-agent: SummarizedExperiment with 3 rows and 6 columns
#> Functionality:
#>  experiments() - obtain the ExperimentList instance
#>  colData() - the primary/phenotype DataFrame
#>  sampleMap() - the sample coordination DataFrame
#>  `$`, `[`, `[[` - extract colData columns, subset, or experiment
#>  *Format() - convert into a long or wide DataFrame
#>  assays() - convert ExperimentList to a SimpleList of matrices
#>  exportClass() - save data to flat files
```

Note that our final MultiAssayExperiment object can be made up of
multiple experiments with multiple assays:

``` r
names(mae)
#> [1] "combination"  "single-agent"
SummarizedExperiment::assayNames(mae[[1]])
#> [1] "RawTreated"     "Controls"       "Normalized"     "Averaged"      
#> [5] "Metrics"        "excess"         "isobolograms"   "all_iso_points"
#> [9] "scores"
```

Each assay from each experiment can be easily transformed to
`data.table` format using `convert_se_assay_to_dt` function:

``` r
library(kableExtra)
se <- mae[["single-agent"]]
head(convert_se_assay_to_dt(se, "Metrics"))
#>                          rId                                        cId
#>                       <char>                                     <char>
#> 1: G00002_G00002_unknown_168 CL00011_CL00011_unknown_unknown_unknown_NA
#> 2: G00002_G00002_unknown_168 CL00011_CL00011_unknown_unknown_unknown_NA
#> 3: G00004_G00004_unknown_168 CL00011_CL00011_unknown_unknown_unknown_NA
#> 4: G00004_G00004_unknown_168 CL00011_CL00011_unknown_unknown_unknown_NA
#> 5: G00011_G00011_unknown_168 CL00011_CL00011_unknown_unknown_unknown_NA
#> 6: G00011_G00011_unknown_168 CL00011_CL00011_unknown_unknown_unknown_NA
#>    normalization_type    x_mean      x_AOC x_AOC_range      x_max  x_sd_avg
#>                <char>     <num>      <num>       <num>      <num>     <num>
#> 1:                 GR 0.7420679 0.25793215  0.25820178  0.3065500 0.7276889
#> 2:                 RV 0.9157913 0.08420865  0.05733832  0.4225500 0.8794050
#> 3:                 GR 0.5092443 0.49075566  0.48159819 -0.4177500 0.5983619
#> 4:                 RV 0.6675856 0.33241443  0.32656451  0.0260500 0.7335509
#> 5:                 GR 0.2600750 0.73992500          NA  0.2600750 0.3936048
#> 6:                 RV 0.3225188 0.67748125          NA  0.3225188 0.2540203
#>    N_conc maxlog10Concentration        ec50      xc50         h        r2
#>     <int>                 <num>       <num>     <num>     <num>     <num>
#> 1:      9              1.000000 100.0000000 4.1712724 0.2918356 0.7732475
#> 2:      9              1.000000   5.7741811 7.4683485 1.3311221 0.9199573
#> 3:      9              1.000000   0.5757493 0.3199532 1.1597048 0.9858751
#> 4:      9              1.000000   0.4793539 0.4942034 2.9149107 0.9751992
#> 5:      1             -0.823909          NA      -Inf        NA        NA
#> 6:      1             -0.823909          NA      -Inf        NA        NA
#>           rss         p_value   x_0       x_inf               fit_type
#>         <num>           <num> <num>       <num>                 <char>
#> 1: 0.06111735 0.0055517820959     1 -0.76364407 DRC3pHillFitModelFixS0
#> 2: 0.03159935 0.0001450862960     1  0.14499197 DRC3pHillFitModelFixS0
#> 3: 0.03576754 0.0000003349268     1 -0.48824612 DRC3pHillFitModelFixS0
#> 4: 0.04890734 0.0000024023028     1  0.04254419 DRC3pHillFitModelFixS0
#> 5:         NA              NA    NA          NA   DRCTooFewPointsToFit
#> 6:         NA              NA    NA          NA   DRCTooFewPointsToFit
#>    fit_message fit_source       fit_id Gnumber DrugName drug_moa Duration
#>         <char>     <char>       <char>  <char>   <char>   <char>    <num>
#> 1:                    gDR 7207b9e81092  G00002   G00002  unknown      168
#> 2:                    gDR 7207b9e81092  G00002   G00002  unknown      168
#> 3:                    gDR 7207b9e81092  G00004   G00004  unknown      168
#> 4:                    gDR 7207b9e81092  G00004   G00004  unknown      168
#> 5:                    gDR 7207b9e81092  G00011   G00011  unknown      168
#> 6:                    gDR 7207b9e81092  G00011   G00011  unknown      168
#>       clid CellLineName  Tissue parental_identifier subtype
#>     <char>       <char>  <char>              <char>  <char>
#> 1: CL00011      CL00011 unknown             unknown unknown
#> 2: CL00011      CL00011 unknown             unknown unknown
#> 3: CL00011      CL00011 unknown             unknown unknown
#> 4: CL00011      CL00011 unknown             unknown unknown
#> 5: CL00011      CL00011 unknown             unknown unknown
#> 6: CL00011      CL00011 unknown             unknown unknown
#>    ReferenceDivisionTime
#>                    <num>
#> 1:                    NA
#> 2:                    NA
#> 3:                    NA
#> 4:                    NA
#> 5:                    NA
#> 6:                    NA
```

## Appendix

Once the data is stored in the database, there are multiple ways to
visualize the data depending on the scientific needs. The primary method
to do is through our RShiny visualization tool ‘gDRviz’. Here, users can
search and select experiments present in the database, and use
downstream visualization modules to look at dose response curves,
heatmaps, etc.

## SessionInfo

``` r
sessionInfo()
#> R version 4.6.2 (2026-10-29)
#> Platform: x86_64-pc-linux-gnu
#> Running under: Ubuntu 26.04.1 LTS
#> 
#> Matrix products: default
#> BLAS:   /usr/lib/x86_64-linux-gnu/openblas-pthread/libblas.so.3 
#> LAPACK: /usr/lib/x86_64-linux-gnu/openblas-pthread/libopenblasp-r0.3.32.so;  LAPACK version 3.12.0
#> 
#> locale:
#>  [1] LC_CTYPE=C.UTF-8       LC_NUMERIC=C           LC_TIME=C.UTF-8       
#>  [4] LC_COLLATE=C.UTF-8     LC_MONETARY=C.UTF-8    LC_MESSAGES=C.UTF-8   
#>  [7] LC_PAPER=C.UTF-8       LC_NAME=C              LC_ADDRESS=C          
#> [10] LC_TELEPHONE=C         LC_MEASUREMENT=C.UTF-8 LC_IDENTIFICATION=C   
#> 
#> time zone: UTC
#> tzcode source: system (glibc)
#> 
#> attached base packages:
#> [1] stats     graphics  grDevices utils     datasets  methods   base     
#> 
#> other attached packages:
#> [1] kableExtra_1.4.1 gDR_1.13.26      gDRutils_1.13.40 gDRimport_1.13.6
#> [5] gDRcore_1.13.39  BiocStyle_2.43.1
#> 
#> loaded via a namespace (and not attached):
#>  [1] viridisLite_0.4.3           farver_2.1.2               
#>  [3] R.utils_2.13.0              fastmap_1.2.0              
#>  [5] BumpyMatrix_1.23.0          TH.data_1.1-5              
#>  [7] digest_0.6.39               lifecycle_1.0.5            
#>  [9] survival_3.8-12             magrittr_2.0.5             
#> [11] compiler_4.6.2              rlang_1.3.0                
#> [13] sass_0.5.0                  drc_4.0-0                  
#> [15] tools_4.6.2                 plotrix_3.8-16             
#> [17] yaml_2.3.12                 data.table_1.18.6.1        
#> [19] knitr_1.52                  lambda.r_1.2.6             
#> [21] S4Arrays_1.15.5             DelayedArray_0.41.0        
#> [23] xml2_1.6.0                  RColorBrewer_1.1-3         
#> [25] multcomp_1.4-32             abind_1.4-8                
#> [27] BiocParallel_1.49.2         purrr_1.3.0                
#> [29] BiocGenerics_0.61.1         desc_1.4.3                 
#> [31] R.oo_1.27.1                 grid_4.6.2                 
#> [33] stats4_4.6.2                scales_1.4.0               
#> [35] gtools_3.9.5                MASS_7.3-66                
#> [37] MultiAssayExperiment_1.41.2 SummarizedExperiment_1.45.0
#> [39] mvtnorm_1.5-0               cli_3.6.6                  
#> [41] rmarkdown_2.33              ragg_1.6.0                 
#> [43] generics_0.1.4              otel_0.3.0                 
#> [45] rstudioapi_0.19.0           readxl_1.6.0               
#> [47] cachem_1.1.0                stringr_1.6.0              
#> [49] splines_4.6.2               assertthat_0.2.1           
#> [51] parallel_4.6.2              BiocManager_1.30.28        
#> [53] formatR_1.14                cellranger_1.1.0           
#> [55] XVector_0.55.0              matrixStats_1.6.0          
#> [57] vctrs_0.7.4                 sandwich_3.1-3             
#> [59] Matrix_1.7-6                jsonlite_2.1.0             
#> [61] carData_3.0-6               bookdown_0.48              
#> [63] car_3.1-5                   IRanges_2.49.0             
#> [65] S4Vectors_0.53.1            Formula_1.2-6              
#> [67] systemfonts_1.3.6           testthat_3.3.2             
#> [69] jquerylib_0.1.4             rio_1.3.1                  
#> [71] rematch_2.0.0               glue_1.8.1                 
#> [73] pkgdown_2.2.1               codetools_0.2-20           
#> [75] stringi_1.8.9               futile.logger_1.4.9        
#> [77] GenomicRanges_1.67.0        tibble_3.3.1               
#> [79] pillar_1.11.1               htmltools_0.5.9            
#> [81] Seqinfo_1.5.0               brio_1.1.5                 
#> [83] R6_2.6.1                    textshaping_1.1.0          
#> [85] evaluate_1.0.5              lattice_0.23-1             
#> [87] Biobase_2.75.1              futile.options_1.0.1       
#> [89] R.methodsS3_1.8.2           backports_1.5.1            
#> [91] bslib_0.12.0                svglite_2.3.0              
#> [93] SparseArray_1.15.0          checkmate_2.3.4            
#> [95] xfun_0.64                   zoo_1.9-1                  
#> [97] fs_2.1.0                    MatrixGenerics_1.27.0      
#> [99] pkgconfig_2.0.3
```
