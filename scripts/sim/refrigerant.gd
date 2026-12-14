class_name Refrigerant
extends RefCounted
## Saturation pressure-temperature data (the P-T chart).
## Pressures are psig, temperatures °F. Values between table points are linearly interpolated.

## R-410A saturation table (near-azeotropic, so dew and bubble are treated as equal).
const R410A := [
	[-20.0, 26.3], [-10.0, 36.5], [0.0, 48.6], [10.0, 62.6], [20.0, 78.3],
	[25.0, 87.2], [30.0, 96.8], [35.0, 107.1], [40.0, 118.0], [45.0, 129.8],
	[50.0, 142.2], [55.0, 155.5], [60.0, 169.6], [65.0, 184.6], [70.0, 200.6],
	[75.0, 217.4], [80.0, 235.4], [85.0, 254.3], [90.0, 274.1], [95.0, 295.0],
	[100.0, 317.2], [105.0, 340.5], [110.0, 364.9], [115.0, 390.5], [120.0, 417.4],
	[125.0, 445.5], [130.0, 475.0], [140.0, 538.0], [150.0, 607.0],
]

## R-404A (commercial refrigeration, glide under 1 °F so one table serves).
const R404A := [
	[-40.0, 4.5], [-30.0, 9.2], [-20.0, 16.0], [-10.0, 23.9], [0.0, 33.0], [10.0, 43.5],
	[20.0, 55.6], [25.0, 62.3], [30.0, 69.4], [35.0, 77.1], [40.0, 85.4], [45.0, 94.2],
	[50.0, 103.7], [60.0, 124.6], [70.0, 148.0], [80.0, 174.1], [90.0, 203.0],
	[100.0, 234.9], [110.0, 270.0], [120.0, 308.5], [130.0, 350.6],
]

const TABLES := {"R-410A": R410A, "R-404A": R404A}


static func sat_pressure(refrigerant: String, temp_f: float) -> float:
	var t: Array = TABLES[refrigerant]
	return _interp(t, temp_f, 0, 1)


static func sat_temp(refrigerant: String, psig: float) -> float:
	var t: Array = TABLES[refrigerant]
	return _interp(t, psig, 1, 0)


static func _interp(table: Array, x: float, xi: int, yi: int) -> float:
	if x <= table[0][xi]:
		var a: Array = table[0]
		var b: Array = table[1]
		return lerpf(a[yi], b[yi], (x - a[xi]) / (b[xi] - a[xi]))
	for i in range(1, table.size()):
		var b: Array = table[i]
		if x <= b[xi]:
			var a: Array = table[i - 1]
			return lerpf(a[yi], b[yi], (x - a[xi]) / (b[xi] - a[xi]))
	var a2: Array = table[table.size() - 2]
	var b2: Array = table[table.size() - 1]
	return lerpf(a2[yi], b2[yi], (x - a2[xi]) / (b2[xi] - a2[xi]))
