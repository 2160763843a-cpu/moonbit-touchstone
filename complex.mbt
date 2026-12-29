///|
/// Complex number with double-precision real and imaginary parts.
///
/// All network-parameter values (S/Y/Z/ABCD entries) in this library are
/// represented as `Complex`. Arithmetic operators `+ - * /` and unary `-`
/// are overloaded, so formulas read like ordinary complex algebra.
#derive(Debug, Eq)
pub(all) struct Complex {
  re : Double
  im : Double
}

///|
/// The imaginary unit `i`.
pub let imag_unit : Complex = { re: 0.0, im: 1.0, }

///|
/// Construct a complex number from real and imaginary parts.
pub fn Complex::new(re : Double, im : Double) -> Complex {
  { re, im, }
}

///|
/// Construct a purely real complex number.
pub fn Complex::real(re : Double) -> Complex {
  { re, im: 0.0, }
}

///|
/// The complex zero `0 + 0i`.
pub fn Complex::zero() -> Complex {
  { re: 0.0, im: 0.0, }
}

///|
/// The complex one `1 + 0i`.
pub fn Complex::one() -> Complex {
  { re: 1.0, im: 0.0, }
}

///|
/// Construct from polar form: magnitude and phase angle in radians.
pub fn Complex::from_polar(magnitude : Double, angle_rad : Double) -> Complex {
  {
    re: magnitude * @math.cos(angle_rad),
    im: magnitude * @math.sin(angle_rad),
  }
}

///|
/// Construct from polar form: magnitude and phase angle in degrees.
/// This is the form used by the Touchstone MA/DB data formats.
pub fn Complex::from_polar_deg(
  magnitude : Double,
  angle_deg : Double,
) -> Complex {
  Complex::from_polar(magnitude, angle_deg * PI / 180.0)
}

///|
/// Complex conjugate.
pub fn Complex::conj(self : Complex) -> Complex {
  { re: self.re, im: -self.im, }
}

///|
/// Magnitude (absolute value) `|z|`.
pub fn Complex::abs(self : Complex) -> Double {
  @math.hypot(self.re, self.im)
}

///|
/// Squared magnitude `|z|^2`, avoiding the square root.
pub fn Complex::abs_sq(self : Complex) -> Double {
  self.re * self.re + self.im * self.im
}

///|
/// Phase angle in radians, in the range `(-pi, pi]`.
pub fn Complex::arg(self : Complex) -> Double {
  @math.atan2(self.im, self.re)
}

///|
/// Phase angle in degrees, in the range `(-180, 180]`.
pub fn Complex::arg_deg(self : Complex) -> Double {
  self.arg() * 180.0 / PI
}

///|
/// Reciprocal `1 / z` computed via Smith's scaling formula to avoid
/// spurious overflow or underflow of `re^2 + im^2`. For `z == 0` the
/// components are NaN (no panic).
pub fn Complex::reciprocal(self : Complex) -> Complex {
  if self.re == 0.0 && self.im == 0.0 {
    return { re: 0.0 / 0.0, im: 0.0 / 0.0, }
  }
  if self.re.abs() >= self.im.abs() {
    let r = self.im / self.re
    let d = self.re + self.im * r
    { re: 1.0 / d, im: -r / d, }
  } else {
    let r = self.re / self.im
    let d = self.im + self.re * r
    { re: r / d, im: -1.0 / d, }
  }
}

///|
/// Multiply by a real scalar.
pub fn Complex::scale(self : Complex, factor : Double) -> Complex {
  { re: self.re * factor, im: self.im * factor, }
}

///|
/// Divide by a real scalar.
pub fn Complex::div_real(self : Complex, divisor : Double) -> Complex {
  { re: self.re / divisor, im: self.im / divisor, }
}

///|
/// Approximate equality with an absolute tolerance on both components.
pub fn Complex::is_close(
  self : Complex,
  other : Complex,
  tolerance~ : Double = 1.0e-9,
) -> Bool {
  (self.re - other.re).abs() <= tolerance &&
  (self.im - other.im).abs() <= tolerance
}

///|
pub impl Add for Complex with fn add(self : Complex, other : Complex) -> Complex {
  { re: self.re + other.re, im: self.im + other.im, }
}

///|
pub impl Sub for Complex with fn sub(self : Complex, other : Complex) -> Complex {
  { re: self.re - other.re, im: self.im - other.im, }
}

///|
pub impl Mul for Complex with fn mul(self : Complex, other : Complex) -> Complex {
  {
    re: self.re * other.re - self.im * other.im,
    im: self.re * other.im + self.im * other.re,
  }
}

///|
pub impl Div for Complex with fn div(self : Complex, other : Complex) -> Complex {
  if other.re == 0.0 && other.im == 0.0 {
    return { re: 0.0 / 0.0, im: 0.0 / 0.0, }
  }
  if other.re.abs() >= other.im.abs() {
    let r = other.im / other.re
    let d = other.re + other.im * r
    { re: (self.re + self.im * r) / d, im: (self.im - self.re * r) / d, }
  } else {
    let r = other.re / other.im
    let d = other.im + other.re * r
    { re: (self.re * r + self.im) / d, im: (self.im * r - self.re) / d, }
  }
}

///|
pub impl Neg for Complex with fn neg(self : Complex) -> Complex {
  { re: -self.re, im: -self.im, }
}

///|
/// Pi to double precision. Kept internal; the standard library does not
/// currently expose a pi constant in `core/math`.
const PI : Double = 3.141592653589793
