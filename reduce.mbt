///|
/// Reduce a 2-port network to a 1-port network by terminating one port in
/// the reference impedance `z0` and keeping the other port.
///
/// `port` selects the kept port (0-based: `0` keeps port 1 and terminates
/// port 2, `1` keeps port 2 and terminates port 1). The result is a
/// 1-port S-parameter `Network` at the same reference impedance and
/// frequencies, with `S11 = Sii` of the original 2-port S matrix because
/// the other port is matched to `z0`.
///
/// Any input parameter kind (S/Y/Z/H/G) is converted to S first, and the
/// noise parameters are dropped because they describe the original
/// 2-port device.
pub fn Network::reduce_to_one_port(
  self : Network,
  port~ : Int32 = 0,
) -> Result[Network, String] {
  if self.ports != 2 {
    return Err(
      "port reduction requires a 2-port network, got \{self.ports}-port",
    )
  }
  if port < 0 || port >= self.ports {
    return Err(
      "port index \{port} out of range for a \{self.ports}-port network",
    )
  }
  let s = match self.to_s() {
    Ok(v) => v
    Err(message) => return Err(message)
  }
  let matrices : Array[Array[Array[Complex]]] = []
  for matrix in s.matrices {
    matrices.push([[matrix[port][port]]])
  }
  let kept_z0 = if port < s.reference_impedances.length() {
    s.reference_impedances[port]
  } else {
    s.z0
  }
  Ok({
    ports: 1,
    z0: kept_z0,
    kind: S,
    freqs: s.freqs,
    matrices,
    noise: [],
    reference_impedances: [kept_z0],
  })
}
