include $(TOPDIR)/rules.mk

PKG_NAME:=server_monitor
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

PKG_BUILD_DIR := $(BUILD_DIR)/$(PKG_NAME)

include $(INCLUDE_DIR)/package.mk

define Package/server_monitor
  SECTION:=lang
  CATEGORY:=Languages
  SUBMENU:=Lua
  TITLE:= server_monitor
  DEPENDS:=+lua  +libubus +libubox +libblobmsg-json +luasocket
endef



# Copy sources into build directory
define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	$(CP) ./src/* $(PKG_BUILD_DIR)/
endef

# No compilation needed for Lua
define Build/Compile
	
endef

# Install script into /usr/bin
define Package/server_monitor/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/openvpns.lua $(1)/usr/bin/server_monitor
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/server_monitor.init $(1)/etc/init.d/server_monitor
endef

$(eval $(call BuildPackage,server_monitor))
