# check=skip=UndefinedVar
# naturecons/wtw-data-prep: the pipeline (R/__pipeline__.R) with R 4.4.1 and
# the renv.lock packages, run against a mounted project settings file.
#
#   bash:
#     GITHUB_PAT=$(gh auth token) \
#       docker build --secret id=GITHUB_PAT,env=GITHUB_PAT -t naturecons/wtw-data-prep .
#   PowerShell:
#     $env:GITHUB_PAT = gh auth token
#     docker build --secret id=GITHUB_PAT,env=GITHUB_PAT -t naturecons/wtw-data-prep .
#
# The pipeline reads setup.toml from its working directory, /app, or the
# project settings file given as the argument after the image name. Mount
# it, with the project and NAT_DATA folders. Paths in the project settings
# file are paths inside the container, for example:
#
#   [local]
#   project_dir = "/project"
#   natdata_dir = "/natdata"
#
#   bash:
#     docker run --rm \
#       -v /path/to/setup.toml:/app/setup.toml:ro \
#       -v /path/to/project:/project \
#       -v /path/to/NAT_DATA:/natdata \
#       naturecons/wtw-data-prep
#   PowerShell:
#     docker run --rm `
#       -v C:\path\to\setup.toml:/app/setup.toml:ro `
#       -v C:\path\to\project:/project `
#       -v C:\path\to\NAT_DATA:/natdata `
#       naturecons/wtw-data-prep
#
# or, with another project settings file (here configs/national.toml):
#
#   bash:
#     docker run --rm \
#       -v /path/to/configs:/config:ro \
#       -v /path/to/project:/project \
#       -v /path/to/NAT_DATA:/natdata \
#       naturecons/wtw-data-prep /config/national.toml
#   PowerShell:
#     docker run --rm `
#       -v C:\path\to\configs:/config:ro `
#       -v C:\path\to\project:/project `
#       -v C:\path\to\NAT_DATA:/natdata `
#       naturecons/wtw-data-prep /config/national.toml
FROM rocker/r-ver:4.4.1

## install R package dependencies (sf, terra, exactextractr, units, s2,
## igraph, fs), from Ubuntu's own packages (GDAL 3.4.1). cmake builds s2's
## bundled Abseil.
RUN apt-get update && apt-get install -y \
      cmake \
      libuv1-dev \
      libcurl4-gnutls-dev \
      libssl-dev \
      libxml2-dev \
      libudunits2-dev \
      libgdal-dev \
      libgeos-dev \
      libproj-dev \
      libglpk-dev \
      libgmp3-dev \
      zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

## install R packages: renv.lock into the site library (no renv project, so
## the pipeline runs without renv, and setup() finds every package it checks
## for). renv's cache is a build cache mount, kept between builds (not in the
## image), so packages already downloaded or built are reused; packages are
## copied from it, not symlinked.
ENV RENV_CONFIG_CACHE_SYMLINKS=FALSE
RUN mkdir /renv
COPY renv.lock /renv/renv.lock
RUN --mount=type=cache,target=/root/.cache/R/renv \
    --mount=type=secret,id=GITHUB_PAT,env=GITHUB_PAT \
    cd /renv && \
    Rscript -e 'install.packages("renv")' && \
    Rscript -e 'options(timeout = 600); renv::restore(lockfile = "renv.lock", library = .libPaths()[1], prompt = FALSE)'

## install pipeline: it sources R/ and reads setup.toml relative to /app
WORKDIR /app
COPY R /app/R

## run pipeline: an argument is the project settings file (default
## setup.toml)
ENTRYPOINT ["Rscript", "R/__pipeline__.R"]
