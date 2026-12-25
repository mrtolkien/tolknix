{ buildGoModule }:

# See main.go.
buildGoModule {
  pname = "ipv4-fallback";
  version = "1";
  src = ./.;
  vendorHash = null;

  # The tests open connections on the loopback interface
  __darwinAllowLocalNetworking = true;

  meta.mainProgram = "ipv4-fallback";
}
