# GenieACS integration notes

These changes make the TR-069 data model work with a TR-098 / GenieACS
dashboard that uses `InternetGatewayDevice.*` paths.

## Virtual parameters

- `virtual-parameters/getSerialNumber.js` — returns the raw serial when the
  device is not a GPON/EPON ONT. Prevents hex-to-text mangling of MAC-derived
  serials such as `9CA2F47DD1B6`.
- `virtual-parameters/IPTR069.js` — derives the TR-069 management IP from
  `InternetGatewayDevice.ManagementServer.ConnectionRequestURL`, then WAN
  PPPoE/IP `ExternalIPAddress`, then a non-loopback/non-LAN
  `Device.IP.Interface`. It does not trust a preconfigured argument value, so
  a stale LAN/PPPoE argument cannot override the advertised management URL.

Import/update them in GenieACS (UI: Admin -> Virtual Parameters, or NBI
`PUT /virtual_parameters/<name>` with the raw JavaScript as request body).

## Default provision additions

`default-provision-additions.js` contains the declarations to append to the
GenieACS `default` provision so LAN/DHCP, WLAN, WAN PPPoE and host parameters
are refreshed and visible on the dashboard. Add them inside the
`if (merk !== "MikroTik")` block of the provision script.

## Inform / data model root

The datamodel bridge advertises only the `InternetGatewayDevice` (TR-098) root
in Inform and in root `GetParameterNames`, while still supporting direct
`Device.*` queries internally. GenieACS therefore selects the TR-098 data
model expected by the dashboard.

## Connection Request

The device reports `ManagementServer.ConnectionRequestUsername` and
`ManagementServer.ConnectionRequestPassword` in Inform. Set the same values in
`/etc/config/tr069` (`local.username` / `local.password`) so GenieACS can issue
Connection Requests. Credentials are not stored in this repository.

## Credentials

All ACS addresses, usernames and passwords in this repository are examples or
placeholders. Configure real values directly in `/etc/config/tr069` or the
GenieACS UI.
