///|
/// Reduce a network with at least 2 ports to a 1-port network by
/// terminating all other ports in their reference impedances and keeping
/// the selected port.
///
/// `port` selects the kept port (0-based, default 0). This is a convenience
/// wrapper around `select_ports([port])`: the result is a 1-port
/// S-parameter `Network` at the kept port's reference impedance and the
/// same frequencies, with `S11 = Sii` of the original S matrix because all
/// other ports are matched. Any input parameter kind (S/Y/Z/H/G) is
/// converted to S first, and noise parameters are dropped.
pub fn Network::reduce_to_one_port(
  self : Network,
  port~ : Int32 = 0,
) -> Result[Network, String] {
  if self.ports < 2 {
    return Err(
      "port reduction requires a network with at least 2 ports, got \{self.ports}-port",
    )
  }
  if port < 0 || port >= self.ports {
    return Err(
      "port index \{port} out of range for a \{self.ports}-port network",
    )
  }
  self.select_ports([port])
}
