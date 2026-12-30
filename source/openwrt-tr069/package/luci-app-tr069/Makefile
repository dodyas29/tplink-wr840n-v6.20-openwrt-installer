include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-tr069
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=OpenWrt TR-069 Maintainers

LUCI_TITLE:=LuCI support for TR-069/CWMP client
LUCI_DESCRIPTION:=Configuration and status front-end for tr069-client (EasyCwmp) with TR-098/TR-181 data model
LUCI_DEPENDS:=+tr069-client +tr069-datamodel
LUCI_PKGARCH:=all

# The Indonesian catalog (root/usr/lib/lua/luci/i18n/tr069.id.lmo) is bundled
# in luci-app-tr069 so it works on releases whose LuCI feed has no "id"
# language entry. Regenerate it after editing po-id/tr069.po with:
#   tools/build-lmo.sh package/luci-app-tr069/po-id/tr069.po \
#       package/luci-app-tr069/root/usr/lib/lua/luci/i18n/tr069.id.lmo
# English is the default fallback (msgids) and is also packaged by luci.mk as
# luci-i18n-tr069-en from po/en/tr069.po.

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
