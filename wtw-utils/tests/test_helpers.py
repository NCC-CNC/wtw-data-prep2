"""The helper modules the script tools call: fct_conversion_props,
fct_vector_pull and fct_extract_raster. See conftest.py for the fixtures."""

import pytest

arcpy = pytest.importorskip("arcpy")

from conftest import read_field  # noqa: E402


@pytest.fixture(autouse=True)
def tool_environment():
    """The environment the script tools set before calling the helpers:
    vector_pull() writes memory/i on every call."""
    arcpy.env.overwriteOutput = True
    yield
    arcpy.management.Delete("memory")


# --- fct_conversion_props ----------------------------------------------------

@pytest.mark.parametrize("unit, expected", [
    ("m2", ["SHAPE@AREA", 1]),
    ("ha", ["SHAPE@AREA", 10000]),
    ("km2", ["SHAPE@AREA", 1000000]),
])
def test_conversion_props_polygon(polygons, unit, expected):
    import fct_conversion_props as cp
    assert cp.conversion_props(polygons, unit) == expected


@pytest.mark.parametrize("unit, expected", [
    ("m", ["SHAPE@LENGTH", 1]),
    ("km", ["SHAPE@LENGTH", 1000]),
])
def test_conversion_props_polyline(lines, unit, expected):
    import fct_conversion_props as cp
    assert cp.conversion_props(lines, unit) == expected


def test_conversion_props_point_count(points):
    import fct_conversion_props as cp
    assert cp.conversion_props(points, "count") == ["SHAPE@XY", 1]


@pytest.mark.parametrize("fixture, unit", [
    ("polygons", "km"), ("polygons", "count"), ("lines", "ha"),
])
def test_conversion_props_unsupported_unit(request, fixture, unit):
    import fct_conversion_props as cp
    with pytest.raises(ValueError, match="unsupported"):
        cp.conversion_props(request.getfixturevalue(fixture), unit)


@pytest.fixture
def multipoints(folder):
    from conftest import SR, write_features
    shape = arcpy.Multipoint(
        arcpy.Array([arcpy.Point(100, 100), arcpy.Point(1500, 500)]), SR
    )
    return write_features(folder, "multipoint.shp", "MULTIPOINT", [shape])


def test_conversion_props_point_needs_count(points):
    import fct_conversion_props as cp
    with pytest.raises(ValueError, match="unsupported"):
        cp.conversion_props(points, "ha")


@pytest.mark.parametrize("unit", ["count", "ha"])
def test_conversion_props_multipoint_unsupported(multipoints, unit):
    # vector_pull() would count each multipoint feature once per planning
    # unit, not each of its points
    import fct_conversion_props as cp
    assert arcpy.Describe(multipoints).shapeType == "Multipoint"
    with pytest.raises(ValueError, match="unsupported"):
        cp.conversion_props(multipoints, unit)


# --- fct_vector_pull ---------------------------------------------------------

@pytest.mark.parametrize("fixture, unit, expected", [
    ("polygons", "ha", {1: 25.0, 2: 40.0}),
    ("polygons", "km2", {1: 0.25, 2: 0.4}),
    ("lines", "m", {1: 800.0, 2: 700.0}),
    ("lines", "km", {1: 0.8, 2: 0.7}),
    ("points", "count", {1: 3.0, 2: 1.0}),
])
def test_vector_pull(request, planning_units_ids, fixture, unit, expected):
    import fct_vector_pull as vp
    vp.vector_pull(
        vector=request.getfixturevalue(fixture),
        polygon=planning_units_ids,
        col_name="x",
        unit=unit,
    )
    assert read_field(planning_units_ids, "x") == pytest.approx(expected)


def test_vector_pull_no_overlap_is_zero(folder, planning_units_ids):
    from conftest import rect, write_features
    import fct_vector_pull as vp
    # only overlaps planning unit A
    vector = write_features(folder, "a_only.shp", "POLYGON", [rect(0, 0, 100, 100)])
    vp.vector_pull(vector, planning_units_ids, "x", "ha")
    assert read_field(planning_units_ids, "x") == {1: 1.0, 2: 0.0}


# --- fct_extract_raster ------------------------------------------------------

@pytest.fixture
def er():
    pytest.importorskip("exactextract")
    import fct_extract_raster
    return fct_extract_raster


@pytest.mark.parametrize("stat, expected", [
    ("mean", {1: 1.5, 2: 3.0}),
    ("sum", {1: 150.0, 2: 300.0}),
    ("min", {1: 1.0, 2: 3.0}),
    ("max", {1: 2.0, 2: 3.0}),
    ("median", {1: 1.5, 2: 3.0}),
    ("var", {1: 0.25, 2: 0.0}),
])
def test_extract_raster_stats(er, planning_units_ids, raster, stat, expected):
    assert er.extract_raster(planning_units_ids, raster, stat) == pytest.approx(
        expected
    )


def test_extract_raster_area_of_a_value_in_ha(er, planning_units_ids, raster):
    assert er.extract_raster(planning_units_ids, raster, "area", 2) == {
        1: 50.0, 2: 0.0
    }
    assert er.extract_raster(planning_units_ids, raster, "area", 3) == {
        1: 0.0, 2: 100.0
    }


def test_extract_raster_area_needs_a_cell_value(er, planning_units_ids, raster):
    with pytest.raises(ValueError, match="Cell value is required"):
        er.extract_raster(planning_units_ids, raster, "area")


def test_extract_raster_outside_the_raster_is_zero(er, folder, raster):
    from conftest import rect, write_features
    # C is off the raster's extent
    fc = write_features(
        folder, "off.shp", "POLYGON",
        [rect(0, 0, 1000, 1000), rect(5000, 5000, 6000, 6000)],
        fields=[("WTWID", "LONG", [1, 2])],
    )
    assert er.extract_raster(fc, raster, "mean") == {1: 1.5, 2: 0}
