/// Where the bundled LUT image of color filter [id] lives (a Flutter asset);
/// the engine loads it by this path.
String filterLutAsset(String id) => 'assets/filters/luts/$id.png';

/// The filter that blurs the whole clip instead of coloring it: it has no
/// LUT, the engine blurs the frames.
const blurFilterId = 'blur';
