"""The script tools of wtw-utils.atbx, run as scripts with their parameters
in the toolbox's order. See conftest.py for the fixtures."""

import os

import pytest

arcpy = pytest.importorskip("arcpy")

from conftest import rect, read_field, run_tool, write_features  # noqa: E402


def cells(shp, field):
    """(xmin, ymin, field) of each feature, sorted, coordinates rounded to m."""
    with arcpy.da.SearchCursor(shp, ["SHAPE@", field]) as cursor:
        return sorted(
            (round(s.extent.XMin), round(s.extent.YMin), round(v, 6))
            for s, v in cursor
        )


def write_csv(folder, name, rows):
    import pandas as pd
    path = os.path.join(folder, name)
    pd.DataFrame(rows).to_csv(path, index=False)
    return path


# --- 00 Create Custom Grid ---------------------------------------------------

@pytest.fixture
def aoi(folder):
    # 2.4 x 1.4 km: overlaps 3 x 2 cells of a 1 km grid aligned to its corner
    return write_features(folder, "aoi.shp", "POLYGON", [rect(100, 100, 2500, 1500)])


def test_custom_grid_nested_keeps_cells_within_the_aoi(folder, aoi):
    run_tool("create_custom_grid.py", aoi, 1, "km", "true", folder)

    assert cells(os.path.join(folder, "vgrid_1km.shp"), "Area_km2") == [
        (100, 100, 1.0), (1100, 100, 1.0)
    ]
    r = arcpy.Raster(os.path.join(folder, "rgrid_1km.tif"))
    assert (r.meanCellWidth, r.width, r.height) == (1000, 2, 1)
    assert (r.extent.XMin, r.extent.YMin) == (100, 100)
    assert (r.minimum, r.maximum) == (1, 1)


def test_custom_grid_ha_cells(folder, aoi):
    run_tool("create_custom_grid.py", aoi, 25, "ha", "true", folder)

    grid = cells(os.path.join(folder, "vgrid_25ha.shp"), "Area_ha")
    # 500 m cells: 4 x 2 within the AOI
    assert len(grid) == 8
    assert {g[2] for g in grid} == {25.0}
    assert arcpy.Raster(os.path.join(folder, "rgrid_25ha.tif")).meanCellWidth == 500


@pytest.mark.xfail(
    strict=True,
    reason="the fishnet starts one cell outside the AOI's extent, so a grid "
    "line lies on its west and south edges, and INTERSECT also selects the "
    "column and row of cells that only touch it",
)
def test_custom_grid_intersect_keeps_cells_overlapping_the_aoi(folder, aoi):
    run_tool("create_custom_grid.py", aoi, 1, "km", "false", folder)

    grid = cells(os.path.join(folder, "vgrid_1km.shp"), "Area_km2")
    assert [g[:2] for g in grid] == [
        (100, 100), (100, 1100), (1100, 100), (1100, 1100),
        (2100, 100), (2100, 1100),
    ]


# --- 01a Extract Vector to Polygon -------------------------------------------

def test_extract_vector_single(planning_units, polygons):
    run_tool(
        "extract_vector_to_polygon.py",
        planning_units, "single", polygons, "ha", "habitat",
    )
    assert read_field(planning_units, "habitat") == {1: 25.0, 2: 40.0}


def test_extract_vector_csv(folder, planning_units, polygons, lines, points,
                            raster):
    csv = write_csv(folder, "dataprep.csv", [
        {"datatype": "vector", "conversion_ready_input": polygons,
         "short_name": "habitat", "unit": "km2"},
        {"datatype": "vector", "conversion_ready_input": lines,
         "short_name": "rivers", "unit": "km"},
        {"datatype": "vector", "conversion_ready_input": points,
         "short_name": "sites", "unit": "count"},
        # raster rows are left to 01b
        {"datatype": "raster", "conversion_ready_input": raster,
         "short_name": "not_me", "unit": "ha"},
    ])
    run_tool(
        "extract_vector_to_polygon.py", planning_units, "csv", "", "", "", csv
    )

    assert read_field(planning_units, "habitat") == pytest.approx({1: 0.25, 2: 0.4})
    assert read_field(planning_units, "rivers") == pytest.approx({1: 0.8, 2: 0.7})
    assert read_field(planning_units, "sites") == {1: 3.0, 2: 1.0}
    fields = [f.name for f in arcpy.ListFields(planning_units)]
    assert "not_me" not in fields


# --- 01b Extract Raster to Polygon -------------------------------------------

@pytest.fixture
def exactextract():
    return pytest.importorskip("exactextract")


def test_extract_raster_single(exactextract, planning_units, raster):
    run_tool(
        "extract_raster_to_polygon.py",
        planning_units, "single", raster, "mean", "", "rmean",
    )
    assert read_field(planning_units, "rmean") == {1: 1.5, 2: 3.0}


def test_extract_raster_single_area(exactextract, planning_units, raster):
    run_tool(
        "extract_raster_to_polygon.py",
        planning_units, "single", raster, "area", 1, "one_ha",
    )
    assert read_field(planning_units, "one_ha") == {1: 50.0, 2: 0.0}


def test_extract_raster_csv(exactextract, folder, planning_units, raster,
                            polygons):
    csv = write_csv(folder, "dataprep.csv", [
        {"datatype": "raster", "conversion_ready_input": raster,
         "short_name": "rsum", "stat": "sum", "cell_value": None},
        {"datatype": "raster", "conversion_ready_input": raster,
         "short_name": "three_ha", "stat": "area", "cell_value": 3},
        # vector rows are left to 01a
        {"datatype": "vector", "conversion_ready_input": polygons,
         "short_name": "not_me", "stat": "", "cell_value": None},
    ])
    run_tool(
        "extract_raster_to_polygon.py",
        planning_units, "csv", "", "", "", "", csv,
    )

    assert read_field(planning_units, "rsum") == {1: 150.0, 2: 300.0}
    assert read_field(planning_units, "three_ha") == {1: 0.0, 2: 100.0}
    fields = [f.name for f in arcpy.ListFields(planning_units)]
    assert "not_me" not in fields


# --- 02 Rasterize Columns ----------------------------------------------------

def test_rasterize_columns_csv(folder, raster):
    pu = write_features(
        folder, "pu_values.shp", "POLYGON",
        [rect(0, 0, 1000, 1000), rect(1000, 0, 2000, 1000)],
        fields=[("carbon", "DOUBLE", [1.5, 3.0]), ("habitat", "DOUBLE", [25, 40])],
    )
    out = os.path.join(folder, "out")
    os.makedirs(out)
    csv = write_csv(folder, "dataprep.csv", [
        {"short_name": "carbon", "tif_output": os.path.join(out, "carbon.tif")},
        # .tif is added when left off
        {"short_name": "habitat", "tif_output": os.path.join(out, "habitat")},
    ])
    run_tool("rasterize_columns.py", pu, raster, "csv", csv, out)

    import numpy as np
    for name, left, right in [("carbon", 1.5, 3.0), ("habitat", 25, 40)]:
        r = arcpy.Raster(os.path.join(out, f"{name}.tif"))
        # snapped to the planning-unit raster's 100 m cells
        assert (r.meanCellWidth, r.width, r.height) == (100, 20, 10)
        a = arcpy.RasterToNumPyArray(r)
        assert np.allclose(a[:, :10], left) and np.allclose(a[:, 10:], right)
