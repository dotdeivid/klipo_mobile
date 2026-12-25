/// An effect applied to a clip, stored as plain data.
///
/// No effects exist yet: concrete effects will extend this class and the
/// engine will translate them when rendering.
sealed class Effect {
  const Effect();
}
