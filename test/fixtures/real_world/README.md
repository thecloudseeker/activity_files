# Where these files come from

`sample.fit`, `sample.gpx` and `sample.tcx` were written for this package and
hold made-up data.

`garmin-fenix-5-bike.fit` is `tests/files/garmin-fenix-5-bike.fit` from
[python-fitparse](https://github.com/dtcooper/python-fitparse), byte for
byte. MIT License, copyright 2011-2025 David Cooper and 2017-2025 Carey
Metcalfe. It is a real ride (Mountain View, California, 2017) and carries
the device's serial number.

`togeojson_multitrackgpx.geojson` is the GeoJSON form of
`test/data/multitrackgpx.gpx` from
[togeojson](https://github.com/placemark/togeojson), as of commit
[`9f0ce09a`](https://github.com/placemark/togeojson/blob/9f0ce09a/test/data/multitrackgpx.gpx)
(2014, all 5,235 track points; later versions of the file are shorter). The
project was under the WTFPL then and is under the BSD 2-Clause License
today. The recording is from a Garmin device, July 2008.
