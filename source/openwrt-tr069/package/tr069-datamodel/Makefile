include $(TOPDIR)/rules.mk

PKG_NAME:=tr069-datamodel
PKG_VERSION:=1.0.0
PKG_RELEASE:=3
PKG_LICENSE:=GPL-2.0-only
PKG_MAINTAINER:=OpenWrt TR-069 Maintainers

include $(INCLUDE_DIR)/package.mk

define Package/tr069-datamodel
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=TR-069
  TITLE:=TR-069/CWMP OpenWrt TR-098 + TR-181 data model
  PKGARCH:=all
  DEPENDS:=+jshn +iw +ip-tiny +curl +ca-bundle
  URL:=https://github.com/dodyas29/tplink-wr840n-v6.20-openwrt-installer
endef

define Package/tr069-datamodel/description
  External JSON data model bridge for the tr069-client EasyCwmp
  daemon. Exposes OpenWrt system, network, WAN/LAN, DHCP, Wi-Fi,
  routing, firewall/NAT, statistics, diagnostics, management and
  firmware upgrade parameters under both the TR-098
  (InternetGatewayDevice.) and TR-181 (Device.) roots.
endef

define Package/tr069-datamodel/conffiles
/etc/tr069/notifications
endef

define Build/Prepare
	rm -rf $(PKG_BUILD_DIR)
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/tr069-datamodel/install
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) $(CURDIR)/files/usr/sbin/easycwmp $(1)/usr/sbin/easycwmp
	$(INSTALL_DIR) $(1)/usr/share/tr069
	$(INSTALL_DATA) $(CURDIR)/files/usr/share/tr069/defaults $(1)/usr/share/tr069/defaults
	$(INSTALL_DATA) $(CURDIR)/files/usr/share/tr069/lib.sh $(1)/usr/share/tr069/lib.sh
	$(INSTALL_DATA) $(CURDIR)/files/usr/share/tr069/tree.sh $(1)/usr/share/tr069/tree.sh
	$(INSTALL_DATA) $(CURDIR)/files/usr/share/tr069/get.sh $(1)/usr/share/tr069/get.sh
	$(INSTALL_DATA) $(CURDIR)/files/usr/share/tr069/set.sh $(1)/usr/share/tr069/set.sh
	$(INSTALL_DATA) $(CURDIR)/files/usr/share/tr069/diagnostics.sh $(1)/usr/share/tr069/diagnostics.sh
	$(INSTALL_DATA) $(CURDIR)/files/usr/share/tr069/datamodel.sh $(1)/usr/share/tr069/datamodel.sh
	$(INSTALL_DIR) $(1)/etc/tr069
	$(INSTALL_CONF) $(CURDIR)/files/etc/tr069/notifications $(1)/etc/tr069/notifications
	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) $(CURDIR)/files/lib/upgrade/keep.d/tr069-datamodel $(1)/lib/upgrade/keep.d/tr069-datamodel
endef

$(eval $(call BuildPackage,tr069-datamodel))
