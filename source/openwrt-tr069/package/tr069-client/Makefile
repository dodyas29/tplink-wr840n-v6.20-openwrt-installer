include $(TOPDIR)/rules.mk

PKG_NAME:=tr069-client
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-only
PKG_MAINTAINER:=OpenWrt TR-069 Maintainers

include $(INCLUDE_DIR)/package.mk

define Package/tr069-client
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=TR-069
  TITLE:=TR-069/CWMP client daemon (EasyCwmp-based)
  DEPENDS:=+libubox +libubus +libuci +libcurl +libjson-c +tr069-datamodel
  URL:=https://github.com/dodyas29/tplink-wr840n-v6.20-openwrt-installer
endef

define Package/tr069-client/description
  EasyCwmp-based TR-069/CWMP client daemon for OpenWrt 21.02-24.10.
  Provides CWMP SOAP transport, connection request HTTP server, ubus
  integration and an external JSON data model bridge. Install
  tr069-datamodel for the TR-098/TR-181 OpenWrt data model and
  luci-app-tr069 for the LuCI configuration front-end.
endef

define Package/tr069-client/conffiles
/etc/config/tr069
endef

define Build/Prepare
	rm -rf $(PKG_BUILD_DIR)
	mkdir -p $(PKG_BUILD_DIR)
	$(CP) $(CURDIR)/src/easycwmp $(PKG_BUILD_DIR)/easycwmp
	$(CP) $(CURDIR)/src/microxml $(PKG_BUILD_DIR)/microxml
	rm -rf $(PKG_BUILD_DIR)/easycwmp/.git $(PKG_BUILD_DIR)/microxml/.git
endef

TARGET_CFLAGS += -D_GNU_SOURCE -DJSONC

define Build/Compile
	sh $(CURDIR)/build.sh "$(PKG_BUILD_DIR)" "$(TARGET_CC)" \
		"$(TARGET_CFLAGS) $(TARGET_CPPFLAGS) -I$(STAGING_DIR)/usr/include" \
		"$(TARGET_LDFLAGS) -L$(STAGING_DIR)/usr/lib -Wl,-rpath-link=$(STAGING_DIR)/usr/lib"
endef

define Package/tr069-client/install
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/easycwmpd $(1)/usr/sbin/easycwmpd
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) $(CURDIR)/files/etc/init.d/tr069 $(1)/etc/init.d/tr069
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) $(CURDIR)/files/etc/config/tr069 $(1)/etc/config/tr069
	$(INSTALL_DIR) $(1)/etc/hotplug.d/iface
	$(INSTALL_BIN) $(CURDIR)/files/etc/hotplug.d/iface/99-tr069 $(1)/etc/hotplug.d/iface/99-tr069
	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) $(CURDIR)/files/lib/upgrade/keep.d/tr069 $(1)/lib/upgrade/keep.d/tr069
endef

$(eval $(call BuildPackage,tr069-client))
