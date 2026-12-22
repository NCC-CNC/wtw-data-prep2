# Where To Work Data Prep (wtw-data-prep2)
R pipeline for generating WTW projects, supported by a custom ArcGIS toolbox
for including regional data.

**Refer to the Where To Work Data Prep Manual for complete instructions.**

#### Hardware Dependencies
-	Windows 11.
- It is recommended to have at least 16 GB of RAM.
- It is recommended to have adequate local storage. Required space varies based on the number of active projects, the size of each WTW project, and the number of spatial layers included.

#### Software Dependencies
- **R version 4.4.1**:   
The R version currently used to run the WTW web application. 
It is recommended to install R directly on the C: drive.
- **RStudio**:   
Recommended IDE for running and editing R scripts.
- **Rtools 4.4**:  
Required for building and installing R packages from source. It is recommended to install Rtools directly on the C: drive.
- **constechr**:  
NCC's shared ConsTech R package ([NCC-CNC/constechr](https://github.com/NCC-CNC/constechr)),
used for the planning unit grid and national data extraction. It is installed from GitHub
with the other R packages; see [R packages (renv)](#r-packages-renv).
- **ArcGIS Pro 3.x**:   
Used for displaying layers and running custom ArcGIS script tools. The toolbox is
tested with Pro 3.7.1. It needs a Python environment with exactextract installed;
see [ArcGIS toolbox Python environment](#arcgis-toolbox-python-environment).
- **Git**:   
For version control and managing code repositories.
- **Personal GitHub account**:   
Needed to clone and sync IT managed GitHub repos locally.

#### R packages (renv)
The R packages the pipeline uses, including constechr, are pinned in `renv.lock`.
Opening the repo in RStudio, or starting R in the repo folder, activates
[renv](https://rstudio.github.io/renv/), which keeps the packages in a library
for this project instead of your own. Once after cloning, and again whenever a
pull changes `renv.lock`, run:

```r
renv::restore()
```

The first restore downloads every package, takes several minutes, and needs
internet access to CRAN and github.com. `00_setup.R` still installs any package
that is missing, into the project library.

To change a package version, install it with `renv::install()` and run
`renv::snapshot()`, then commit `renv.lock`. Keep the constechr tag in
`DESCRIPTION` and `00_setup.R` in step with the lockfile.

#### Output formats
`setup.toml` `[local]` `output_format` chooses what the pipeline builds:

- `"standard"` (the default if the setting is missing): the web WTW project
  (`-configs.yaml`, `-spatial.tif`, `-attribute.csv.gz`, `-boundary.csv.gz` in
  the project's `wtw` folder). Needs an AOI (`aoi_shp`).
- `"sparse"`: sparse matrix inputs for scripted WTW workflows (prioritizr or
  wheretowork's solver run from a script), for an AOI or for all of Canada.
  The layers, names, values, goals and metadata are the same as the standard
  format's for the same AOI; only how they are stored differs. Step 03 writes
  one sparse matrix per layer group to `rij/` instead of TIFs, and step 05
  writes the final inputs to the project's `wtw` folder:

  | File | Contents |
  |---|---|
  | `species/<group>.rds`, `<type>_<folder>.rds` | one sparse matrix (`dgCMatrix`, layers x planning units) per layer group |
  | `layers.csv` | one row per layer: its matrix `file` and `row`, `name`, `type`, `theme`, `goal` and statistics; `unique(file)` lists the matrices. Display fields (names, legends, colours) stay in `wtw/metadata/wtw-metadata.csv`, joined on `metadata_file` |
  | `boundary.rds` | boundary matrix, metres |
  | `planning_units.tif`, `pu_cells.rds` | planning-unit ids, and their `_1km/idx.tif` cell numbers |
  | `dropped_layers.csv` | layers with no values, left out |

  For national inputs, set `aoi_shp = ""` (or leave it out): step 02 is
  skipped, and every cell of NAT_DATA's `_1km/idx.tif` with data is a planning
  unit. The standard format can't be built nationally, so it stops without an
  AOI.

```toml
[local]
output_format = "sparse"
aoi_shp = ""
```

A national run takes a few minutes and needs about 20 GB of RAM (the largest
species file, `ncc_sdm`, sets the peak). The format is described in
constechr's `docs/design/02_sparse-wtw-inputs.md`.

#### Changing goals
Goals come from the `Goal` column of `wtw/metadata/wtw-metadata.csv`, which
step 04 writes: the species goal from `WTW_NAT_SPECIES_METADATA.xlsx` for
species layers, `0.2` for habitat layers, and blank for other layers. In
either format, to change them, edit `Goal` (a number between 0 and 1, or
blank) and re-run only the `# 05` chunk of `__pipeline__.R`. Re-running step
04 rewrites `wtw-metadata.csv`, so your edits are lost.

- Standard: the goals are the initial goals in `-configs.yaml`, and users can
  change them in the app.
- Sparse: the goals are only in the `goal` column of `wtw/layers.csv`
  (themes; blank for other layers), and nothing applies them. The script
  using the sparse inputs must read them and set its targets, e.g. as
  relative targets in prioritizr. Other app settings in `-configs.yaml`
  (goal limits, weight factors, whether includes are mandatory) are not in
  the sparse inputs; the script sets them. A `Goal` that is not a number
  stops step 05.

#### Project settings
The project settings file is `setup.toml`, or another file with the same
`[local]` and `[wtw]` tables. The pipeline reads `setup.toml` in the repo
root. To use another project settings file, for example one per project,
give its path when running the pipeline from a terminal in the repo root:

```
Rscript R/__pipeline__.R configs/national.toml
```

A relative path is from the repo root. Sourcing `__pipeline__.R` in R always
uses `setup.toml`.

#### Docker
The image `naturecons/wtw-data-prep` runs the whole pipeline
(`__pipeline__.R`) with R 4.4.1 and the `renv.lock` packages, against a
mounted project settings file. Each release from v2.0.0 is on Docker Hub,
tagged with its version and `latest`:

```
docker pull naturecons/wtw-data-prep:2.0.0
```

To build it yourself from the `Dockerfile`, from the repo root, for example
in bash:

```
GITHUB_PAT=$(gh auth token) \
  docker build --secret id=GITHUB_PAT,env=GITHUB_PAT -t naturecons/wtw-data-prep .
```

or in PowerShell:

```powershell
$env:GITHUB_PAT = gh auth token
docker build --secret id=GITHUB_PAT,env=GITHUB_PAT -t naturecons/wtw-data-prep .
```

The GitHub token is passed as a build secret, so it is not stored in the
image. renv uses it to download constechr from GitHub, which can fail
without one. It needs no scopes. The token is optional; without it, the
build still runs, unauthenticated:

```
docker build -t naturecons/wtw-data-prep .
```

renv's package cache is kept between builds as a Docker build cache, so a
rebuild after a failed download reuses the packages that already
downloaded or built. `docker builder prune` clears it.

To run it, mount the project settings file, the project folder and
NAT_DATA. Paths in the project settings file are paths inside the
container:

```toml
[local]
project_dir = "/project"
natdata_dir = "/natdata"
```

The image reads `/app/setup.toml`, for example in PowerShell:

```powershell
docker run --rm `
  -v C:\path\to\setup.toml:/app/setup.toml:ro `
  -v C:\path\to\project:/project `
  -v C:\path\to\NAT_DATA:/natdata `
  naturecons/wtw-data-prep
```

or in bash:

```
docker run --rm \
  -v /path/to/setup.toml:/app/setup.toml:ro \
  -v /path/to/project:/project \
  -v /path/to/NAT_DATA:/natdata \
  naturecons/wtw-data-prep
```

or the project settings file given after the image name, here
`C:\path\to\configs\national.toml`, in PowerShell:

```powershell
docker run --rm `
  -v C:\path\to\configs:/config:ro `
  -v C:\path\to\project:/project `
  -v C:\path\to\NAT_DATA:/natdata `
  naturecons/wtw-data-prep /config/national.toml
```

or in bash:

```
docker run --rm \
  -v /path/to/configs:/config:ro \
  -v /path/to/project:/project \
  -v /path/to/NAT_DATA:/natdata \
  naturecons/wtw-data-prep /config/national.toml
```

In PowerShell, the backtick (`` ` ``) at the end of a line continues the
command; in bash, the backslash does. To write the command on one line,
leave them out.

Docker's memory limit must allow the run: a national sparse run needs about
20 GB (see [Output formats](#output-formats)). With Docker Desktop on
Windows, the limit is that of WSL 2, set in `.wslconfig`. The image runs
every step, so to re-run only step 05 after
[changing goals](#changing-goals), run the `# 05` chunk of `__pipeline__.R`
in R instead.

#### Data Dependencies
- NAT_DATA bundle (S:\CONS_TECH\PRZ\DATA\NAT_DATA\__VERSIONS__) 
- Conversion-ready regional vector/raster layers
- Area of Interest (AOI) shapefile polygon (several features are dissolved into one area)

#### Tests
The R pipeline has tests in `tests/testthat`, which build small synthetic data at run
time. After `renv::restore()`, from the repo root, run:

```r
testthat::test_dir("tests/testthat")
```

or, from a terminal, `Rscript tests/testthat.R`. GitHub Actions runs them on Windows
with the packages in `renv.lock` for every push to `main` or `dev` and every pull
request (`.github/workflows/R-tests.yaml`).

The toolbox's Python tools have tests in `wtw-utils/tests`. They need arcpy, so they
are not run by GitHub Actions; run them by hand before changing the toolbox. From
**ArcGIS > Python Command Prompt**, with an environment that has exactextract (see
[ArcGIS toolbox Python environment](#arcgis-toolbox-python-environment)) active,
from the repo root:

```
python -m pytest wtw-utils/tests
```

They take a minute or two, as each tool run starts arcpy. Without exactextract, the
raster extraction tests are skipped. Tests marked `XFAIL` are known bugs; they
report `XPASS(strict)` and fail once the bug is fixed, so remove their
`xfail` mark then.

#### ArcGIS toolbox Python environment
The toolbox uses only Python and arcpy; R is not required. `01b Extract Raster to
Polygon` uses the [exactextract](https://pypi.org/project/exactextract/) Python
package, which is not included in Pro's default `arcgispro-py3` environment (and
that environment cannot be modified). Each user needs to set up a cloned
environment with exactextract installed, once per Pro installation:

1. Close ArcGIS Pro.
2. From the Start menu, open **ArcGIS > Python Command Prompt** and run:

   ```
   conda create --clone arcgispro-py3 --name wtw-data-prep
   activate wtw-data-prep
   pip install exactextract --no-deps
   ```

   Cloning can take several minutes and goes quiet near the end; wait for
   `Executing transaction: done` before running the next command. pip installs
   the exactextract build that matches your Pro's Python version.
3. Open ArcGIS Pro, go to **Project > Package Manager**, set **Active Environment**
   to `wtw-data-prep`, and restart Pro.

A clone can need 20 GB or more of free space, depending on what the default
environment contains (e.g. the deep learning packages). If you don't have that
space, use the [user folder install](#alternative-user-folder-install-limited-disk-space)
instead.

The tool's first message shows the exactextract version and location it is using,
e.g. `Using exactextract 0.3.0 (C:\Users\...\envs\wtw-data-prep\...)`. If exactextract cannot
be loaded, the tool reports the active environment and Python version.

Use `pip install --no-deps` rather than `conda install`, which can replace Pro's
numpy or GDAL and break arcpy.

**After upgrading ArcGIS Pro**, the cloned environment still contains the old
Pro's packages and may no longer work. Delete it and repeat the steps above:

```
conda env remove --name wtw-data-prep
```

##### Alternative: user folder install (limited disk space)
Where disk space is restricted, such as on AVD, where conda environments are
stored on a profile disk of about 30 GB, install
exactextract into your Python user folder instead of cloning. It needs a few MB
and no admin rights, and the toolbox loads it with Pro's default environment.

1. Close ArcGIS Pro.
2. From the Start menu, open **ArcGIS > Python Command Prompt** (leave the
   default `arcgispro-py3` environment active) and run:

   ```
   python -m pip install --user exactextract --no-deps
   ```

   This installs exactextract into `%APPDATA%\Python\Python3xx\site-packages`.
3. Open ArcGIS Pro. No environment change is needed.

The tool's first message should show a location under
`AppData\Roaming\Python\Python3xx`. The user folder is shared by every Python of
that version, so don't `pip install --user` other packages such as numpy or GDAL;
a second copy can break arcpy. If a cloned environment with exactextract is
active, its copy is used first.

**After upgrading ArcGIS Pro** to a version with a new Python (e.g. 3.13 to 3.14),
the user folder changes. Run the pip command above again.

If an earlier clone failed partway (e.g. `No space left on device`), delete the
`wtw-data-prep` folder in `%LOCALAPPDATA%\ESRI\conda\envs` and run `conda clean
--all` to recover the space.
