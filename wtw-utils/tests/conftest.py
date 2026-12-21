"""Shared fixtures for the wtw-utils tests.

These tests need arcpy, so they are run by hand with an ArcGIS Pro Python,
not in CI. Use an environment with exactextract (see the README's ArcGIS
toolbox Python environment), from the repo root:

    "%LOCALAPPDATA%\\ESRI\\conda\\envs\\wtw-data-prep\\python.exe" -m pytest wtw-utils/tests

or from ArcGIS > Python Command Prompt with that environment active:

    python -m pytest wtw-utils/tests

Without arcpy every test is skipped; without exactextract only the raster
extraction tests are. The script tools read their parameters with
arcpy.GetParameterAsText(), which outside Pro returns the command-line
arguments, so the tools are run as scripts with their parameters in order.

Fixture layout, in NAD83 / Canada Atlas Lambert (EPSG:3978), metres:

    planning units (pu.shp): A = x 0-1000, B = x 1000-2000, both y 0-1000
    raster (raster.tif, 100 m cells): 1 for x < 500, 2 for 500-1000,
        3 for 1000-2000
    polygons (poly.shp): x 500-1800, y 0-500 -> A 25 ha, B 40 ha
    lines (line.shp): y 500, x 200-1700 -> A 800 m, B 700 m
    points (point.shp): 3 in A, 1 in B
"""

import os
import subprocess
import sys

import pytest

# Each test module skips itself without arcpy (pytest.importorskip() here
# would be a collection error, not a skip)
try:
    import arcpy
except ImportError:
    arcpy = None

UTILS_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if UTILS_DIR not in sys.path:
    sys.path.insert(0, UTILS_DIR)

SR = arcpy.SpatialReference(3978) if arcpy else None


def rect(xmin, ymin, xmax, ymax):
    pts = [(xmin, ymin), (xmax, ymin), (xmax, ymax), (xmin, ymax), (xmin, ymin)]
    return arcpy.Polygon(arcpy.Array([arcpy.Point(*p) for p in pts]), SR)


def write_features(folder, name, geometry_type, shapes, fields=()):
    """Writes a shapefile of `shapes`, with extra `fields` as (name, type,
    values) and returns its path."""
    fc = arcpy.management.CreateFeatureclass(
        folder, name, geometry_type, spatial_reference=SR
    )[0]
    for field_name, field_type, _ in fields:
        arcpy.management.AddField(fc, field_name, field_type)
    names = ["SHAPE@"] + [f[0] for f in fields]
    with arcpy.da.InsertCursor(fc, names) as cursor:
        for i, shape in enumerate(shapes):
            cursor.insertRow([shape] + [f[2][i] for f in fields])
    return fc


def read_field(fc, field, key="WTWID"):
    """A {key: value} dict of a feature class's field."""
    with arcpy.da.SearchCursor(fc, [key, field]) as cursor:
        return {k: v for k, v in cursor}


def run_tool(script, *params):
    """Runs a wtw-utils script tool with its parameters, in order. Fails the
    test with the tool's output if it errors."""
    result = subprocess.run(
        [sys.executable, os.path.join(UTILS_DIR, script)]
        + [str(p) for p in params],
        capture_output=True, text=True,
    )
    assert result.returncode == 0, result.stdout + result.stderr
    return result


@pytest.fixture
def folder(tmp_path):
    return str(tmp_path)


@pytest.fixture
def planning_units(folder):
    """Two 1 km planning units, A then B, as given to the script tools."""
    return write_features(
        folder, "pu.shp", "POLYGON",
        [rect(0, 0, 1000, 1000), rect(1000, 0, 2000, 1000)],
    )


@pytest.fixture
def planning_units_ids(planning_units):
    """The planning units with WTWID set as the script tools set it before
    calling the helpers: A is 1, B is 2."""
    fc = planning_units
    arcpy.management.AddField(fc, "WTWID", "LONG")
    with arcpy.da.UpdateCursor(fc, ["WTWID"]) as cursor:
        for i, row in enumerate(cursor, start=1):
            cursor.updateRow([i])
    return fc


@pytest.fixture
def polygons(folder):
    return write_features(folder, "poly.shp", "POLYGON", [rect(500, 0, 1800, 500)])


@pytest.fixture
def lines(folder):
    line = arcpy.Polyline(
        arcpy.Array([arcpy.Point(200, 500), arcpy.Point(1700, 500)]), SR
    )
    return write_features(folder, "line.shp", "POLYLINE", [line])


@pytest.fixture
def points(folder):
    xy = [(100, 100), (300, 700), (900, 900), (1500, 500)]
    return write_features(
        folder, "point.shp", "POINT",
        [arcpy.PointGeometry(arcpy.Point(*p), SR) for p in xy],
    )


@pytest.fixture
def raster(folder):
    """A 10 x 20 raster of 100 m cells over both planning units (see the
    module docstring), as a GeoTIFF."""
    import numpy as np

    cols = np.arange(20)
    values = np.where(cols < 5, 1, np.where(cols < 10, 2, 3)).astype("int32")
    array = np.tile(values, (10, 1))
    r = arcpy.NumPyArrayToRaster(array, arcpy.Point(0, 0), 100, 100)
    path = os.path.join(folder, "raster.tif")
    r.save(path)
    arcpy.management.DefineProjection(path, SR)
    return path
