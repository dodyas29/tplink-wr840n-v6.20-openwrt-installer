# Test stubs

Host-side substitutes used by `tests/test_dm.py` so the external JSON protocol
script can be exercised without a router or OpenWrt build tree:

- `uci`, `ubus`, `ip`, `iw`, `curl`, `ping`, `sysupgrade`, `reboot`,
  `firstboot`, `traceroute`, `nslookup`: small Python/shell fakes with fixture
  data in `tests/fixtures/`.
- `jshn`: Python emitter reproducing the subset of OpenWrt `jshn -r/-R` output
  used by `jshn.sh`.
- `jshn.sh`: OpenWrt libubox shell JSON helper (ISC license, from libubox).
